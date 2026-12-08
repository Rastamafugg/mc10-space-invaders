"""Create the legacy 16x16 CG3 reference tilesheet.

For the current game art and assembly tables, use make_tilesheet_8x8.py.
Each legacy mask byte
contains four pixels, with bit 3 as the leftmost pixel. The output is a
nearest-neighbour 4x presentation of 16x16 tiles, using the MC-10 palette
captured by the project emulator.
"""

from pathlib import Path

from PIL import Image, ImageDraw


ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "tiled" / "space-invaders-tilesheet.png"

SCALE = 4
TILE = 16
COLS = 12
ROWS = 3

# MC-10 GYBR values as rendered by the project emulator.
COLORS = {
    0: (46, 188, 36),    # green
    1: (255, 255, 151),  # yellow
    2: (44, 37, 129),    # blue/background
    3: (131, 26, 55),    # red
}


def decode(mask, width_bytes, height, color):
    """Convert packed CG3 mask bytes into a color-indexed pixel matrix."""
    rows = []
    index = 0
    for _ in range(height):
        row = []
        for _ in range(width_bytes):
            value = mask[index] & 0x0F
            index += 1
            row.extend(1 if value & (1 << bit) else 0 for bit in (3, 2, 1, 0))
        rows.append([color if pixel else 2 for pixel in row])
    return rows


SPRITES = [
    ("top_a", 2, 4, [0x00, 0x06, 0x03, 0x0C, 0x07, 0x0E, 0x0F, 0x0F], 3),
    ("top_b", 2, 4, [0x00, 0x04, 0x03, 0x0C, 0x07, 0x0E, 0x0F, 0x0F], 3),
    ("mid_a", 2, 5, [0x0C, 0x03, 0x07, 0x0E, 0x0F, 0x0F, 0x0A, 0x05, 0x06, 0x06], 0),
    ("mid_b", 2, 5, [0x0C, 0x03, 0x0F, 0x0F, 0x0B, 0x0D, 0x0F, 0x0F, 0x06, 0x06], 0),
    ("bottom_a", 2, 5, [0x03, 0x03, 0x0F, 0x0F, 0x0A, 0x05, 0x07, 0x0E, 0x04, 0x02], 1),
    ("bottom_b", 2, 5, [0x06, 0x06, 0x0F, 0x0F, 0x0B, 0x0D, 0x0F, 0x0F, 0x04, 0x02], 1),
    ("player", 3, 5, [0x04, 0x0F, 0x04, 0x00, 0x0F, 0x00, 0x04, 0x0F, 0x04, 0x0F, 0x0F, 0x0F, 0x0F, 0x0F, 0x0F], 3),
    ("bonus", 2, 3, [0x0F, 0x0F, 0x0A, 0x0A, 0x05, 0x05], 1),
    ("player_bullet", 1, 3, [0x0F, 0x0F, 0x0F], 1),
    ("alien_shot", 1, 3, [0x0F, 0x0A, 0x0F], 3),
    ("life", 3, 3, [0x04, 0x0F, 0x04, 0x0F, 0x0F, 0x0F, 0x0F, 0x0F, 0x0F], 1),
    ("shield", 3, 7, [0x0F, 0x0F, 0x0F, 0x0F, 0x0F, 0x0F, 0x0F, 0x0F, 0x0F,
                       0x0F, 0x0F, 0x0F, 0x0F, 0x00, 0x0F, 0x0F, 0x00, 0x0F,
                       0x0F, 0x00, 0x0F], 1),
]

DIGITS = [
    [0x0F, 0x09, 0x09, 0x09, 0x0F],
    [0x04, 0x0C, 0x04, 0x04, 0x0E],
    [0x0F, 0x01, 0x0F, 0x08, 0x0F],
    [0x0F, 0x01, 0x07, 0x01, 0x0F],
    [0x09, 0x09, 0x0F, 0x01, 0x01],
    [0x0F, 0x08, 0x0F, 0x01, 0x0F],
    [0x0F, 0x08, 0x0F, 0x09, 0x0F],
    [0x0F, 0x01, 0x02, 0x04, 0x04],
    [0x0F, 0x09, 0x0F, 0x09, 0x0F],
    [0x0F, 0x09, 0x0F, 0x01, 0x0F],
]


def paint_tile(image, column, row, pixels):
    """Paint a native-resolution sprite centered in one 16x16 cell."""
    tile_x = column * TILE
    tile_y = row * TILE
    height = len(pixels)
    width = len(pixels[0])
    offset_x = (TILE - width) // 2
    offset_y = (TILE - height) // 2

    draw = ImageDraw.Draw(image)
    for y, pixel_row in enumerate(pixels):
        for x, color_index in enumerate(pixel_row):
            draw.point((tile_x + offset_x + x, tile_y + offset_y + y), fill=COLORS[color_index])


def main():
    # Blue fills every tile so the sheet matches the game's native playfield.
    image = Image.new("RGB", (COLS * TILE, ROWS * TILE), COLORS[2])

    for column, (_, width_bytes, height, mask, color) in enumerate(SPRITES):
        paint_tile(image, column, 0, decode(mask, width_bytes, height, color))

    for column, mask in enumerate(DIGITS):
        paint_tile(image, column, 1, decode(mask, 1, 5, 1))

    # Palette/reference row: background, green, yellow, red, then four empty
    # blue tiles. This keeps the four native GYBR colors available in the sheet.
    for column, color_index in enumerate((2, 0, 1, 3)):
        tile_x = column * TILE
        tile_y = 2 * TILE
        ImageDraw.Draw(image).rectangle(
            (tile_x, tile_y, tile_x + TILE - 1, tile_y + TILE - 1),
            fill=COLORS[color_index],
        )

    scaled = image.resize((image.width * SCALE, image.height * SCALE), Image.Resampling.NEAREST)
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    scaled.save(OUTPUT, format="PNG", optimize=False)
    print(f"wrote {OUTPUT} ({scaled.width}x{scaled.height})")


if __name__ == "__main__":
    main()
