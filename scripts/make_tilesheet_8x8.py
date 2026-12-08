"""Generate the approved 8x8 CG3 tilesheet, mockup, and game sprite tables.

All character and projectile sprites fit inside 8x8 cells (no 12px wide sprites).
The destructible shield spans 16x7 pixels across two adjacent 8x8 tiles.
Every pixel uses the exact four-color MC-10 CG3 GYBR palette captured by the emulator.
"""

import argparse
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
OUTPUT_1X = ROOT / "tiled" / "space-invaders-tilesheet-8x8.png"
OUTPUT_4X = ROOT / "tiled" / "space-invaders-tilesheet-8x8-4x.png"
OUTPUT_MOCKUP = ROOT / "tiled" / "space-invaders-8x8-mockup-4x.png"
OUTPUT_ASSEMBLY = ROOT / "src" / "sprites-8x8.inc"

TILE = 8
COLS = 12
ROWS = 4
SCALE = 4

# MC-10 CG3 GYBR values as rendered by the project emulator.
PALETTE = {
    ".": (44, 37, 129),    # 2: blue (background)
    "G": (46, 188, 36),    # 0: green
    "Y": (255, 255, 151),  # 1: yellow
    "R": (131, 26, 55),    # 3: red
}
CG3 = {"G": 0, "Y": 1, ".": 2, "R": 3}


def make_blank():
    return ["........"] * TILE


def make_solid(ch):
    return [ch * TILE] * TILE


def make_digit(pattern_4x5, ch="Y"):
    rows = ["........"]
    for row in pattern_4x5:
        mapped = "".join(ch if c != "." else "." for c in row)
        rows.append(f"..{mapped}..")
    rows.extend(["........", "........"])
    return rows


