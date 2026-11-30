extends Node
## Production pilot DSP: radio bandwidth without loudness jumps or persistent noise.

var _failures: PackedStringArray = []


func _ready() -> void:
	_test_bandwidth()
	_test_boundaries()
	await Sound.shutdown()
	if _failures.is_empty():
		print("VOICE AUDIO TEST PASSED")
		get_tree().quit(0)
	else:
		for failure in _failures: printerr("FAILED: " + failure)
		print("VOICE AUDIO TEST FAILED (%d)" % _failures.size())
		get_tree().quit(1)


func _check(condition: bool, message: String) -> void:
	if not condition: _failures.append(message)


func _tone(hz: float, seconds: float = .4, amplitude: float = .20) -> PackedByteArray:
	var pcm := PackedByteArray()
	pcm.resize(int(seconds * VoiceAudio.SAMPLE_RATE) * 2)
	for i in pcm.size() / 2:
		pcm.encode_s16(i*2, int(sin(TAU*hz*i/VoiceAudio.SAMPLE_RATE)*amplitude*32767))
	return pcm


func _middle_rms(pcm: PackedByteArray) -> float:
	return float(VoiceAudio.pcm_metrics(pcm.slice(2400, pcm.size()-2400)).rms)


func _component(pcm: PackedByteArray, hz: float) -> float:
	var real := 0.0
	var imaginary := 0.0
	var begin := 2400
	var end := pcm.size()/2-2400
	for i in range(begin,end):
		var value := float(pcm.decode_s16(i*2))/32768
		var phase := TAU*hz*i/VoiceAudio.SAMPLE_RATE
		real += value*cos(phase)
		imaginary += value*sin(phase)
	return 2.0*sqrt(real*real+imaginary*imaginary)/(end-begin)


func _test_bandwidth() -> void:
	var gains := {}
	for hz: float in [80.0, 100.0, 500.0, 1000.0, 2000.0, 8000.0, 10000.0]:
		var input := _tone(hz)
		var filtered := VoiceAudio.radio_pcm(input)
		gains[hz] = _middle_rms(filtered) / _middle_rms(input)
		_check(filtered.size() == input.size(), "filtering preserves the recording duration at %d Hz" % hz)
		print("VOICE BAND %dHz gain=%.5f" % [hz, gains[hz]])
	for hz: float in [500.0, 1000.0, 2000.0]:
		_check(float(gains[hz]) >= .70 and float(gains[hz]) <= 1.05, "speech-band consonants and figures remain audible without gain inflation at %d Hz" % hz)
	_check(float(gains[100.0]) < float(gains[1000.0]) * .14, "radio bandwidth removes low rumble rather than retaining a full-range voice")
	_check(float(gains[8000.0]) < float(gains[1000.0]) * .10, "radio bandwidth removes high-frequency studio detail")
	_check(float(gains[10000.0]) < .02, "near-Nyquist input cannot become audible bright feedback")
	var quiet := _tone(1000, .4, .002)
	_check(_middle_rms(VoiceAudio.radio_pcm(quiet)) <= _middle_rms(quiet)*1.05, "quiet microphone/provider noise is never automatically amplified")


func _test_boundaries() -> void:
	var silence := PackedByteArray()
	silence.resize(VoiceAudio.SAMPLE_RATE)
	silence.fill(0)
	_check(VoiceAudio.radio_pcm(silence) == silence, "silent speech stays exactly silent without an invented hiss or tail")
	_check(VoiceAudio.radio_pcm(PackedByteArray()).is_empty(), "an empty clip stays empty")
	var input := _tone(1000, .4, .95)
	var output := VoiceAudio.radio_pcm(input)
	_check(output == VoiceAudio.radio_pcm(input), "filter state is local to one finite utterance and deterministic")
	_check(float(VoiceAudio.pcm_metrics(output).peak) <= .651, "full-scale speech remains within the fixed pilot-voice peak budget")
	_check(output.decode_s16(0) == 0 and output.decode_s16(output.size()-2) == 0, "short fades make both voice boundaries click-free")
	var third := _component(output,3000)/_component(output,1000)
	_check(third < .12, "loud speech receives mild colour without square-wave-like harmonic distortion")
	print("VOICE COLOUR loud third/fundamental=%.5f" % third)
	var maximum_step := 0.0
	for i in range(1, output.size()/2):
		maximum_step = maxf(maximum_step, absf(float(output.decode_s16(i*2)-output.decode_s16((i-1)*2)) / 32768))
	_check(maximum_step < .25, "bounded 1kHz speech cannot turn into hard-edged square-wave feedback")
	var odd := input.duplicate()
	odd.append(0xff)
	_check(VoiceAudio.radio_pcm(odd) == output, "an incomplete PCM sample is discarded without extending the clip")
	var impulse := PackedByteArray()
	impulse.resize(VoiceAudio.SAMPLE_RATE * 2)
	impulse.fill(0)
	impulse.encode_s16(400,32767)
	var ring := VoiceAudio.radio_pcm(impulse)
	_check(float(VoiceAudio.pcm_metrics(ring.slice(ring.size()-4800)).peak) == 0.0, "filter ringing dies inside the clip and cannot leave a sustained noise")
	for count in [1,2,3,31]:
		var short := PackedByteArray()
		short.resize(count*2)
		short.fill(0xff)
		_check(VoiceAudio.radio_pcm(short).size() == short.size(), "very short clips retain their finite sample count")
