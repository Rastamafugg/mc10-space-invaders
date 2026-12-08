# Plaszix: audio and display without a frame interrupt

The linked [PLASZIX.C10 video](https://www.youtube.com/watch?v=hb84QH6-A_U)
describes a one-bit music and graphics demo by Simon Jonassen on a physical
Australian PAL MC-10 with an MCX128 expansion. The downloadable
[Plaszix v2 cassette](https://colorcomputerarchive.com/repo/MC-10/Software/Demos/Plaszix%20v2%20%28Simon%20Jonassen%29%20%28ML%29%20%2816K%29.zip)
is a machine-code program. The details below come from disassembling that
cassette. Its source code was not found, and the video may show a different
revision, so the binary is evidence for v2 rather than proof of every detail
of the recorded run.

## What the binary does

- Loads 4,129 bytes at `$5000`, with execution beginning at `$5000`.
  This requires expanded CPU RAM. The rendered 512-byte screen remains in
  the MC-10's internal video RAM; no MCX frame buffer or page flip appears
  in the disassembled display path.
- Sets the video/sound control base value to `$40`. The timer handler writes
  either `$40` or `$C0` to `$BFFF`, changing the one-bit audio output while
  preserving the video mode bits.
- Installs an output-compare interrupt handler at the ROM's RAM vector
  `$4206-$4208`. It sets the compare register to `$0096`, then writes to the
  free-running counter's high-byte address `$09` on entry. Per the
  [MC6801/MC6803 data sheet](https://mc6800catalogue.readthedocs.io/en/latest/_downloads/285a9ce8577c371402b2822c935365cc/MC6801-03-03NR.pdf),
  that counter write loads `$FFF8` regardless of the written value. Thus the
  nominal compare distance is 158 E clocks, around 5.7 kHz with a 0.895 MHz
  E clock. Interrupt latency and the PAL machine's actual clock require
  measurement before assigning an exact output rate.
- The handler at `$502F` updates two 16-bit phase values using self-modifying
  immediate operands, derives a one-bit output, and returns with `RTI`.
  The foreground routine at `$506B` advances music data and patches pitch
  operands. This is software sound synthesis on the MC-10's single sound bit;
  the video description calls it one-bit music.
- The foreground renderer at `$50A0` uses tables beginning at `$5800` and
  unrolled `LDD`/`STD` pairs to overwrite exactly `$4000-$41FF`: 512 bytes,
  the 32-by-16 alphanumeric/semigraphics display. The image changes through
  table indexes and phase values. It does not clear to a blank frame.
- The renderer runs repeatedly with interrupts enabled. Neither its main
  loop nor the audio handler reads the MC6847 field-sync signal or waits for
  a field interrupt.

This explains a stable-looking result without an FS-to-CPU connection: the
work is small, uses lookup tables and unrolled stores, and continuously
replaces displayed bytes. It does **not** establish vertical synchronization
or prove that no tearing occurs. The camera and display persistence can also
hide brief partial updates. The [MC6847 data sheet](https://people.ece.cornell.edu/land/courses/ece4760/ideas/mc6847.pdf)
documents FS timing; the software shown here never uses FS.

## Applying the technique to Space Invaders

| Plaszix v2 | Current game | Consequence |
| --- | --- | --- |
| 512-byte SG4/text surface | 3,072-byte CG3 surface | A whole-screen rewrite is six times larger before accounting for sprite calculations. Keep the game's dirty-region renderer. |
| High-rate output-compare audio | One output compare per predicted field | The MC6803 has one output-compare channel. A sound implementation must schedule both audio and game ticks from a common timing source. |
| Interrupts remain enabled while drawing | `game_update` runs under `SEI` | A high-rate audio interrupt would be blocked for the full update, producing audible gaps. |
| `$40`/`$C0` writes to `$BFFF` | CG3 mode `$24` | Audio writes must use `$24`/`$A4`, or the selected CG3 palette/mode will change. |
| ISR vector at `$4206-$4208` outside visible 512 bytes | Same vector inside visible CG3 RAM | Every CG3 write at those addresses can corrupt the vector; the renderer must protect that area. |

The practical sequence is:

1. Use the separate [audio experiment](audio-experiment.md) with a short
   output-compare ISR and `$24`/`$A4` writes. Its MAME cadence and CPU budget
   are recorded there; physical hardware remains to be measured. It schedules
   each compare from the previous compare value to avoid accumulating ISR
   latency.
2. Replace the game's frame-only timer schedule with a high-rate scheduler.
   Use a fractional tick accumulator or a 16-bit next-frame deadline checked
   by the high-rate handler; a fixed integer count of 158-cycle audio ticks
   would drift relative to the 14,934-cycle NTSC field model. Keep the ISR
   bounded and leave game logic in the foreground. Calibrate separately for
   PAL hardware.
3. Narrow interrupt masking to state swaps and individual vector-sensitive
   video writes. Do not hold `SEI` throughout `game_update`. Keep the
   `$4206-$4208` vector valid whenever audio interrupts are enabled.
4. Retain dirty-region drawing. Update changed sprite spans directly without
   clearing the full CG3 screen. Use the timing calibrator and external FS
   measurement to tune visual phase if tearing remains visible on hardware.

The demo validates a high-rate audio ISR coexisting with rapid display writes.
Its 512-byte renderer does not demonstrate that a full 3 KiB CG3 copy can fit
in vertical blank or be made atomic on the stock machine.
