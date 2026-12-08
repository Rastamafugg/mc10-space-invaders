# CG3 one-bit audio experiment

The standalone [`audio-experiment.s`](../src/audio-experiment.s) emits two
alternating pitches from the MC-10's one-bit sound output while retaining the
game's CG3/GYBR video mode. It uses the MC6803 output-compare timer, not an
MC6847 field-sync interrupt. It does not modify the Space Invaders game.

## Run

Build and launch the cassette from PowerShell:

```powershell
.\space-invaders.ps1 audio
.\space-invaders.ps1 audio-run
```

The image is `build/audio-experiment.c10`; `CLOADM` and `EXEC` are required
for a manual loader. As with the game, code at `$5000` requires expanded CPU
RAM. The static CG3 witness has a red upper half and blue lower half. The
three bytes of interrupt vector at `$4206-$4208` appear within the upper
half. The two alternating tones should remain audible while that display
mode stays selected.

## Implementation and timing

- The output compare is advanced by `$00A0` (160) E clocks from the previous
  compare, preserving cadence across interrupt entry delay. At the project's
  NTSC model of 894,886 E clocks/s, this is about 5,593 samples/s.
- Each interrupt adds the one-byte pitch step to an 8-bit phase accumulator.
  Its top bit selects `$24` or `$A4` for the `$BFFF` video/sound register.
  Both values retain the same CG3 mode and palette.
- The foreground reads the high byte of the interrupt count and alternates
  pitch steps `$14` and `$18` approximately every 0.37 seconds. At the
  modeled sample rate, these produce about 437 and 524 Hz. It increments
  `$00E5` to show that foreground execution continues between interrupts.
- P2.0 rises at ISR entry and falls before `RTI`, allowing a scope or logic
  analyzer to measure the ISR body on physical hardware. The current code
  also records its last `$BFFF` value at `$00E4` and its 16-bit sample count
  at `$00E2-$00E3` for emulator inspection.

Using [MAME's MC6803 instruction cycle table](https://github.com/mamedev/mame/blob/master/src/devices/cpu/m6800/m6801.cpp)
and [12-cycle interrupt entry](https://github.com/mamedev/mame/blob/master/src/devices/cpu/m6800/m6800.cpp),
the current ISR costs about 77 E clocks per normal sample and 83 when the
sample counter's low byte wraps. This is roughly 48% of a 160-clock period,
before any change made for the game. That is a model-based CPU budget, not a
physical measurement. An added game workload and real hardware timing still
need checking before adopting this rate.

The [MAME harness](../scripts/mame-audio-experiment.lua) loads the cassette,
checks both pitch settings and sound output levels, and verifies sample
cadence and foreground progress. To record its mixed audio, add
`-wavwrite build/audio-experiment.wav` to the MAME command. A run with MAME
0.289 produced **11,201 samples over 120 fields**, matching
`120 * 14,934 / 160 = 11,200.5`. The WAV showed stable portions near 440 Hz
and 520 Hz. This validates the emulator path; listening on a physical PAL
MC-10 and measuring its P2.0 pulses remain separate hardware checks.

## Why Plaszix's screen appears fluid

Disassembly of Plaszix v2 shows that each of its 16 rows selects a precomputed
pattern from a table. Sixteen straight-line `LDD`/`STD` pairs copy the row's
32 bytes to the 512-byte SG4/text screen. The code changes table indexes and
phase values between passes, then immediately redraws. It never inserts a
blank screen. Lookup avoids expensive pixel calculations, and unrolling
avoids loop branches for every byte pair. The previous image remains visible
until each replacement byte arrives, so a small change is perceived as
continuous motion. This is an explanation of the observed effect, not proof
that individual screen writes are synchronized to the raster. Tearing can
still occur, and video capture can conceal it.

The copy instructions alone take roughly `16 rows * 16 pairs * (5 + 5) =
2,560` E clocks under the MC6803 cycle model. Row setup, table selection,
music interrupts, and animation control add more work. Even so, the 512-byte
surface is small enough to redraw repeatedly within a roughly 14,934-clock
NTSC field budget. This is a feasibility estimate, not a measured Plaszix
frame rate, and the recorded machine is PAL.

Our CG3 image is 3,072 bytes, six times the Plaszix surface. Unrolling a
whole-screen copy would use substantial code space and would increase the
number of visible partial updates. The useful adaptation is to precompute
packed CG3 sprite rows or animation frames and unroll **small, frequently
changed spans**. Keep the existing committed screen-state records and
dirty-region updates so unchanged aliens, shields, and HUD bytes are not
rewritten. Preserve the live interrupt vector at `$4206-$4208`. Any future
audio integration must also let the high-rate ISR run during most rendering;
the game's current full-update `SEI` interval would interrupt the sound.
