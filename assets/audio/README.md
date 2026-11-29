# Original TALK-ON sound library

All clips in this directory are original deterministic synthesis, created for
this project. There are no third-party recordings, voices, or licensed samples.
The editable source is [`tools/build_audio.py`](../../tools/build_audio.py).

```sh
uv run --script tools/build_audio.py
uv run --script tools/build_audio.py --check-only
uv run --script tools/build_audio.py --check-only --preview /tmp/talk-on-sounds.wav
```

The shipped files are imported 22,050 Hz, mono, 16-bit PCM WAV assets. The game
does not synthesize audio at runtime. Loop streams are configured by the Sound
autoload. Circularly filtered noise and periodic slow modulation avoid loop
seams; one-shots use raised-cosine fades and return exactly to zero.

The revised engines use noise-excited combustion, subtle varying pulses,
airflow and quiet wandering casing resonances. They contain no steady 55 Hz
aircraft bass oscillator or 50 Hz generator sine stack. The falling-air effect
contains no pitched siren. Explosions have a softened 28 ms attack, filtered
debris and diffuse echoes rather than a close crack or sustained sub-bass tone.
All sounds remain original synthesis; no recorded samples were introduced.

Sources are set to modest RMS targets with peak ceilings, not normalized up
to full scale. Every source peaks at or below 0.50 (at least 6 dB of raw peak
headroom). The aircraft loop has RMS 0.072 and peak 0.420; the impact has
maximum 100 ms RMS 0.160 and peak 0.500. Playback attenuation and simultaneous
voice budgets belong to the Sound mixer; these files are deliberately quiet.

| Clip | Use |
| --- | --- |
| `wind_loop.wav` | Quiet room/outdoor wind bed |
| `generator_loop.wav` | Soft combustion and mechanical rattle, faded in with power |
| `aircraft_prop_loop.wav` | Broadband propeller/airflow pass with restrained engine pulses |
| `bomb_whistle.wav` | Soft unpitched falling-air rush before impact |
| `bomb_impact.wav` | Muffled distant thump, filtered debris and diffuse tail |
| `switch_click.wav` | Tactile control feedback |
| `paper_move.wav` | Plotting and paper movement |
| `teleprinter.wav` | Soft irregular mechanical keys for incoming orders |
| `radio_squelch.wav` | Short radio key/unkey burst |
| `radio_static_loop.wav` | Low radio noise during transmission/readback |

`Sound.start_session()` starts playback after the player enters the game.
`click()` and `paper()` are rate-limited UI hooks. `set_muted(bool)` controls
the two TALK-ON audio buses and saves the setting in `user://sound.cfg`.
World sounds pause with the mission, while ambience and generator duck.

`--check-only` verifies PCM format, headroom, DC, short-window energy, faded
one-shot boundaries and loop-boundary changes relative to ordinary sample
steps. The engines loop over 8 seconds, wind over 16 seconds, and radio static
over 6 seconds to reduce obvious repetition. The generator is deterministic;
the same source produces byte-identical WAVs on repeated builds.