TILES = {
    # Row 0: Enemies (8x5 active in 8x8), UFO (8x4), Player (8x5), Life (6x4), Explosions
    (0, 0): (
        "squid_a",
        [
            "........",
            "...YY...",
            "..RRRR..",
            ".RYRRYR.",
            "..R..R..",
            ".Y.YY.Y.",
            "........",
            "........",
        ],
    ),
    (1, 0): (
        "squid_b",
        [
            "........",
            "...YY...",
            "..RRRR..",
            ".RYRRYR.",
            ".R.RR.R.",
            "Y..YY..Y",
            "........",
            "........",
        ],
    ),
    (2, 0): (
        "crab_a",
        [
            "........",
            ".Y....Y.",
            "..GGGG..",
            ".GYGGYG.",
            "GGGGGGGG",
            "G.G..G.G",
            "........",
            "........",
        ],
    ),
    (3, 0): (
        "crab_b",
        [
            "........",
            "G.Y..Y.G",
            "G.GGGG.G",
            "GGYGGYGG",
            "..GGGG..",
            ".G....G.",
            "........",
            "........",
        ],
    ),
    (4, 0): (
        "octo_a",
        [
            "........",
            "..YYYY..",
            ".YYYYYY.",
            "YYRYYRYY",
            ".YYRRYY.",
            ".Y.YY.Y.",
            "........",
            "........",
        ],
    ),
    (5, 0): (
        "octo_b",
        [
            "........",
            "..YYYY..",
            ".YYYYYY.",
            "YYRYYRYY",
            ".Y.RR.Y.",
            "Y.Y..Y.Y",
            "........",
            "........",
        ],
    ),
    (6, 0): (
        "ufo_a",
        [
            "........",
            "........",
            "..RYYR..",
            ".RRRRRR.",
            "YGRYYRGY",
            "..RRRR..",
            "........",
            "........",
        ],
    ),
    (7, 0): (
        "ufo_b",
        [
            "........",
            "........",
            "..RYYR..",
            ".RRRRRR.",
            "YRGYYGRY",
            "..RYYR..",
            "........",
            "........",
        ],
    ),
    (8, 0): (
        "player",
        [
            "........",
            "........",
            "...YY...",
            "...GG...",
            ".GGYYGG.",
            "GGGGGGGG",
            "GG.RR.GG",
            "........",
        ],
    ),
    (9, 0): (
        "life",
        [
            "........",
            "........",
            "...YY...",
            "..GGGG..",
            ".GGGGGG.",
            ".G.RR.G.",
            "........",
            "........",
        ],
    ),
    (10, 0): (
        "alien_boom",
        [
            "........",
            ".Y....Y.",
            "..R..R..",
            "Y..YY..Y",
            "..R..R..",
            ".Y....Y.",
            "........",
            "........",
        ],
    ),
    (11, 0): (
        "player_boom_a",
        [
            "........",
            "..Y..R..",
            ".R.YY.Y.",
            "Y.YRRY..",
            "..RRRR.Y",
            ".YR.RY..",
            "Y..Y..R.",
            "........",
        ],
    ),
    # Row 1: Explosions, projectiles, and the two halves of the shield
    (0, 1): (
        "player_boom_b",
        [
            "........",
            "Y...Y...",
            "..R...Y.",
            ".Y.R.R..",
            "..Y.Y.R.",
            "R..R...Y",
            ".Y..R.Y.",
            "........",
        ],
    ),
    (1, 1): (
        "player_bullet",
        [
            "........",
            "...Y....",
            "...Y....",
            "...Y....",
            "...G....",
            "...G....",
            "........",
            "........",
        ],
    ),
    (2, 1): (
        "alien_shot_a",
        [
            "........",
            "...Y....",
            "....R...",
            "...Y....",
            "....R...",
            "...Y....",
            "........",
            "........",
        ],
    ),
    (3, 1): (
        "alien_shot_b",
        [
            "........",
            "....Y...",
            "...R....",
            "....Y...",
            "...R....",
            "....Y...",
            "........",
            "........",
        ],
    ),
    (4, 1): (
        "alien_plunger_a",
        [
            "........",
            "...Y....",
            "..RYR...",
            "...Y....",
            "...R....",
            "...Y....",
            "........",
            "........",
        ],
    ),
    (5, 1): (
        "alien_plunger_b",
        [
            "........",
            "...Y....",
            "...R....",
            "..RYR...",
            "...Y....",
            "...R....",
            "........",
            "........",
        ],
    ),
    (6, 1): (
        "shield_left",
        [
            "........",
            "..YYYYYY",
            ".YGGGGGG",
            "YGGGGGGG",
            "GGGGGGGG",
            "GGGGGG..",
            "GGGGG...",
            "GGGGG...",
        ],
    ),
    (7, 1): (
        "shield_right",
        [
            "........",
            "YYYYYY..",
            "GGGGGGY.",
            "GGGGGGGY",
            "GGGGGGGG",
            "..GGGGGG",
            "...GGGGG",
            "...GGGGG",
        ],
    ),
    # Row 2: Digits 0-9 (4x5 centered in 8x8), multiplier, ground line
    (0, 2): ("digit_0", make_digit(["XXXX", "X..X", "X..X", "X..X", "XXXX"])),
    (1, 2): ("digit_1", make_digit(["..X.", ".XX.", "..X.", "..X.", ".XXX"])),
    (2, 2): ("digit_2", make_digit(["XXXX", "...X", "XXXX", "X...", "XXXX"])),
    (3, 2): ("digit_3", make_digit(["XXXX", "...X", ".XXX", "...X", "XXXX"])),
    (4, 2): ("digit_4", make_digit(["X..X", "X..X", "XXXX", "...X", "...X"])),
    (5, 2): ("digit_5", make_digit(["XXXX", "X...", "XXXX", "...X", "XXXX"])),
    (6, 2): ("digit_6", make_digit(["XXXX", "X...", "XXXX", "X..X", "XXXX"])),
    (7, 2): ("digit_7", make_digit(["XXXX", "...X", "..X.", ".X..", ".X.."])),
    (8, 2): ("digit_8", make_digit(["XXXX", "X..X", "XXXX", "X..X", "XXXX"])),
    (9, 2): ("digit_9", make_digit(["XXXX", "X..X", "XXXX", "...X", "XXXX"])),
    (10, 2): ("mul_x", make_digit(["....", "X..X", ".XX.", "X..X", "...."], ch="G")),
    (11, 2): (
        "ground_line",
        [
            "........",
            "........",
            "........",
            "........",
            "........",
            "........",
            "........",
            "GGGGGGGG",
        ],
    ),
    # Row 3: Palette swatches (blue, green, yellow, red)
    (0, 3): ("swatch_blue", make_solid(".")),
    (1, 3): ("swatch_green", make_solid("G")),
    (2, 3): ("swatch_yellow", make_solid("Y")),
    (3, 3): ("swatch_red", make_solid("R")),
}


