# CG3 game layout

The game target is a cassette-loadable MC6803 program at `$5000`. It selects
MC6847 CG3 with `$BFFF=$24`, using the GYBR palette. The display is 128×96
pixels, four colors, two bits per pixel, and occupies `$4000-$4BFF` with 32
bytes per scanline.

## Composition

The playfield is arranged for the MC-10's horizontal monitor presentation:

| Region | CG3 coordinates | Content |
| --- | --- | --- |
| Bonus lane | y=0–3 | Two alternating 8×4 UFO frames |
| Formation | y=4, 11, 18, 25, 32 | Five rows of eleven 8×5 aliens: one squid row, two crab rows, two octopus rows |
| Shields | x=8, 40, 72, 104; y=70–76 | Four destructible 16×7 shields, each formed by two adjacent tiles |
| Active ship | y=82–86 | 8×5 player cannon that moves one pixel per field |
| Ground | y=88 | One green scanline across the full width |
| Status row | y=90–95 | Four 4×5 score digits at y=90 and three 8×4 life cells at y=92 |

The alien formation starts at x=8 with a ten-pixel horizontal pitch and a
seven-scanline vertical pitch. Each alien type has two animation frames,
each packed for all four horizontal offsets within a CG3 byte. The UFO
ends at scanline 3, immediately above the formation. The player bullet is
1×5 and launches from the cannon's left center pixel. The alien shot is a
two-frame 2×5 zig-zag. Each projectile saves one video byte per scanline,
draws only its lit pixels, and restores the saved bytes when it moves.

| Value | GYBR color | Usage |
| ---: | --- | --- |
| 0 | green | Crabs, shields, cannon, UFO, life icons, player shots, and ground |
| 1 | yellow | Aliens, shields, cannon, UFO, HUD, and projectiles |
| 2 | blue | Background and damaged shield pixels |
| 3 | red | Squids, octopuses, cannon, UFO, life icons, and alien shots |

Run `python3 scripts/make_tilesheet_8x8.py` with Pillow to regenerate
the PNG artwork and `src/sprites-8x8.inc`. The `--check` option compares
the assembly include with the source tile grids and needs only Python.

The timer compare vector is stored at `$4206-$4208`, which is inside the CG3
display RAM. The initial formation y-coordinate and its seven-pixel row spacing
leave that scanline clear. Each update masks interrupts while drawing and
reinstalls the vector after any video-RAM writes.

The direct-page game state occupies `$00E0-$00FF`. The alien live table and
renderer workspace occupy `$4C00-$4CB8`, immediately after the visible CG3
surface. This placement is required because the MC-10 CPU-resident direct-page
RAM does not provide portable storage at `$0100-$015A`; MAME leaves that range
unmapped while its configurable RAM device begins at `$4000`.

## MCX-128 staging and frame transfer

The documented MCX-128 map can provide a CPU-side shadow surface without
changing the VDG's visible RAM. With Page 1 selected to its base group, reserve
`$6000-$6BFF` for a complete 3 KiB CG3 frame. `$6000` is in the external RAM
window, while the visible CG3 surface remains the internal `$4000-$4BFF` RAM
seen by the MC6847. The P1 selector must remain unchanged while the copy runs.

This is not a hardware page flip. The MC6847 has no display-start register, and
the VDG does not scan the MCX expansion RAM. A complete frame would still have
to be copied from `$6000` to `$4000`.

The MC6847 datasheet defines the low FS interval as the period from the end of
active display to the trailing edge of vertical sync. The timing model used by
the project is 32 scanlines, or `32 * 228 / 3,579,545 = 2.036 ms`, equivalent
to about 1,824 MC6803 E-clock periods. That interval is safe for direct display
RAM access, but it is far too short for a 3,072-byte 6803 copy. It is also not
currently delivered as a CPU interrupt on the stock MC-10 wiring or by XRoar.

The practical options are:

1. Render a complete next frame in `$6000`, then copy only changed scanline
   spans or rectangular dirty regions to `$4000` over successive fields.
2. Keep the current direct renderer and update only the moving objects. This
   already avoids redrawing the persistent formation on every compare event.
3. If a physical FS-to-IRQ/NMI connection is later verified or added, use it as
   the start marker for small dirty-region copies. It will not make a complete
   CG3 frame copy atomic.

The current game uses the second option. Moving objects use committed
screen-state records, so an unchanged object produces no video writes. When an
object moves, its old sprite is erased and its new sprite is drawn; the player
is drawn after the lower-half projectile pass. The UFO is drawn after the
upper-half projectile pass. Each ship erases its exact old byte footprint.
The score and lives HUD is also redrawn only after its state changes.

A horizontal formation move is represented as five row regions. On each compare
event, one row is erased at the previous formation position and redrawn at the
new position. Every row is staged over blue using its live cells and copied
within the beam-safe window. During a march, laser collision uses the row's
visible position and animation frame. A full translation takes five fields,
so rows can briefly appear at different march positions.

## Game rules implemented

- Holding A or D moves the cannon one pixel per field, about 60 pixels per
  second at 59.923 Hz. Pressing the opposite key reverses direction on the
  next field, and releasing it resumes the direction of the key still held.
  Releasing both stops the cannon. If both are pressed on the same field
  from rest, the cannon stays still until one is released. Space fires one
  laser at a time, including while moving.
- The formation moves one pixel and flips its leg animation every
  `max(ALIEN_COUNT, 6)` fields. The interval starts at 55 fields (0.918 s),
  drops by one field per kill above six survivors, and bottoms out at six
  fields (0.100 s). A new march waits until the current row updates finish.
- On reaching a screen edge, the next march reverses and descends seven
  scanlines. The live outer columns determine the edges. The leftmost surviving
  alien reaches x=0 and the rightmost reaches x=120, covering through x=127.
  The logical column-zero origin can wrap below zero when left columns are empty.
- The laser tip checks the occupied sprite pixels of the aliens and UFO and
  the exact shield pixel in its lane. An alien hit decrements the live count
  and adds the appropriate row score.
- Alien shots spawn below a live invader. A shield hit leaves a persistent
  crater. An alien shot or overlapping descending invader costs one life.
  The ground line clips formation rendering. The descent after the formation
  reaches the cannon's level costs a life if the cannon is still alive.
- The UFO moves one pixel every four fields, about 15 pixels per second. Its
  120-pixel traverse takes 480 fields, or 8.01 seconds. A hit awards 50 points.

## Build and run

Build the game cassette with:

```text
bash scripts/build.sh build
```

Run it with the direct MCX-128 ROM path used by the XRoar test setup:

```powershell
$env:MC10_MCX_DIRECT_ROM = 'E:\projects\mc10-space-invaders\build\mcx128-stock-direct.rom'
.\space-invaders.ps1 run
```

The utility target remains available for environment validation:

```powershell
.\space-invaders.ps1 utility-run
```

The game does not currently use the MCX-128 banked RAM for rendering. The
expansion provides the emulator boot and cassette environment; the CG3 frame
buffer and game state remain in the MC-10 address space. `$6000-$6BFF` is
reserved as a future shadow-frame experiment, not an enabled runtime buffer.
