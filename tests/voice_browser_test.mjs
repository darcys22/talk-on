import test from "node:test";
import assert from "node:assert/strict";
import { webcrypto } from "node:crypto";
import { readFile } from "node:fs/promises";
import vm from "node:vm";

const source = await readFile(new URL("../assets/voice/local_voice.js", import.meta.url), "utf8");

// An in-memory IndexedDB boundary, retaining the real browser crypto operations.
function indexedDBFixture() {
  const records = new Map();
  const db = {
    createObjectStore() {},
    transaction() {
      const tx = {};
      tx.objectStore = () => ({
        get(key) {
          const request = {};
          queueMicrotask(() => { request.result = structuredClone(records.get(key)); request.onsuccess?.(); });
          return request;
        },
        put(value, key) {
          records.set(key, structuredClone(value));
          queueMicrotask(() => tx.oncomplete?.());
        },
        clear() { records.clear(); queueMicrotask(() => tx.oncomplete?.()); }
      });
      return tx;
    }
  };
  return {
    records,
    open() {
      const request = {result:db};
      queueMicrotask(() => { request.onupgradeneeded?.(); request.onsuccess?.(); });
      return request;
    }
  };
}

function browser(indexedDB, {worklet=false, delayedResume=false} = {}) {
  let processor;
  const tracks = [{enabled:true, stop() { this.stopped = true; }}];
  const sources = [];
  const listeners = {};
  let resume;
  const resumeGate = new Promise(resolve => { resume = resolve; });
  class AudioContext {
    state = delayedResume ? "suspended" : "running";
    sampleRate = 48000;
    destination = {};
    audioWorklet = worklet ? {async addModule() {}} : null;
    async resume() { if (delayedResume) await resumeGate; this.state = "running"; }
    createMediaStreamSource() { return {connect() {}, disconnect() {}}; }
    createGain() { return {gain:{value:0}, connect() {}, disconnect() {}}; }
    createScriptProcessor() { processor = {connect() {}, disconnect() {}, onaudioprocess:null}; return processor; }
    createBuffer(_channels, length) { const data = new Float32Array(length); return {getChannelData:() => data}; }
    createBufferSource() {
      const value = {connect() {}, disconnect() {}, start() {}, stop() { this.stopped = true; }};
      sources.push(value); return value;
    }
  }
  class AudioWorkletNode {
    constructor() { this.port = {onmessage:null}; processor = this; }
    connect() {}
    disconnect() {}
  }
  const window = {AudioContext, AudioWorkletNode, addEventListener(name, fn) { listeners[name] = fn; }};
  const context = {
    window, crypto:webcrypto, indexedDB, TextEncoder, TextDecoder, Uint8Array,
    DataView, Float32Array, JSON, Math, Promise, Map, setTimeout, clearTimeout,
    btoa:s => Buffer.from(s, "binary").toString("base64"),
    atob:s => Buffer.from(s, "base64").toString("binary"),
    navigator:{mediaDevices:{
      async getUserMedia() { return {active:true, getTracks:() => tracks, getAudioTracks:() => tracks}; },
      async enumerateDevices() { return [{kind:"audioinput", deviceId:"test-mic", label:"Test microphone"}]; }
    }},
    document:{hidden:false, addEventListener() {}, createElement() { return {click() {}}; }},
    URL, Blob
  };
  vm.runInNewContext(source, context);
  return {api:window.TalkOnVoiceLocal, tracks, sources, processor:() => processor, listeners, resume};
}

async function waitEvents(api, expected) {
  const collected = [];
  for (let i=0; i<100; i++) {
    collected.push(...JSON.parse(api.drain()).events);
    if (collected.some(event => event.type === expected)) return collected;
    await new Promise(resolve => setTimeout(resolve, 2));
  }
  assert.fail(`Expected event ${expected}; got ${collected.map(e => e.type)}`);
}