def validate_tiles():
    for (col, row), (name, grid) in TILES.items():
        assert len(grid) == TILE, f"{name} has {len(grid)} rows"
        for idx, line in enumerate(grid):
            assert len(line) == TILE, f"{name} row {idx} has width {len(line)}"
            for ch in line:
                assert ch in PALETTE, f"{name} invalid color {ch!r}"


def blit_tile(image, grid, dst_x, dst_y, transparent_bg=False):
    px = image.load()
    for y, row in enumerate(grid):
        for x, ch in enumerate(row):
            if transparent_bg and ch == ".":
                continue
            tx = dst_x + x
            ty = dst_y + y
            if 0 <= tx < image.width and 0 <= ty < image.height:
                px[tx, ty] = PALETTE[ch]


def tile_by_name(name):
    for _, (tile_name, grid) in TILES.items():
        if tile_name == name:
            return grid
    raise KeyError(name)


def build_tilesheet():
    from PIL import Image

    sheet = Image.new("RGB", (COLS * TILE, ROWS * TILE), PALETTE["."])
    for (col, row), (_, grid) in TILES.items():
        blit_tile(sheet, grid, col * TILE, row * TILE)
    return sheet


def build_playfield_mockup():
    """Render a 128x96 MC-10 CG3 gameplay scene using the new 8x8 tiles."""
    from PIL import Image

    screen = Image.new("RGB", (128, 96), PALETTE["."])

    # Bonus UFO near top
    blit_tile(screen, tile_by_name("ufo_a")[2:6], 104, 0, transparent_bg=True)

    # Opening formation origin and pitch match the game.
    row_sprites = ["squid_a", "crab_a", "crab_a", "octo_a", "octo_a"]
    for row_idx, sprite_name in enumerate(row_sprites):
        grid = tile_by_name(sprite_name)[1:6]
        y = 4 + row_idx * 7
        for col_idx in range(11):
            blit_tile(screen, grid, 8 + col_idx * 10, y, transparent_bg=True)

    # Projectiles in flight
    blit_tile(screen, tile_by_name("player_bullet")[1:6], 60, 52, transparent_bg=True)
    blit_tile(screen, tile_by_name("alien_shot_a")[1:6], 30, 48, transparent_bg=True)

    # Four 16x7 shields (two 8x8 tiles each).
    shield_l = tile_by_name("shield_left")[1:]
    shield_r = tile_by_name("shield_right")[1:]
    for sx in (8, 40, 72, 104):
        blit_tile(screen, shield_l, sx, 70, transparent_bg=True)
        blit_tile(screen, shield_r, sx + 8, 70, transparent_bg=True)

    blit_tile(screen, tile_by_name("player")[2:7], 60, 82, transparent_bg=True)

    ground = tile_by_name("ground_line")[-1:]
    for gx in range(0, 128, 8):
        blit_tile(screen, ground, gx, 88, transparent_bg=True)

    # HUD: four score digits at lower left and three life icons at lower right.
    for idx, d in enumerate(("digit_0", "digit_1", "digit_4", "digit_0")):
        grid = [row[2:6] for row in tile_by_name(d)[1:6]]
        blit_tile(screen, grid, 4 + idx * 8, 90, transparent_bg=True)
    for idx in range(3):
        blit_tile(screen, tile_by_name("life")[2:6], 96 + idx * 12, 92, transparent_bg=True)

    return screen


def cg3_byte(pixels):
    return sum(CG3[pixel] << (6 - 2 * index) for index, pixel in enumerate(pixels))


def cg3_row(pixels):
    assert len(pixels) % 4 == 0
    return [cg3_byte(pixels[x:x + 4]) for x in range(0, len(pixels), 4)]


