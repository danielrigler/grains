# grains

Six-voice granular sample player for [monome norns](https://monome.org/docs/norns/). Each voice runs several layers that drift inside a section you set, always in key. Shape it by hand or let randomize do the work.

<table>
  <tr>
    <td><img src="https://raw.githubusercontent.com/danielrigler/grains/refs/heads/main/docs/1.png" width="278"></td>
    <td><img src="https://raw.githubusercontent.com/danielrigler/grains/refs/heads/main/docs/2.png" width="278"></td>
  </tr>
  <tr>
    <td><img src="https://raw.githubusercontent.com/danielrigler/grains/refs/heads/main/docs/4.png" width="278"></td>
    <td><img src="https://raw.githubusercontent.com/danielrigler/grains/refs/heads/main/docs/6.png" width="278"></td>
  </tr>
</table>

## install

```
;install https://github.com/danielrigler/grains
```

Restart norns. On first launch grains installs its engine plugin, which is included, so no download is needed: press `K3`, then `K3` again to restart.

Grid is optional.

## start

`K1+K2` loads random files from `dust/audio` (set a folder under `PARAMS > SOURCE`), or hold `K3` to record input.
`K1+E1` sets Density. At zero you hear nothing.

## controls

| | |
| --- | --- |
| `E1` | Master Volume (Morph while morph is on) |
| `E2` / `E3` | Section start / width of selected voice |
| `K2` / `K3` | Select voice |
| `K1+E1` | Density |
| `K1+E2` / `E3` | Add/Remove Layers / Voices |
| `K2+E1` | Shuffle Volumes |
| `K2+E2` / `E3` | Selected / Other Volumes |
| `K3+E1` | Shuffle Pitches |
| `K3+E2` / `E3` | Selected / Other Pitches |
| `K1+K2+E1/E2/E3` | Tilt EQ / HPF / LPF |
| `K1+K3+E1/E2/E3` | Tuning / Energy / Pitch Change |
| `K1+K2+K3+E1/E2/E3` | Scale / Voice Spread / Layer Spread |
| `K2+K3+E1/E2/E3` | Reverb / Delay / Shimmer |
| `K1+K2` | Load Random Audio |
| `K1+K3` | Randomize |
| `K2+K3` | Lock Selected Voice |
| `K1+K2+K3` | Reseed Voices |
| `K1` hold | Morph on/off |
| `K2` / `K3` hold | Record to Selected / New Voice |
| `K1+K2` hold | Freeze Selected Voice |
| `K1+K3` hold | Freeze All |
| `K2+K3` hold | Undo |
| `K1+K2+K3` hold | Redo |

**Grid**

| | |
| --- | --- |
| rows 1-6 | voices: press to move the section, hold + press to set it |
| rows 7-8 | up / down per column, press both to reset |
| columns 1-11 | reverb, delay, shimmer, dimension, chorus, vibe, wobble, crush, spiral, octaver, glitch |
| columns 12-16 | region LFO, volume LFO, reseed / randomize, volume, density |

Both reverb keys freeze the reverb. Hold a voice row + column 15 for its volume, + column 16 to lock / freeze it.

## notes

- Pitch is relative to the source, so any sound works. *Pitch Amount* under `VOICES` blends from scale movement (FULL) to the original pitch (OFF).
- The more voices, the fewer layers each gets: 14, 10, 6, 5, 4, 4.
- Long files are sliced from a random position. *Slice Length* under `SOURCE` shows the real per-voice limit.
- Reverb *Type* (system / dattorro / bib / cybercity) is under `REVERB`. cybercity grows its tail with louder input; *Position* moves you from close to the far seats.
- The LPF, HPF and tilt EQ can each sit before or after the sound-shaping effects (bitcrush to multiband, including shimmer): see `FILTER > Position` and `EQ > Tilt Position` (both default to before). After still means before spiral, halo, delay and reverb, so tails ring out when you close the filter. Bass, mid and treble always come before the effects.
- With the filter after the effects there is one filter for the whole mix. Voices that *Voice Variance* makes darker stay darker, and locked voices keep their own filter settings.
- The bib reverb's `Shimmer` works both ways: positive values bloom an octave up, negative values an octave down, and 0 is off.
- Recordings and loops go to `dust/audio/grains/`.

## structure

- `grains.lua`: startup, screen loop, engine messages
- `lib/core.lua`: shared state, values queued for the engine
- `lib/params.lua`, `fxmenu.lua`: all parameters, active effects on top of the menu
- `lib/control.lua`, `keys.lua`, `gridui.lua`: encoders, key combos, grid
- `lib/voices.lua`: layers, sections, pitch and level per voice
- `lib/source.lua`, `rec.lua`: loading, recording, live input, loops
- `lib/view.lua`, `icons.lua`: screen, redraws only the voices that changed
- `lib/roll.lua`, `dice.lua`, `morph.lua`, `sync.lua`, `prog.lua`: randomize, morph, LFOs, chord progressions
- `lib/store.lua`, `undo.lua`: presets, settings, undo
- `lib/engine_grains.sc`: loads samples and passes values to the plugin
- `lib/plugin/`: the DSP, one UGen in C++ (`layers.h` for voices and live input, `effects.h` for the effects). The key lists in `engine_grains.sc` are the source of `keys.h`, so run `./build.sh` after changing them or any C++ file. It needs the SuperCollider plugin headers and the `aarch64` and `armhf` cross compilers.

## credits

- grains by @dddstudio
- based on [Graintopia](https://github.com/schollz/graintopia) by @infinitedigits
- dattorro reverb adapted from [fx_dverb](https://github.com/sonocircuit/fx_dverb) by @sonocircuit, bib reverb adapted from [bib](https://plinkysynth.com/docs/bib-manual) by Alex Evans and Ray Yokell, cybercity reverb adapted from [kCyberCity](https://github.com/airwindows/airwindows/tree/master/plugins/LinuxVST/src/kCyberCity) by Airwindows (MIT)
- contains code generated by Claude