test("automatic browser vault encrypts, reloads and forgets without a passphrase", async () => {
  const db = indexedDBFixture();
  const first = browser(db);
  await first.api.initialize();
  const loaded = await waitEvents(first.api, "loaded");
  assert.deepEqual(loaded.find(e => e.type === "loaded").credentials, {});
  assert.equal(JSON.parse(first.api.diagnostics()).keyExtractable, false);
  const credentials = {openai:"synthetic-openai-credential", cartesia:"synthetic-cartesia-credential"};
  await first.api.save(JSON.stringify({provider:"openai"}), JSON.stringify(credentials));
  await waitEvents(first.api, "saved");
  const saved = db.records.get("credentials");
  assert.ok(saved.ciphertext instanceof ArrayBuffer);
  assert.ok(!Buffer.from(saved.ciphertext).includes(Buffer.from(credentials.openai)));
  const previousIV = Buffer.from(saved.iv);
  await first.api.save(JSON.stringify({provider:"openai"}), JSON.stringify(credentials));
  await waitEvents(first.api, "saved");
  assert.notDeepEqual(previousIV, Buffer.from(db.records.get("credentials").iv));

  const second = browser(db);
  await second.api.initialize();
  const restored = (await waitEvents(second.api, "loaded")).find(e => e.type === "loaded");
  assert.deepEqual(restored.credentials, credentials);
  assert.equal(restored.config.provider, "openai");
  await second.api.forget();
  await waitEvents(second.api, "forgotten");
  const third = browser(db);
  await third.api.initialize();
  assert.deepEqual((await waitEvents(third.api, "loaded")).find(e => e.type === "loaded").credentials, {});
});

test("microphone captures only inside PTT and resamples 48 kHz to signed 24 kHz PCM", async () => {
  const fixture = browser(indexedDBFixture());
  await fixture.api.requestMicrophone("test-mic");
  await waitEvents(fixture.api, "microphone_ready");
  assert.equal(fixture.tracks[0].enabled, false);
  const samples = Float32Array.from({length:4800}, (_, i) => Math.sin(i * Math.PI / 24) * 0.3);
  const process = () => fixture.processor().onaudioprocess({inputBuffer:{getChannelData:() => samples}});
  process();
  assert.equal(JSON.parse(fixture.api.drain()).chunks.length, 0);
  assert.equal(fixture.api.beginCapture(), true);
  assert.equal(fixture.tracks[0].enabled, true);
  process();
  const drain = JSON.parse(fixture.api.drain());
  assert.equal(drain.chunks.length, 1);
  assert.equal(Buffer.from(drain.chunks[0], "base64").length, 4800);
  assert.ok(drain.level > 0.1 && drain.level < 0.3);
  fixture.api.endCapture();
  assert.equal(fixture.tracks[0].enabled, false);
  process();
  assert.equal(JSON.parse(fixture.api.drain()).chunks.length, 0);
  fixture.api.releaseMicrophone();
  assert.equal(fixture.tracks[0].stopped, true);
});

test("AudioWorklet flushes the last partial packet and blur disables hardware capture immediately", async () => {
  const fixture = browser(indexedDBFixture(), {worklet:true});
  await fixture.api.requestMicrophone();
  await waitEvents(fixture.api, "microphone_ready");
  fixture.api.beginCapture();
  const samples = new Float32Array(128).fill(0.2);
  for (let i=0; i<10; i++) fixture.processor().port.onmessage({data:samples});
  assert.equal(JSON.parse(fixture.api.drain()).chunks.length, 0);
  fixture.listeners.blur();
  assert.equal(fixture.tracks[0].enabled, false);
  const drained = JSON.parse(fixture.api.drain());
  assert.equal(drained.events[0].type, "focus_lost");
  assert.equal(Buffer.from(drained.chunks[0], "base64").length, 1280);
});

test("browser speech cancellation stops the actual source and discards its late completion", async () => {
  const fixture = browser(indexedDBFixture());
  const pcm = Buffer.alloc(2400).toString("base64");
  await fixture.api.play("anvil-run-1", pcm, 5);
  assert.equal(JSON.parse(fixture.api.diagnostics()).sources, 1);
  assert.equal(JSON.parse(fixture.api.drain()).events[0].type, "playback_started");
  const source = fixture.sources[0];
  const lateCallback = source.onended;
  fixture.api.stop("anvil-run-1");
  assert.equal(source.stopped, true);
  lateCallback();
  assert.equal(JSON.parse(fixture.api.drain()).events.length, 0);
  assert.equal(JSON.parse(fixture.api.diagnostics()).sources, 0);
});

test("cancelling before a suspended audio context resumes prevents late ghost speech", async () => {
  const fixture = browser(indexedDBFixture(), {delayedResume:true});
  const pending = fixture.api.play("late-voice", Buffer.alloc(2400).toString("base64"), 0.3);
  fixture.api.stopAll();
  fixture.resume();
  await pending;
  assert.equal(fixture.sources.length, 0);
  assert.equal(JSON.parse(fixture.api.drain()).events.length, 0);
});
