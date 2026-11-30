/* TALK-ON local device boundary. No provider keys, hosts or game rules live here. */
(() => {
  if (window.TalkOnVoiceLocal) return;
  const DB = "talk-on-private-voice-v1";
  const STORE = "local";
  const events = [];
  const chunks = [];
  const sources = new Map();
  const pendingPlayback = new Map();
  let db, audio, mic, input, processor, silent, recording = false;
  let meter = 0, device = "", resampleBuffer = [], resampleCursor = 0, pcmPending = [];
  const emit = (type, data = {}) => events.push({type, ...data});
  const openDB = () => new Promise((resolve, reject) => {
    const request = indexedDB.open(DB, 1);
    request.onupgradeneeded = () => request.result.createObjectStore(STORE);
    request.onsuccess = () => resolve(request.result);
    request.onerror = () => reject(new Error("Browser storage is unavailable."));
  });
  const read = key => new Promise((resolve, reject) => {
    const request = db.transaction(STORE).objectStore(STORE).get(key);
    request.onsuccess = () => resolve(request.result);
    request.onerror = () => reject(new Error("Could not read local voice settings."));
  });
  const write = (key, value) => new Promise((resolve, reject) => {
    const tx = db.transaction(STORE, "readwrite");
    tx.objectStore(STORE).put(value, key);
    tx.oncomplete = resolve;
    tx.onerror = () => reject(new Error("Could not save local voice settings."));
  });
  const credentialsOnly = value => ({openai:typeof value?.openai === "string" ? value.openai : ""});
  const storeCredentials = async (credentials, key) => {
    const iv = crypto.getRandomValues(new Uint8Array(12));
    const ciphertext = await crypto.subtle.encrypt({name:"AES-GCM", iv}, key,
      new TextEncoder().encode(JSON.stringify(credentialsOnly(credentials))));
    await write("credentials", {iv, ciphertext});
  };
  const b64 = bytes => {
    let s = "";
    for (let start = 0; start < bytes.length; start += 8192)
      s += String.fromCharCode(...bytes.subarray(start, start + 8192));
    return btoa(s);
  };
  const unb64 = s => Uint8Array.from(atob(s), c => c.charCodeAt(0));
  const context = async () => {
    audio ||= new (window.AudioContext || window.webkitAudioContext)();
    if (audio.state !== "running") await audio.resume();
    return audio;
  };
  const api = window.TalkOnVoiceLocal = {
    async initialize() {
      try {
        db = await openDB();
        let key = await read("device-key");
        if (!key) {
          key = await crypto.subtle.generateKey({name:"AES-GCM", length:256}, false, ["encrypt", "decrypt"]);
          await write("device-key", key);
        }
        api.key = key;
        const saved = await read("credentials");
        let credentials = {};
        let migrationFailed = false;
        if (saved) {
          const clear = await crypto.subtle.decrypt({name:"AES-GCM", iv:saved.iv}, key, saved.ciphertext);
          const previous = JSON.parse(new TextDecoder().decode(clear));
          credentials = credentialsOnly(previous);
          if (JSON.stringify(previous) !== JSON.stringify(credentials)) {
            try { await storeCredentials(credentials, key); } catch (_) { migrationFailed = true; }
          }
        }
        emit("loaded", {config:await read("settings") || {}, credentials});
        if (migrationFailed) emit("storage_error", {message:"Voice settings work for this session but could not be saved."});
      } catch (_) { emit("storage_error", {message:"Local voice storage could not be opened. Use this session or clear the game’s saved voice data."}); }
    },
    async save(configJSON, credentialsJSON) {
      try {
        await storeCredentials(JSON.parse(credentialsJSON), api.key);
        await write("settings", JSON.parse(configJSON));
        emit("saved");
      } catch (_) { emit("storage_error", {message:"Voice settings work for this session but could not be saved."}); }
    },
    async forget() {
      try {
        const tx = db.transaction(STORE, "readwrite");
        tx.objectStore(STORE).clear();
        tx.oncomplete = async () => {
          api.key = await crypto.subtle.generateKey({name:"AES-GCM", length:256}, false, ["encrypt", "decrypt"]);
          await write("device-key", api.key);
          emit("forgotten");
        };
        tx.onerror = () => emit("storage_error", {message:"Could not remove saved voice data."});
      } catch (_) { emit("storage_error", {message:"Could not remove saved voice data."}); }
    },
    async requestMicrophone(requestedDevice = "") {
      try {
        await context();
        if (mic && requestedDevice === device) { emit("microphone_ready"); return; }
        api.releaseMicrophone();
        mic = await navigator.mediaDevices.getUserMedia({audio:{deviceId:requestedDevice ? {exact:requestedDevice} : undefined, echoCancellation:true, noiseSuppression:true, autoGainControl:true}, video:false});
        device = requestedDevice;
        input = audio.createMediaStreamSource(mic);
        const consume = samples => {
          let square = 0;
          for (const value of samples) square += value * value;
          meter = Math.sqrt(square / samples.length);
          if (!recording) return;
          resampleBuffer.push(...samples);
          const ratio = audio.sampleRate / 24000;
          const out = [];
          while (resampleCursor + 1 < resampleBuffer.length) {
            const i = Math.floor(resampleCursor), frac = resampleCursor - i;
            const value = resampleBuffer[i] * (1-frac) + resampleBuffer[i+1] * frac;
            out.push(Math.max(-32768, Math.min(32767, Math.round(value * 32767))));
            resampleCursor += ratio;
          }
          const used = Math.floor(resampleCursor);
          resampleBuffer = resampleBuffer.slice(used); resampleCursor -= used;
          const data = new Uint8Array(out.length * 2), view = new DataView(data.buffer);
          out.forEach((value, index) => view.setInt16(index*2, value, true));
          pcmPending.push(...data);
          while (pcmPending.length >= 4800) chunks.push(b64(Uint8Array.from(pcmPending.splice(0, 4800))));
        };
        // AudioWorklet provides small blocks without SharedArrayBuffer/threads.
        // Retain the platform fallback for browsers without AudioWorklet.
        if (audio.audioWorklet && window.AudioWorkletNode) {
          const code = "class TalkOnCapture extends AudioWorkletProcessor { process(inputs) { const s=inputs[0]?.[0]; if(s) this.port.postMessage(s.slice()); return true; } } registerProcessor('talk-on-voice-capture',TalkOnCapture);";
          const url = URL.createObjectURL(new Blob([code], {type:"application/javascript"}));
          try { await audio.audioWorklet.addModule(url); } finally { URL.revokeObjectURL(url); }
          processor = new window.AudioWorkletNode(audio, "talk-on-voice-capture");
          processor.port.onmessage = event => consume(event.data);
        } else {
          processor = audio.createScriptProcessor(4096, 1, 1);
          processor.onaudioprocess = event => consume(event.inputBuffer.getChannelData(0));
        }
        silent = audio.createGain(); silent.gain.value = 0;
        input.connect(processor); processor.connect(silent); silent.connect(audio.destination);
        mic.getAudioTracks().forEach(track => track.onended = () => { recording = false; emit("microphone_lost"); });
        const devices = await navigator.mediaDevices.enumerateDevices();
        emit("devices", {devices:devices.filter(d => d.kind === "audioinput").map(d => ({id:d.deviceId, name:d.label || "Microphone"}))});
        mic.getAudioTracks().forEach(track => { track.enabled = false; });
        emit("microphone_ready");
      } catch (_) { emit("microphone_error", {message:"Microphone access was denied or the selected device is unavailable. Check the browser’s microphone permission."}); }
    },
    beginCapture() {
      if (!mic || !mic.active) return false;
      chunks.length = 0; resampleBuffer = []; resampleCursor = 0; pcmPending = []; recording = true;
      mic.getAudioTracks().forEach(track => { track.enabled = true; });
      audio.resume().catch(() => {});
      return true;
    },
    endCapture() {
      if (recording && pcmPending.length) chunks.push(b64(Uint8Array.from(pcmPending)));
      pcmPending = []; recording = false;
      if (mic) mic.getAudioTracks().forEach(track => { track.enabled = false; });
    },
    releaseMicrophone() {
      recording = false;
      if (processor) { processor.onaudioprocess = null; if (processor.port) processor.port.onmessage = null; processor.disconnect(); }
      if (input) input.disconnect();
      if (silent) silent.disconnect();
      if (mic) mic.getTracks().forEach(track => { track.onended = null; track.stop(); });
      processor = input = silent = mic = null;
    },
    drain() { const out = {events:events.splice(0), chunks:chunks.splice(0), level:meter}; return JSON.stringify(out); },
    async play(id, pcmBase64, gain) {
      api.stop(id);
      const token = {};
      pendingPlayback.set(id, token);
      try {
        const ctx = await context();
        if (pendingPlayback.get(id) !== token) return;
        pendingPlayback.delete(id);
        const bytes = unb64(pcmBase64), view = new DataView(bytes.buffer);
        const buffer = ctx.createBuffer(1, Math.floor(bytes.length / 2), 24000);
        const samples = buffer.getChannelData(0);
        for (let i=0; i<samples.length; i++) samples[i] = view.getInt16(i*2, true) / 32768;
        const source = ctx.createBufferSource(), volume = ctx.createGain();
        volume.gain.value = Math.max(0, Math.min(0.35, gain));
        source.buffer = buffer; source.connect(volume); volume.connect(ctx.destination);
        sources.set(id, {source, volume});
        source.onended = () => { if (sources.has(id)) { sources.delete(id); emit("playback_finished", {id}); } };
        source.start();
        emit("playback_started", {id});
      } catch (_) { if (pendingPlayback.get(id) === token) pendingPlayback.delete(id); emit("playback_error", {id, message:"Browser audio playback is unavailable. Click the game to enable audio."}); }
    },
    gain(id, gain) { const entry = sources.get(id); if (entry) entry.volume.gain.value = Math.max(0, Math.min(0.35, gain)); },
    stop(id) { pendingPlayback.delete(id); const entry = sources.get(id); if (entry) { sources.delete(id); entry.source.onended = null; try { entry.source.stop(); } catch (_) {} entry.source.disconnect(); entry.volume.disconnect(); } },
    stopAll() { for (const id of [...pendingPlayback.keys(), ...sources.keys()]) api.stop(id); },
    download(name, json) {
      const url = URL.createObjectURL(new Blob([json], {type:"application/json"}));
      const link = document.createElement("a"); link.href=url; link.download=name; link.click();
      setTimeout(() => URL.revokeObjectURL(url), 1000);
    },
    // Only metadata is exposed for automated checks; decrypted keys never enter DOM.
    diagnostics() { return JSON.stringify({recording, microphone:!!mic?.active, captureBackend:processor?.port ? "worklet" : processor ? "script-processor" : "none", sampleRate:audio?.sampleRate || 0, sources:sources.size, pendingSources:pendingPlayback.size, keyExtractable:api.key?.extractable ?? null}); }
  };
  document.addEventListener("visibilitychange", () => { if (document.hidden) { api.endCapture(); emit("focus_lost"); } });
  window.addEventListener("blur", () => { api.endCapture(); emit("focus_lost"); });
})();
