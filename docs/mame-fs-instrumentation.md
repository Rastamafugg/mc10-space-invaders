# MAME FS and visible-RAM write instrumentation

The automatic calibration path uses a small source patch against MAME 0.289:

patches/mame0289-mc10-fs-write-probe.patch

The patch changes only the base mc10 driver. It connects the existing MC6847
fsync callback to two destinations:

1. An internal driver latch and edge counter.
2. A MAME output named fsync on the mc6847 device.

It also installs a write tap over the MC-10 CG3 surface, $4000-$4BFF.
Every CPU write is classified using the FS level present at that write. The
tap does not change the written byte or the normal memory path.

## Diagnostic block

The patch maps $BFE0-$BFEF in the base MC-10 address space. Reads are
little-endian for all two-byte values.

| Address | Meaning |
| --- | --- |
| $BFE0 | Signature $A5 |
| $BFE1 | Layout version $01 |
| $BFE2 | Current FS level, 0 or 1 |
| $BFE4-$BFE5 | FS transitions since reset |
| $BFE6-$BFE7 | CG3 writes since probe reset |
| $BFE8-$BFE9 | CG3 writes while FS was high |
| $BFEA-$BFEB | CG3 writes while FS was low |
| $BFEC-$BFED | Last CG3 write address |
| $BFEE | Last CG3 write data |
| $BFEF | Write $A5 to clear counters |

Counters saturate at $FFFF. The automatic harness samples short windows, so
the 16-bit counters cannot wrap during a candidate. The block is diagnostic
state in the emulator and is not required by the game image.

## Automatic calibration procedure

Build the image, apply the patch to a MAME 0.289 source tree, and build an
instrumented MAME binary. Then run the following from PowerShell:

    $env:MC10_MAME_TIMING = "E:\path\to\instrumented\mame.exe"
    .\scripts\mame-auto-calibrate.ps1

The WSL launcher is:

    bash scripts/mame-auto-calibrate.sh

It selects `MC10_MAME_TIMING` when set, otherwise it checks the generated
binary at `/mnt/e/tools/mame0289-mc10-fs-instrumented`, then a local build
artifact and finally `mame` in `PATH`. `MC10_MAME_ROMPATH` may be set to a
WSL or Windows ROM directory; Windows paths are converted with `wslpath`.
The launcher verifies that the selected file is a Linux ELF, probes it before
starting MAME, builds the cassette if needed, and validates the JSON result.
If the ELF requires a newer glibc or libstdc++ than the WSL distribution has,
the launcher reports that directly; rebuild the patched MAME inside WSL or
use a compatible Linux runtime.

The script waits for the cassette-loaded program to enter the startup demo.
It then:

1. Sweeps phase from -$0400 through +$0400 in eight E-clock increments.
2. Repeats a smaller period sweep from nominal minus 16 through nominal plus
   16 E clocks.
3. For each candidate, re-anchors the runtime compare, clears the probe, and
   samples eight complete game-demo fields.
4. Ranks candidates by the fraction of writes in the configured unsafe FS
   level, requiring a nontrivial write count.
5. Writes the winning runtime pair, accepts the demo, and starts the normal
   game.

The result is written to build/mame-auto-calibration.json, and the accepted
game screen is saved as build/mame-snapshots/mame-auto-calibration.png.
The current default treats FS low as the safe interval to match the project's
MC-10 timing model. The harness reports both high and low counts; if a target
MAME revision or board-level polarity uses the opposite convention, change
SAFE_FS_LEVEL in scripts/mame-auto-calibrate.lua before trusting the winner.

This result is an emulator calibration, not a proof that an unmodified MC-10
has a CPU-readable FS input. The physical transfer is the selected period and
phase pair, followed by the same startup demo and visual check on the target
display.

## Runtime controls on hardware

While CAL is shown in the upper-left margin:

| Key | Action |
| --- | --- |
| W / S | Decrease or increase phase by eight E clocks |
| A / D | Decrease or increase period by one E clock |
| R | Restore nominal period and phase |
| Enter | Accept the current pair and start the game |

The game demo uses the production dirty-region paths. The player is always
drawn last, and the formation test retains internal gaps so eliminated
enemies do not force a full-row redraw.
