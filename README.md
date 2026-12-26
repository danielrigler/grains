# grains

Six-voice granular sample player for [monome norns](https://monome.org/docs/norns/). Each voice runs several layers that drift inside a section of a sample, always in key. Shape it by hand, let randomize do the work, or morph between two states.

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

- up to 6 voices and 24 layers, from files, recordings or live input
- 17 scales, chord progressions, volume, region and pitch LFOs
- more than 20 effects, including five reverbs
- randomize with locks, amount and glide time, undo and redo
- morphing between two complete states, by hand or by LFO
- loop recording and resampling back into a voice
- optional grid

**Contents:** [install](#install) · [quick start](#quick-start) · [how it works](#how-it-works) · [controls](#controls) · [grid](#grid) · [screen](#screen) · [samples](#samples) · [voices](#voices) · [LFOs](#lfos) · [randomize](#randomize) · [morph](#morph) · [recording](#recording) · [effects](#effects) · [presets](#presets) · [performance](#performance) · [structure](#structure)

## install

```
;install https://github.com/danielrigler/grains
```

Enter this in maiden, then restart norns. On first launch grains installs its engine plugin, which is included, so no download is needed: press `K3`, then `K3` again to restart. The same screen appears after an update that changes the plugin.

To update, use `PARAMS > OTHER > Check for Updates`. `Auto Update Check` looks for updates at every start.

## quick start

1. Press `K1+K2` to load four random files from `dust/audio`.
2. Turn `K1+E1` up to add layers. At zero you hear nothing.
3. Press `K1+K3` to randomize until you like it, or hold `K2+K3` to undo.
4. Select a voice with `K2` / `K3` and move its section with `E2` / `E3`.
5. Add effects with `K2+K3` + `E1` / `E2` / `E3`, or in `PARAMS`.

To start from your own sound instead, hold `K3` to record.

## how it works

A **voice** is one sample. It has a section (start and width), a volume and a pitch. A **layer** is one playhead in that voice: it loops a small range that slowly drifts inside the section, and now and then it jumps to another note of the scale, turns around, pans or fades. **Density** is the total number of layers, dealt out over all voices.

| voices | 1 | 2 | 3 | 4 | 5 | 6 |
| --- | --- | --- | --- | --- | --- | --- |
| layers per voice, at most | 14 | 10 | 6 | 5 | 4 | 4 |

Pitch is relative to the source, so any sound works.

## controls

*Hold* means one second.

| | |
| --- | --- |
| `E1` | Master volume, up to +6 dB, starts at -20 dB (Morph while morph is on) |
| `E2` / `E3` | Section start / width of the selected voice |
| `K2` / `K3` | Select voice |
| `K1+E1` | Density |
| `K1+E2` / `E3` | Add or remove layers of the selected voice / voices |
| `K2+E1` | Shuffle volumes (turn back to return) |
| `K2+E2` / `E3` | Volume of the selected voice / all others |
| `K3+E1` | Shuffle pitches (turn back to return) |
| `K3+E2` / `E3` | Pitch of the selected voice / all others |
| `K1+K2+E1` / `E2` / `E3` | Tilt EQ / HPF / LPF |
| `K1+K3+E1` / `E2` / `E3` | Tuning / Energy / Pitch Change |
| `K1+K2+K3+E1` / `E2` / `E3` | Scale / Voice Spread / Layer Spread |
| `K2+K3+E1` / `E2` / `E3` | Reverb / Delay / Shimmer |
| `K1+K2` | Load random audio |
| `K1+K3` | Randomize |
| `K2+K3` | Lock the selected voice |
| `K1+K2+K3` | Reseed voices |
| `K1` hold | Morph on / off |
| `K2` / `K3` hold | Record to the selected / a new voice |
| `K1+K2` hold | Freeze the selected voice |
| `K1+K3` hold | Freeze all |
| `K2+K3` hold | Undo |
| `K1+K2+K3` hold | Redo |

- **Lock** protects a voice from loading and randomizing. When you randomize, it keeps its own tuning, filter and motion settings.
- **Freeze** stops the drift, so the voice keeps looping where it is. You can still move and resize its section by hand or with morph, and the layers move along with it. Randomize leaves the section alone. On a live voice it also stops the recording.

## grid

Made for a varibright 128 grid. toga and midigrid work too, if they are installed.

| | |
| --- | --- |
| rows 1-6 | One voice each: press to move its section, hold one key and press another to set start and end |
| row 7 / row 8 | Up / down for the control in that column, hold to keep moving |
| rows 7 and 8 together | Off, or back to the default |

| column | control |
| --- | --- |
| 1-11 | Reverb, delay, shimmer, dimension, chorus, vibe, wobble, bitcrush, spiral, octave down, glitch |
| 12 / 13 | Region LFO depth / volume LFO depth |
| 14 | Row 7 reseeds, row 8 randomizes |
| 15 | Volume of the selected voice |
| 16 | Density |

- Both reverb keys freeze the reverb.
- Hold a voice row and use column 15 for the volume of that voice, column 16 to lock it (row 7) or freeze it (row 8).
- Holding a voice row also catches a section that is moved by the region LFO.

## screen

- Each voice shows its waveform. Dotted lines mark the section. The bar on the left line is the volume, the bar on the right line the pitch, up or down from the middle.
- Each horizontal line is a layer with its loop range and playhead.
- Corner marks mean locked, blinking layer ends mean frozen.
- Small icons at the bottom right show the active effects, brighter means more. The icon of a locked effect blinks slightly.

## samples

wav, aif, flac and ogg, mono or stereo. The first entries in `PARAMS` pick a file per voice, and a new slot shows up as you fill them.

`PARAMS > SOURCE`

| | |
| --- | --- |
| `Unload All` | Empties all voices |
| `Load Random` | Same as `K1+K2`: new files for all voices that are not locked |
| `Load 1 Random` to `Load 6 Random` | Loads that many voices |
| `Folder` | Where random files come from. Up to 2000 files, 6 folders deep |
| `Re-scan Folder` | Finds files you added while grains was running |
| `Slice Length` | Long files are cut to this length, starting at a random spot |
| `Normalize` | Evens out the level between samples |
| `Re-slice` | Takes a new random slice of the same files |

Memory is shared by all voices. With six voices each one can hold about 1:27 in stereo or 2:55 in mono. `Slice Length` shows the limit when you get close to it.

## voices

`PARAMS > VOICES`

| | |
| --- | --- |
| `Density` | Total number of layers |
| `Pitch Amount` | FULL moves in the scale, OFF plays everything at its original pitch and forwards, in between is a blend |
| `Tuning` | Transposes everything |
| `Scale` | 17 chords and scales, from octaves to chromatic |
| `Voice Spread` / `Layer Spread` | How far voices / the layers in a voice are apart in the scale |
| `Voice Variance` | How different voices are in speed, brightness and level |
| `Energy` | How fast layers drift, pan and swell. OFF at the minimum |
| `Pitch Change` | How often layers pick a new note. OFF at the minimum |
| `Reverse Chance` | How many layers run backwards |
| `Rate Slew` | Glide time between notes |
| `Pan Width` | How wide layers move in stereo |
| `Level Floor` | How far layers fade as they swell: 0 % fades to silence, 100 % keeps them steady |
| `Freeze All` | Stops all drift |

**Chord progressions:** `Progression` moves all voices through a set of chords, a random walk, or your own four steps (`custom`, then `Prog Step 1-4`). `Prog Time Base` and `Prog Every` set the pace in bars or seconds, `Prog Chance` how likely each change is. The chords follow the scale.

`PARAMS > OTHER > Output Limiter` catches peaks at the very end, so loud sounds don't clip. It is ON by default, your choice is remembered and presets don't change it. It adds 4 ms of delay.

`PARAMS > PER VOICE` has start, width, volume and pitch of every voice, handy for MIDI mapping.

## LFOs

`PARAMS > LFO`. All three have eight shapes (sine, triangle, ramp up, ramp down, square, smooth rand, drunk, sample+hold) and run free or in time with the norns clock.

- **Volume LFO:** voices take turns getting louder, while the total level stays about the same.
- **Region LFO:** animates the sections. `Mode` `scan` moves them, `breathe` changes their width, `orbit` does both. `Spread` offsets the voices from each other.
- **Pitch LFO:** `Mode` `smooth` is vibrato, `scale` steps through the scale. `Spread` offsets the voices here too.

`Lock Parameters` keeps randomize away from the LFOs. It is on by default.

## randomize

`K1+K3` rolls a new state, `K1+K2+K3` (reseed) only moves the layers to new places and keeps all settings.

`PARAMS > RANDOMIZE`

| | |
| --- | --- |
| `Roll Amount` | How far each roll moves from the current state |
| `Roll Time` | Instant, or a glide of up to two minutes |
| `tune` | Scale, tuning, spread and the notes of the layers |
| `motion` | Energy, pitch change, slew, reverse, level floor |
| `space` | Pan width, variance |
| `shape` | Sections |
| `voice` | Volume and pitch per voice |
| `effects` | Which effects are on, and their settings |

Set a part to `hold` to keep it. This menu and the effect locks are remembered: they stay the way you set them after a restart, and neither presets nor undo change them. At most four effects are switched on per roll. While a voice is locked, scale and tuning stay as they are.

The LFOs and every effect group end with `RaNd0m1ze!` and `Lock Parameters`. `RaNd0m1ze!` gives that effect new settings and leaves its `Mix` alone. Tape, stereo, chorus, octaver, multiband and maximizer have no single `Mix`, so they get new amounts too. The line says `(locked)` while the effect is locked, then the trigger does nothing. `Lock Parameters` keeps randomize away from the effect.

Undo and redo go back 10 steps and cover randomizing, reseeding, loading, volume and pitch moves, scale and spread, `Clear All`, and sections set on the grid.

## morph

Morph blends between two states, A and B, including sections, tuning and effects.

1. Hold `K1` to turn morph on. You are at A.
2. Turn `E1` all the way to B and change things, or randomize.
3. Turn `E1` to move between them.

At either end you edit that end. `PARAMS > MORPH` also has `Store A`, `Store B` and `Clear Morph`, and an `LFO` that moves the morph for you (`Depth`, `Shape`, `Time Base`, `Division` or `Free Cycle`, `Smoothing`). Turning the morph by hand stops the LFO. Samples, LFOs, progressions, freezes and the reverb type are not morphed.

## recording

Everything is saved to `dust/audio/grains/`. The settings are in `PARAMS > RECORD`.

**Record input:** hold `K2` to record into the selected voice, or `K3` for a new one. Any key stops. `Gain`, `Max Time`, `Normalize`, `Source` (stereo, mono sum, left, right) and `Monitor` apply.

**Live input:** set `Hold K2/K3` to `go live`, and the same keys start a live voice that keeps recording into a loop while its layers play it. Hold again to stop, the sound stays. One voice can be live at a time.

| | |
| --- | --- |
| `Live Source` | `input`, or `resample` to feed grains its own output |
| `Live Length` | Length of the loop, 2 to 30 s |
| `Live Overdub` | How much of the old sound stays on each pass |
| `Live Monitor` | Lets you hear the input directly |
| `Save Live!` | Writes the live loop to a file |

**Record a loop:** `RECORD LOOP!` records the output as a seamless loop of `Loop Length`, with the end faded into the start over `Crossfade`. `BOUNCE to Active` also loads it into the selected voice, `BOUNCE to New` into a free one.

`Clean Input Recordings!` and `Clean Loops!` delete recordings that no loaded voice and no preset uses. They ask first.

The norns input monitor is off while grains is running.

## effects

Active effects move to the top of `PARAMS`, followed by `Clear All`. All effects are off at `Mix` 0 and then use no CPU.

**Order:** voices (with LPF and HPF) > bitcrush > resonate > EQ > tilt > wavefold > ringmod > shaper drive > drive > fuzz > glitch > wavesets > tape > octaver > spectral > remap > shimmer > prism > chorus > multiband > haas > spiral > halo > delay > reverb > maximizer > rotation > sub bass > width > limiter.

`FILTER > Position` and `EQ > Tilt Position` can move the filter and the tilt EQ after multiband. That is still before spiral, halo, delay and reverb, so tails ring out when you close the filter.

`TAPE > Position` can move the tape effects after the reverb, so they color the whole sound, tails included, like a mix recorded to tape. `Shaper Drive` stays with the distortions. The `system` reverb is part of norns, so it always comes last.

### space

- **REVERB:** five types. `Decay` is the length of the tail, `Damping`, `Pre Delay`, `Mod Depth` and `Mod Rate` shape it where the type has them. `Delay > Reverb` sets how much of the delay, halo and spiral goes into the reverb, `Freeze` holds the tail forever.
  - `system`: the norns reverb, set up in `PARAMS > REVERB` of norns
  - `dattorro`: classic plate
  - `bib`: lush, with a built-in `Shimmer` that blooms an octave up (positive) or down (negative)
  - `cybercity`: big halls whose tail grows with louder input. `Position` goes from close and bright to the far seats with a big, late wash
  - `galactic`: huge and wide, for pads and drones. `Size` goes from a small room to a vast space, `Damping` darkens it, `Mod Depth` and `Mod Rate` set the slow stereo detune
- **DELAY:** up to 5 s, free or synced. `L/R Ratio` gives each side its own time, `Mod Depth` / `Mod Freq` add wobble, `Ping-Pong` moves the repeats across the stereo field, `Ducking` keeps them out of the way while something plays. `Feedback` above 100 % builds up.
- **HALO:** two warm, saturated echoes, at the set time and at three quarters of it. `Depth` and `Rate` move them, `Saturation`, `Tone` and `Low Cut` set the color.
- **SPIRAL:** an echo in time with the clock, where every repeat moves one step further up or down (`Rise`). At the edge of its range it folds back and keeps going, like an endless staircase. `Division` sets the time, `Span` how far it travels first, `Feedback` how many steps you hear, `Glide` bends the pitch along the way, `Tone` sets the brightness and `Spin` moves the repeats around you.

### pitch and highs

- **SHIMMER:** pitch-shifted echoes, two octaves down to two up (`Pitch Shift`). `HPF` sets what gets shifted, `LPF` how bright it is, `Variance` detunes at random, `Delay` and `Feedback` stretch it. `Mix Mod` lets the amount wander.
- **PRISM:** clean, in-tune highs one octave, an octave and a fifth, and two octaves above the sound. `Tone` sets how high it starts, `Color` goes from round to glassy, `Crisp` adds bite to attacks, `Motion` lets the layers drift, `Ring` is the tail. Bright sounds get less of it.
- **OCTAVER:** `Up` and `Down` add an exact octave, also to chords. `Detune` widens it.

### distortion

- **DRIVE:** two-stage tube-style overdrive that keeps chords and bass clear. `Drive` is the amount, `Style` goes from warm tube to hard crunch, `Tone` sets the top end.
- **FUZZ:** thick and sustained. `Gain` sets the sustain, `Bias` starves the circuit, so it gets nasal, then sputters and gates. `Sub Octave` and `Octave Up` add octaves, `Tone` goes from dark over scooped to bright.
- **BITCRUSH:** lowers sample `Rate` and `Bits`. `Mix Mod` lets the amount wander.
- **WAVEFOLD:** folds the wave back on itself. `Drive` adds folds, `Symmetry` makes them lopsided.
- **RINGMOD:** metallic to tremolo depending on `Freq`, `Sweep` keeps it moving.
- **SUB BASS:** adds a deep, clean sub to almost any sound. It listens for the lowest clear note, plays it one or more octaves lower as a pure tone and follows the loudness of your sound. Bass that is already there is reinforced, not cancelled. `Note` can also hold one fixed note, which suits drums and noise. `Range` is the octave the sub plays in, `Punch` drops the pitch on every attack like a kick drum, `Growl` adds overtones so you also hear it on small speakers, `Length` is how long it rings, `Glide` how smoothly it moves between notes. It listens before delay and reverb, so the bass stays tight.
- **MULTIBAND:** `Comp` is a three-band compressor that brings up quiet detail.
- **MAXIMIZER:** clarity and punch in the style of the BBE Sonic Maximizer. It delays the lows by about 2 ms and the mids by 0.5 ms, so attacks come through first. `Process` lifts the highs by up to 12 dB, a bit less when the sound is already bright, `Lo Contour` lifts the bass by up to 10 dB. It adds level, so turn down if it gets too loud. Use `Lock Parameters` to keep your setting when you randomize.

### tape

- `Tape Sim`: Airwindows ToTape9. `Tape Input` is how hard you hit the tape, `Tape Output` the level after it, `Tape Tilt` and `Tape Shape` the tone, `Tape Flutter` and `Tape Flutter Speed` the movement, `Head Bump` and `Head Freq` the bass boost. `Tape Bias` above 57 % soaks up highs, below 50 % it gets grainy.
- `Saturation` and `Shaper Drive`: two simple, soft ways to add warmth.
- `Wobble`: wow and flutter. `Wow Depth`, `Wow Speed`, `Flutter Depth`, `Flutter Speed` and `Flutter Var` appear once it is on.
- `More Tape`: a worn cassette with hiss, dull highs and an unsteady motor.
- `Position`: before the reverb, or after it to color the tails too.

### texture

- **WAVESETS:** cuts the sound where the wave crosses zero, then repeats and rearranges the pieces. `Size` goes from buzzing single waves to longer fragments, `Repeat` is the most repeats, `Shuffle`, `Flip`, `Pitch` and `Skip` are the chances for an earlier piece, a reversed one, a jump in pitch or silence. `Melt` blends the pieces, `Grit` roughens them. Attacks always come through.
- **SPECTRAL:** works on single partials. `Blur` turns them into long tails, `Thin` keeps only the strongest, `Scatter` delays each part of the spectrum differently, `Freeze` holds the sound. Adds about 0.1 s of latency.
- **REMAP:** moves the partials of the sound to new pitches. `Stretch` sets how: 100 % is normal, above that a string turns into a bell and then a gong, below that the partials squeeze together until everything is one note at 0 %, and -100 % is a mirror where high becomes low. `Center` is the note everything mirrors or stretches around. Attacks come through first, then slide to their new pitch. Best on pads, strings, piano and voices; low, dense chords can get muddy. Adds about 0.1 s of latency.
  - A mirror turns major into minor. To stay in key, set `Center` to the second note of a major key (D for C major), or halfway between the two thirds (`D#3/E3` for C major) to get C minor.
- **GLITCH:** catches short pieces and stutters them. `Glitch` is how often, `Min Length` / `Max Length` and `Max Stutters` set the pieces, `Reverse Chance`, `Pitch Chance`, `Gate` and `Decay` shape them.
- **RESONATE:** five tuned resonators. `Type` makes them pure `sines`, or `strings` with full overtones that ring along with the sound. `Root` and `Voicing` set the chord, `Decay` how long it rings. It follows tuning and progressions, and with voicing `scale` also the scale.

### tone and stereo

- **FILTER:** `LPF`, `Resonance`, `HPF`. Before the effects each voice has its own filter, varied by `Voice Variance`. After them there is one for the whole mix, but darker and locked voices keep theirs.
- **EQ:** `Bass`, `Mid`, `Treble` and `Tilt`.
- **CHORUS:** `Dimension` is wide and subtle, `Stereo Chorus` classic, `Vibe` a slow, drifting detune. `Vibe Drift` sets its speed and appears once `Vibe` is on.
- **STEREO:** `Width`, `Haas Effect` (right side slightly late), `Binaural Pan` (natural panning for headphones), `Rotation` (turns the stereo field).

## presets

Use the norns `PSET` menu. A preset stores all settings, the samples with their slices, layer positions, voice locks and both morph states. Save a live loop with `Save Live!` first, otherwise it is not part of the preset.

Recording settings, folder, slice length, normalize, reverb type, binaural pan, the `RANDOMIZE` menu and the effect locks are remembered between sessions without a preset.

## performance

If you hear crackles, lower `Density` or turn off effects. Spectral, prism, remap, the cybercity reverb and tape sim need the most.

## structure

- `grains.lua`: startup, screen loop, engine messages
- `lib/core.lua`: shared state, values queued for the engine
- `lib/params.lua`, `fxmenu.lua`: all parameters, active effects on top of the menu
- `lib/control.lua`, `keys.lua`, `gridui.lua`: encoders, key combos, grid
- `lib/voices.lua`, `scale.lua`, `pit.lua`: layers, sections, pitch and level per voice, scales, layer drift
- `lib/source.lua`, `tape.lua`, `rec.lua`: loading, file scan, recording, live input, loops
- `lib/view.lua`, `icons.lua`: screen, redraws only the voices that changed
- `lib/roll.lua`, `dice.lua`, `shuffle.lua`, `morph.lua`, `sync.lua`, `prog.lua`: randomize, shuffles, morph, LFOs, chord progressions
- `lib/store.lua`, `undo.lua`: presets, settings, undo
- `lib/installer.lua`: plugin install and updates
- `lib/engine_grains.sc`: loads samples and passes values to the plugin
- `lib/plugin/`: the DSP, one UGen in C++ (`layers.h` for voices and live input, `effects.h` for the effects, `transform.h` for Wavesets and Spectral, `bass.h` for Sub Bass, `remap.h` for Remap, `tuned.h` for the octaver and strings, `dirt.h` for Drive and Fuzz, `spiral.h` for Spiral). The key lists in `engine_grains.sc` are the source of `keys.h`, so run `./build.sh` after changing them or any C++ file. It needs the SuperCollider plugin headers and the `aarch64` and `armhf` cross compilers.

## credits

- grains by @dddstudio
- based on [Graintopia](https://github.com/schollz/graintopia) by @infinitedigits
- dattorro reverb adapted from [fx_dverb](https://github.com/sonocircuit/fx_dverb) by @sonocircuit, bib reverb adapted from [bib](https://plinkysynth.com/docs/bib-manual) by Alex Evans and Ray Yokell, cybercity and galactic reverbs adapted from [kCyberCity](https://github.com/airwindows/airwindows/tree/master/plugins/LinuxVST/src/kCyberCity) and [Galactic](https://github.com/airwindows/airwindows/tree/master/plugins/LinuxVST/src/Galactic) by Airwindows (MIT), tape sim adapted from [ToTape9](https://github.com/airwindows/airwindows/tree/master/plugins/LinuxVST/src/ToTape9) by Airwindows (MIT)
- contains code generated by Claude