def assembly_tables():
    lines = ["; Generated by scripts/make_tilesheet_8x8.py."]

    def emit(label, rows):
        lines.append(f"{label} = *")
        lines.extend("        DB      " + ",".join(f"${byte:02X}" for byte in row) for row in rows)

    def shifted_rows(art, phase):
        return [cg3_row("." * phase + row + "." * ((-phase) % 4)) for row in art]

    def projectile_rows(art):
        for pixels in art:
            keep = sum(3 << (6 - 2 * x) for x, pixel in enumerate(pixels) if pixel == ".")
            yield keep, cg3_byte(pixels) & ~keep

    def hit_rows(art):
        return [(sum(0x80 >> x for x, pixel in enumerate(row) if pixel != "."),) for row in art]

    for group, name in (("top", "squid"), ("mid", "crab"), ("bottom", "octo")):
        for frame, suffix in enumerate(("a", "b")):
            art = tile_by_name(f"{name}_{suffix}")[1:6]
            for phase in range(4):
                rows = shifted_rows(art, phase)
                if phase:
                    # The staged row merges the first byte using XOR against blue.
                    for row in rows:
                        row[0] ^= 0xAA
                emit(f"alien_{group}_{frame}_p{phase}", rows)
            emit(f"alien_{group}_{frame}_hit", hit_rows(art))

    shield = zip(tile_by_name("shield_left")[1:], tile_by_name("shield_right")[1:])
    emit("shield_sprite", [cg3_row(left + right) for left, right in shield])
    player = tile_by_name("player")[2:7]
    bullet = tile_by_name("player_bullet")[1:6]
    for phase in range(4):
        emit(f"player_p{phase}", shifted_rows(player, phase))
        emit(f"player_bullet_p{phase}", projectile_rows(
            ["." * phase + row[3] + "." * (3 - phase) for row in bullet]
        ))
    for frame, suffix in enumerate(("a", "b")):
        art = tile_by_name(f"ufo_{suffix}")[2:6]
        for phase in range(4):
            emit(f"bonus_{frame}_p{phase}", shifted_rows(art, phase))
        emit(f"bonus_{frame}_hit", hit_rows(art))
    emit("life_sprite", [cg3_row(row) for row in tile_by_name("life")[2:6]])
    emit("empty_life_sprite", [cg3_row("........") for _ in range(4)])
    for name in ("alien_shot_a", "alien_shot_b"):
        art = tile_by_name(name)[1:6]
        assert all(row[:2] + row[6:] == "...." for row in art)
        emit(f"{name}_sprite", projectile_rows([row[2:6] for row in art]))
    for digit in range(10):
        name = f"digit_{digit}"
        emit(name, [cg3_row(row[2:6]) for row in tile_by_name(name)[1:6]])
    emit("ground_line_byte", [cg3_row(tile_by_name("ground_line")[-1][:4])])
    return "\n".join(lines) + "\n"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="verify the assembly tables without Pillow")
    args = parser.parse_args()
    validate_tiles()
    assembly = assembly_tables()
    if args.check:
        if OUTPUT_ASSEMBLY.read_text(encoding="ascii") != assembly:
            parser.exit(1, "CG3 sprite tables are out of date. Run scripts/make_tilesheet_8x8.py.\n")
        print("CG3 sprite tables match the approved tile grids")
        return

    from PIL import Image

    OUTPUT_ASSEMBLY.write_bytes(assembly.encode("ascii"))
    OUTPUT_1X.parent.mkdir(parents=True, exist_ok=True)

    sheet = build_tilesheet()
    sheet.save(OUTPUT_1X, format="PNG", optimize=False)

    nearest = getattr(Image, "Resampling", Image).NEAREST
    sheet_4x = sheet.resize((sheet.width * SCALE, sheet.height * SCALE), nearest)
    sheet_4x.save(OUTPUT_4X, format="PNG", optimize=False)

    mockup = build_playfield_mockup()
    mockup_4x = mockup.resize((mockup.width * SCALE, mockup.height * SCALE), nearest)
    mockup_4x.save(OUTPUT_MOCKUP, format="PNG", optimize=False)

    print(f"wrote {OUTPUT_1X} ({sheet.width}x{sheet.height})")
    print(f"wrote {OUTPUT_4X} ({sheet_4x.width}x{sheet_4x.height})")
    print(f"wrote {OUTPUT_MOCKUP} ({mockup_4x.width}x{mockup_4x.height})")


if __name__ == "__main__":
    main()
