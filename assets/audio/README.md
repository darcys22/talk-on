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
autoload; their filters and oscillator periods are circular to avoid seams.

| Clip | Use |
| --- | --- |
| `wind_loop.wav` | Quiet room/outdoor wind bed |
| `generator_loop.wav` | Low mechanical hum, faded in with the generator |
| `aircraft_prop_loop.wav` | Spatial propeller pass with approach/departure pitch |
| `bomb_whistle.wav` | Final cleared bomb run, immediately before impact |
| `bomb_impact.wav` | Impact crack, low pressure thump, and rumbling tail |
| `switch_click.wav` | Tactile control feedback |
| `paper_move.wav` | Plotting and paper movement |
| `teleprinter.wav` | Incoming orders |
| `radio_squelch.wav` | Short radio key/unkey burst |
| `radio_static_loop.wav` | Low radio noise during transmission/readback |

`Sound.start_session()` starts playback after the player enters the game.
`click()` and `paper()` are rate-limited UI hooks. `set_muted(bool)` controls
the two TALK-ON audio buses and saves the setting in `user://sound.cfg`.
World sounds pause with the mission, while ambience and generator duck.
