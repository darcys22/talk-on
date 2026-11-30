class_name VoiceAudio
extends RefCounted
## Mono 24 kHz PCM is the shared capture/provider/playback boundary.

const SAMPLE_RATE := 24000
const MAX_SECONDS := 30.0


static func wav_bytes(pcm: PackedByteArray) -> PackedByteArray:
	# AudioStreamWAV can only save to a file. Build its fixed PCM header here
	# so microphone recordings never leave memory except in the provider upload.
	var wav := PackedByteArray()
	wav.resize(44)
	wav.fill(0)
	wav.encode_u32(0, 0x46464952) # RIFF
	wav.encode_u32(4, pcm.size() + 36)
	wav.encode_u32(8, 0x45564157) # WAVE
	wav.encode_u32(12, 0x20746d66) # fmt
	wav.encode_u32(16, 16)
	wav.encode_u16(20, 1) # Uncompressed PCM, mono, 16 bit.
	wav.encode_u16(22, 1)
	wav.encode_u32(24, SAMPLE_RATE)
	wav.encode_u32(28, SAMPLE_RATE * 2)
	wav.encode_u16(32, 2)
	wav.encode_u16(34, 16)
	wav.encode_u32(36, 0x61746164) # data
	wav.encode_u32(40, pcm.size())
	wav.append_array(pcm)
	return wav


static func pcm_metrics(pcm: PackedByteArray) -> Dictionary:
	var frames := pcm.size() / 2
	var peak := 0.0
	var square := 0.0
	for i in frames:
		var value := float(pcm.decode_s16(i * 2)) / 32768.0
		peak = maxf(peak, absf(value))
		square += value * value
	return {"seconds": float(frames) / SAMPLE_RATE, "peak": peak, "rms": sqrt(square / maxf(frames, 1))}


static func resample(samples: PackedVector2Array, input_rate: float) -> PackedByteArray:
	var count := int(float(samples.size()) * SAMPLE_RATE / input_rate)
	var result := PackedByteArray()
	result.resize(count * 2)
	for i in count:
		var source := float(i) * input_rate / SAMPLE_RATE
		var index := mini(int(source), samples.size() - 1)
		var next := mini(index + 1, samples.size() - 1)
		var mono := lerpf((samples[index].x + samples[index].y) * 0.5, (samples[next].x + samples[next].y) * 0.5, source - index)
		result.encode_s16(i * 2, clampi(int(round(mono * 32767.0)), -32768, 32767))
	return result


static func radio_pcm(pcm: PackedByteArray) -> PackedByteArray:
	# Gentle radio bandwidth and a fixed peak cap, before either backend's mixer.
	var output := PackedByteArray()
	output.resize(pcm.size() - pcm.size() % 2)
	var low := 0.0
	var high_base := 0.0
	var filtered := PackedFloat32Array()
	var peak := 0.001
	for i in output.size() / 2:
		var value := float(pcm.decode_s16(i * 2)) / 32768.0
		low += 0.59 * (value - low)
		high_base += 0.045 * (low - high_base)
		var band := low - high_base
		filtered.append(band)
		peak = maxf(peak, absf(band))
	var attenuation := minf(1.0, 0.65 / peak)
	for i in filtered.size(): output.encode_s16(i * 2, int(filtered[i] * attenuation * 32767.0))
	return output


static func spoken_text(text: String) -> String:
	var regex := RegEx.new()
	regex.compile("[0-9]+(?:[.\\-][0-9]+)*")
	var matches := regex.search_all(text)
	var result := text
	const DIGITS := ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine"]
	for index in range(matches.size() - 1, -1, -1):
		var found: RegExMatch = matches[index]
		var words := PackedStringArray()
		for character in found.get_string():
			if character == ".": words.append("decimal")
			elif character == "-": words.append("break")
			else: words.append(DIGITS[character.to_int()])
		result = result.substr(0, found.get_start()) + " ".join(words) + result.substr(found.get_end())
	return result
