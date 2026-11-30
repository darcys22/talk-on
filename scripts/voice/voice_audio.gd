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
	# A receiver's narrow speech band and gently driven amplifier. Noise belongs
	# to Sound's squelch-controlled bed, never to a voice clip's silent sections.
	# Both playback backends receive these same finite samples.
	var output := PackedByteArray()
	output.resize(pcm.size() - pcm.size() % 2)
	var frames := output.size() / 2
	if frames == 0: return output
	var high := _radio_biquad(330.0, true)
	var low := _radio_biquad(3000.0, false)
	var high_z1 := 0.0
	var high_z2 := 0.0
	var low_z1 := 0.0
	var low_z2 := 0.0
	var filtered := PackedFloat32Array()
	filtered.resize(frames)
	var peak := 0.001
	for i in frames:
		var value := float(pcm.decode_s16(i * 2)) / 32768.0
		var band := high[0] * value + high_z1
		high_z1 = high[1] * value - high[3] * band + high_z2
		high_z2 = high[2] * value - high[4] * band
		# Soft saturation adds restrained transmitter colour. It never boosts
		# low-level audio; the following low-pass removes its upper harmonics.
		var driven := tanh(1.5 * band) / 1.5
		var sample := low[0] * driven + low_z1
		low_z1 = low[1] * driven - low[3] * sample + low_z2
		low_z2 = low[2] * driven - low[4] * sample
		filtered[i] = sample
		peak = maxf(peak, absf(sample))
	var attenuation := minf(1.0, 0.65 / peak)
	var fade_frames := mini(144, maxi(1, frames / 2)) # At most 6ms at either end.
	for i in frames:
		var fade := minf(1.0, minf(float(i), float(frames - 1 - i)) / fade_frames)
		output.encode_s16(i * 2, int(filtered[i] * attenuation * fade * 32767.0))
	return output


static func _radio_biquad(cutoff: float, high_pass: bool) -> PackedFloat64Array:
	# Butterworth HP/LP, normalised a0; transposed direct form II above.
	# https://www.w3.org/TR/audio-eq-cookbook/
	var angle := TAU * cutoff / SAMPLE_RATE
	var cosine := cos(angle)
	var alpha := sin(angle) / sqrt(2.0)
	var a0 := 1.0 + alpha
	var b0 := (1.0 + cosine if high_pass else 1.0 - cosine) * .5
	var b1 := -(1.0 + cosine) if high_pass else 1.0 - cosine
	return PackedFloat64Array([b0/a0, b1/a0, b0/a0, -2.0*cosine/a0, (1.0-alpha)/a0])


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
