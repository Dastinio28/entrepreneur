# Audio levels (measured 2026-11-22)

Every sound is normalised so the sliders can all sit at 1.0 (the new default) and each category
plays at its target loudness. Measured with ffmpeg 9.0 `ebur128=peak=true`.

| Category | Target | Result | True peak |
|---|---|---|---|
| UI clips (11) | -20 LUFS | -19.9 to -20.2 for 7 clips; the 4 sharpest transients (`click_001` -24.5, `tick_001` -23.1, `click3` -21.9, `rollover1` -21.0) are peak-limited | all <= -1.3 dBTP |
| Footsteps (10) | -24 LUFS | -23.9 to -24.4 | <= -3.7 dBTP |
| Office room tone | -30 LUFS integrated | -30.0 | -16.6 dBFS |
| Street bed | -30 LUFS integrated | -30.0 | -14.4 dBFS |

Before normalising, the clips ranged from -11.5 to -25.8 LUFS and three of them (`error_001`,
`tick_001`, `rollover1`) peaked at or above 0 dBFS (up to +0.7 dBTP).

## How loudness is judged
- A clip shorter than the 400 ms BS.1770 gating block reads as silence in a single pass. Each clip
  is looped to 6 s first, so the figure is the clip's loudness over its own duration.
- `normalize.sh` measures, applies `target - measured` dB, then a fast limiter at 0.84 (about
  -1.5 dBFS) keeps the true peak under -1 dBTP, and re-encodes to Ogg Vorbis (q6). It is
  idempotent apart from re-encoding losses; run it from this folder.
- The ambience beds are synthesised (`scripts/audio/ambience_synth.gd`). Their trims
  `OFFICE_GAIN_DB` (-10.6) and `STREET_GAIN_DB` (-8.4) came from the measurement of the exported
  loops (`scripts/audio/ambience_export.gd`, then ffmpeg ebur128). Re-measure after changing the synthesis.

## Gains in the game
- Bus layout: Master (limiter ceiling -1 dB), Music-Ambience, SFX, UI all at 0 dB; the user sliders
  default to 1.0.
- UI sounds: mix offset per sound in `AudioManager.UI_SOUNDS` (0 dB for feedback sounds, -2 to -3 dB
  for open/close/select/tick, -8 dB for hover).
- Founder footsteps: offset -1.5 dB (walking) to +1.5 dB (running) on the -24 LUFS files, so about
  -25.5 to -22.5 LUFS.
- Other people's footsteps: 3D (`AudioStreamPlayer3D`), -5 dB against the founder's, inverse-square
  distance falloff with a 16 m audible range, a further -9 dB when the walker and the listener are
  on different sides of the office wall, a pool of 4 voices (a step is dropped when all are busy).
- Ambience crossfades by zone (`AudioZones`); at full level each bed is -30 LUFS, the street leaks at
  30 % (about -10 dB) into the office.

## Footstep cadence
Steps are locked to the animation: the locomotion blend space is synchronised (`sync = true`), the
founder's `AnimationTree` playback position gives the cycle phase (`CharacterRig.locomotion_phase`),
and a step fires when the phase crosses 0.0 or 0.5 (the lowest point of the root bounce in the
Kenney walk and sprint clips, i.e. when a foot lands). When the animation phase is unavailable
(seated, no tree) the clip-length cadence in `FootstepLogic` is used instead.

## Not judged
These are numbers, not listening: nobody has heard the mix on speakers or headphones yet.
