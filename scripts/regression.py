#!/usr/bin/env python3
"""Run deterministic build checks and an optional WSLg XRoar smoke test."""

from __future__ import annotations

import argparse
import os
import re
import shutil
import subprocess
import sys
import time
from dataclasses import dataclass
from pathlib import Path


WINDOW_RE = re.compile(
    r'^\s*(0x[0-9a-f]+) "XRoar":.*?(\d+)x(\d+)\+[-\d]+\+[-\d]+',
    re.MULTILINE,
)

# The default XRoar MC-10 client window is 640x505. The display starts at
# (62,34); the first glyph starts at (68,70), and cells are 16x29 pixels.
# Resize captures to that reference geometry before checking the alpha screen.
SCREEN_SIZE = (640, 505)
CHAR_X = 68
CHAR_Y = 70
CHAR_WIDTH = 16
CHAR_HEIGHT = 29
GLYPH_WIDTH = 12
GLYPH_HEIGHT = 20

# True means that the corresponding cell must contain a glyph. This checks
# the distinguishing layout of the success strings without relying on OCR.
MCX_OK_PATTERN = (
    True,
    True,
    True,
    True,
    True,
    True,
    False,
    True,
    True,
    True,
    True,
    False,
    True,
    True,
)
TIMER_OK_PATTERN = (
    True,
    True,
    True,
    True,
    True,
    True,
    False,
    True,
    True,
    False,
    False,
    False,
)


class RegressionError(RuntimeError):
    """A check failed with a user-actionable diagnostic."""


@dataclass(frozen=True)
class XWindow:
    window_id: str
    width: int
    height: int


def fail(message: str) -> None:
    raise RegressionError(message)


def parse_map(path: Path) -> dict[str, int]:
    values: dict[str, int] = {}
    numeric_fields = {"start", "end", "size", "exec"}
    for line in path.read_text(encoding="ascii").splitlines():
        key, separator, raw_value = line.partition("=")
        key = key.strip()
        if not separator or key not in numeric_fields:
            continue
        raw_value = raw_value.strip()
        try:
            if raw_value.startswith("$"):
                raw_value = raw_value[1:]
            values[key] = int(raw_value, 10 if key == "size" else 16)
        except ValueError:
            fail(f"invalid map value in {path}: {line}")
    return values


def check_program_artifacts(
    root: Path, build_dir: Path, prefix: str, source_name: str
) -> dict[str, int]:
    binary = build_dir / f"{prefix}.bin"
    cassette = build_dir / f"{prefix}.c10"
    map_file = build_dir / f"{prefix}.map"
    source = root / "src" / source_name
    for path in (binary, cassette, map_file, source):
        if not path.is_file():
            fail(f"missing build artifact or source file: {path}")

    values = parse_map(map_file)
    required_map_values = ("start", "end", "size", "exec")
    missing = [key for key in required_map_values if key not in values]
    if missing:
        fail(f"map is missing fields: {', '.join(missing)}")
    if values["start"] != 0x5000 or values["exec"] != 0x5000:
        fail(
            "program must load and execute at $5000 "
            f"(map has start=${values['start']:04X}, exec=${values['exec']:04X})"
        )
    if values["end"] - values["start"] != values["size"]:
        fail("map end/start/size fields are inconsistent")
    if len(binary.read_bytes()) != values["size"]:
        fail("raw binary length does not match the assembler map")

    subprocess.run(
        [sys.executable, str(root / "scripts" / "verify_c10.py"), str(cassette)],
        cwd=root,
        check=True,
    )
    return values


def check_artifacts(root: Path, build_dir: Path) -> None:
    utility_values = check_program_artifacts(
        root, build_dir, "environment-test", "environment-test.s"
    )
    calibrator_values = check_program_artifacts(
        root, build_dir, "timing-calibrator", "timing-calibrator.s"
    )
    irq1_values = check_program_artifacts(
        root, build_dir, "irq1-sanity", "irq1-sanity-test.s"
    )
    game_values = check_program_artifacts(root, build_dir, "space-invaders", "main.s")
    subprocess.run(
        [sys.executable, str(root / "scripts" / "make_tilesheet_8x8.py"), "--check"],
        cwd=root,
        check=True,
    )

    source = root / "src" / "environment-test.s"
    source_text = source.read_text(encoding="ascii")
    required_source_tokens = (
        "MCX_MAP_ALL_RAM",
        "MCX_MAP_STOCK",
        "MCX_BANK_P0",
        "MCX_BANK_P1",
        "p1_test_start",
        "all_banks_ok",
        "TIMER_PERIOD",
        "TIMER_SAMPLES",
        "timer_compare_test",
        "game_loop_start",
    )
    missing_tokens = [token for token in required_source_tokens if token not in source_text]
    if missing_tokens:
        fail(f"source is missing regression markers: {', '.join(missing_tokens)}")

    # These eight signatures are the runtime proof points for the eight
    # physical 16 KiB RAM pages: four selected by P0 and four by P1.
    signatures = ("#$A0", "#$A3", "#$A4", "#$A7", "#$B1", "#$B2", "#$B5", "#$B6")
    missing_signatures = [signature for signature in signatures if signature not in source_text]
    if missing_signatures:
        fail(f"source is missing MCX bank signatures: {', '.join(missing_signatures)}")

    irq1_source = root / "src" / "irq1-sanity-test.s"
    irq1_text = irq1_source.read_text(encoding="ascii")
    irq1_source_tokens = (
        "IRQ1_VECTOR",
        "IRQ1_COUNT",
        "IRQ1_DONE",
        "IRQ1_STATUS",
        "TIMER_CSR",
        "irq1_handler",
        "CLI",
        "RTI",
        "irq_window_inactive",
        "irq_inactive_text",
        "irq_write_count",
    )
    missing_irq1_source_tokens = [
        token for token in irq1_source_tokens if token not in irq1_text
    ]
    if missing_irq1_source_tokens:
        fail(
            "IRQ1 sanity source is missing regression markers: "
            + ", ".join(missing_irq1_source_tokens)
        )

    calibrator_source = root / "src" / "timing-calibrator.s"
    calibrator_text = calibrator_source.read_text(encoding="ascii")
    calibrator_tokens = (
        "CAL_PERIOD_H",
        "CAL_PHASE_H",
        "CAL_EVENTS_H",
        "CAL_MODE",
        "CAL_SWEEP_ACTIVE",
        "CAL_SWEEP_OFFSET",
        "CAL_SWEEP_OFFSET_MIN",
        "CAL_SWEEP_OFFSET_MAX",
        "CAL_SWEEP_HEIGHT_STATE",
        "CAL_BAND_HEIGHT",
        "CAL_MIXED_PHASE_STEP",
        "CAL_TEST_GEOMETRY",
        "CAL_TEST_BYTES",
        "CAL_TEST_ROWS",
        "CAL_RESULT",
        "CAL_SWEEP_START",
        "CAL_SWEEP_END",
        "CAL_SWEEP_HOLD_FRAMES",
        "CG3_GYBR",
        "BACKGROUND_BYTE",
        "cal_timer_isr",
        "cal_keyboard",
        "cal_draw_rect",
        "cal_draw_rect_negative",
        "cal_draw_mixed_band",
        "cal_mixed_select_geometry",
        "cal_mixed_draw",
        "cal_mixed_tick",
        "cal_mixed_redraw",
        "cal_drift_tick",
        "cal_sweep_tick",
        "cal_sweep_actual_y",
        "cal_sweep_redraw",
        "cal_rearm_locked",
        "cal_key_a_sweep",
        "cal_key_d_sweep",
        "cal_key_w_sweep",
        "cal_key_s_sweep",
        "cal_mixed_help",
        "cal_key_m",
        "cal_key_p",
        "TIMER_OCF_VECTOR",
        "TIMER_PORT2",
        "cal_key_space",
    )
    missing_calibrator_tokens = [
        token for token in calibrator_tokens if token not in calibrator_text
    ]
    if missing_calibrator_tokens:
        fail(
            "timing calibrator source is missing regression markers: "
            + ", ".join(missing_calibrator_tokens)
        )

    mame_harness = root / "scripts" / "mame-calibrator-regression.lua"
    if not mame_harness.is_file():
        fail(f"missing MAME Lua calibrator harness: {mame_harness}")
    mame_harness_text = mame_harness.read_text(encoding="ascii")
    mame_harness_tokens = (
        'keyboard:post_coded("CLOADM{ENTER}")',
        'keyboard:post_coded("EXEC{ENTER}")',
        "cassette:play()",
        "screen:pixels()",
        "screen:pixel(",
        "screen:snapshot(",
        "changed_pixels",
        "PHASE_WAIT_ALPHA",
        "PHASE_WAIT_DRIFT",
        "PHASE_WAIT_SWEEP",
        "PHASE_WAIT_PAUSE",
        "PHASE_WAIT_RESIZE_DOWN",
        "PHASE_WAIT_RESIZE_UP",
        "PHASE_WAIT_MOVE_UP",
        "PHASE_WAIT_MOVE_DOWN",
        "PHASE_WAIT_OFFSCREEN_BOTTOM",
        "PHASE_WAIT_OFFSCREEN_BOTTOM_START",
        "PHASE_WAIT_OFFSCREEN_TOP",
        "PHASE_WAIT_OFFSCREEN_TOP_START",
        "CAL_SWEEP_HEIGHT_STATE",
        "CAL_SWEEP_OFFSET",
        "sweep-height-small",
        "sweep-move-up",
        "sample_cg3_background",
        "machine:exit()",
        "MC-10 calibrator regression: PASS",
    )
    missing_mame_harness_tokens = [
        token for token in mame_harness_tokens if token not in mame_harness_text
    ]
    if missing_mame_harness_tokens:
        fail(
            "MAME Lua calibrator harness is missing regression markers: "
            + ", ".join(missing_mame_harness_tokens)
        )

    mame_game_harness = root / "scripts" / "mame-game-regression.lua"
    if not mame_game_harness.is_file():
        fail(f"missing MAME Lua game harness: {mame_game_harness}")
    mame_game_harness_text = mame_game_harness.read_text(encoding="ascii")
    mame_game_harness_tokens = (
        'keyboard:post_coded("CLOADM{ENTER}")',
        'keyboard:post_coded("EXEC{ENTER}")',
        "cassette:play()",
        "screen:pixels()",
        "screen:pixel(",
        'screen:snapshot("mame-game-initial.png")',
        'screen:snapshot("mame-game-fired.png")',
        'screen:snapshot("mame-game-collision.png")',
        'screen:snapshot("mame-game-alien-shot.png")',
        'screen:snapshot("mame-game-shield-damage.png")',
        'screen:snapshot("mame-game-player-hit.png")',
        'screen:snapshot("mame-game-descent-shield-clear.png")',
        'screen:snapshot("mame-game-formation-player-collision.png")',
        'screen:snapshot("mame-game-over.png")',
        'screen:snapshot("mame-game-restart.png")',
        'screen:snapshot("mame-game-ufo.png")',
        'screen:snapshot("mame-game-live-left.png")',
        'screen:snapshot("mame-game-live-right.png")',
        "left_key:set_value(",
        "right_key:set_value(",
        "space_key:set_value(",
        "GAME_FRAME",
        "GAME_LIVES",
        "GAME_BULLET_ACTIVE",
        "GAME_BULLET_X",
        "GAME_BULLET_Y",
        "GAME_ALIEN_SHOT_X",
        "GAME_ALIEN_SHOT_Y",
        "GAME_ALIEN_SHOT_TICK",
        "GAME_SHIELDS_ACTIVE",
        "GAME_OVER",
        "GAME_INVADER_DIR",
        "GAME_INVADER_TICK",
        "ALIEN_LIVE",
        "FORMATION_BUSY",
        "game_main_loop_active",
        "program_space:write_u8",
        "game matrix input: PASS",
        "game player pixel cadence: PASS",
        "game swarm cadence: PASS",
        "game fast swarm: PASS",
        "game swarm edges: PASS",
        "game UFO cadence: PASS",
        "FIRE PASS",
        "game collision: PASS",
        "ALIEN SHOT PASS",
        "game shield damage: PASS",
        "game player damage: PASS",
        "game formation descent: PASS",
        "game shield clear: PASS",
        "game formation/player collision: PASS",
        "game final-life: PASS",
        "game over screen: PASS",
        "game restart: PASS",
        "MC-10 game regression: PASS",
    )
    missing_mame_game_harness_tokens = [
        token for token in mame_game_harness_tokens if token not in mame_game_harness_text
    ]
    if missing_mame_game_harness_tokens:
        fail(
            "MAME Lua game harness is missing regression markers: "
            + ", ".join(missing_mame_game_harness_tokens)
        )

    mame_auto_harness = root / "scripts" / "mame-auto-calibrate.lua"
    if not mame_auto_harness.is_file():
        fail(f"missing MAME automatic calibration harness: {mame_auto_harness}")
    mame_auto_harness_text = mame_auto_harness.read_text(encoding="ascii")
    mame_auto_harness_tokens = (
        'keyboard:post_coded("CLOADM{ENTER}")',
        'keyboard:post_coded("EXEC{ENTER}")',
        "cassette:play()",
        "program_space:write_u8",
        "GAME_CAL_MODE",
        "GAME_CAL_COMMAND",
        "GAME_TIMER_PERIOD_H",
        "GAME_TIMER_PHASE_H",
        "PROBE_BASE",
        "SAFE_FS_LEVEL",
        "writes_high",
        "writes_low",
        "candidate_better",
        "mame-auto-calibration.json",
        'screen:snapshot("mame-auto-calibration.png")',
        "MC-10 auto calibration: PASS",
        "machine:exit()",
    )
    missing_mame_auto_harness_tokens = [
        token for token in mame_auto_harness_tokens if token not in mame_auto_harness_text
    ]
    if missing_mame_auto_harness_tokens:
        fail(
            "MAME automatic calibration harness is missing markers: "
            + ", ".join(missing_mame_auto_harness_tokens)
        )

    mame_probe_patch = root / "patches" / "mame0289-mc10-fs-write-probe.patch"
    if not mame_probe_patch.is_file():
        fail(f"missing MAME FS/write probe patch: {mame_probe_patch}")
    mame_probe_patch_text = mame_probe_patch.read_text(encoding="ascii")
    mame_probe_tokens = (
        "mc10_fsync_w",
        "mc10_vram_write_tap",
        "install_write_tap",
        "fsync_wr_callback",
        "mc10_timing_probe_r",
        "0xbfe0",
        "0xbfef",
        "m_vram_writes_fsync_high",
        "m_vram_writes_fsync_low",
    )
    missing_mame_probe_tokens = [
        token for token in mame_probe_tokens if token not in mame_probe_patch_text
    ]
    if missing_mame_probe_tokens:
        fail(
            "MAME FS/write probe patch is missing markers: "
            + ", ".join(missing_mame_probe_tokens)
        )

    mame_auto_launcher = root / "scripts" / "mame-auto-calibrate.sh"
    if not mame_auto_launcher.is_file():
        fail(f"missing WSL MAME automatic-calibration launcher: {mame_auto_launcher}")
    mame_auto_launcher_text = mame_auto_launcher.read_text(encoding="ascii")
    mame_auto_launcher_tokens = (
        "MC10_MAME_TIMING",
        "mame0289-mc10-fs-instrumented",
        "wslpath",
        "scripts/build.sh",
        "mame-auto-calibrate.lua",
        "-autoboot_script",
        "-seconds_to_run",
        "mame-auto-calibration.json",
        "json.loads",
    )
    missing_mame_auto_launcher_tokens = [
        token for token in mame_auto_launcher_tokens if token not in mame_auto_launcher_text
    ]
    if missing_mame_auto_launcher_tokens:
        fail(
            "WSL MAME automatic-calibration launcher is missing markers: "
            + ", ".join(missing_mame_auto_launcher_tokens)
        )

    mame_irq1_harness = root / "scripts" / "mame-irq1-regression.lua"
    if not mame_irq1_harness.is_file():
        fail(f"missing MAME Lua IRQ1 harness: {mame_irq1_harness}")
    mame_irq1_harness_text = mame_irq1_harness.read_text(encoding="ascii")
    mame_irq1_harness_tokens = (
        'keyboard:post_coded("CLOADM{ENTER}")',
        'keyboard:post_coded("EXEC{ENTER}")',
        "cassette:play()",
        "cassette:stop()",
        "program_space:read_u8",
        "IRQ1_COUNT",
        "IRQ1_DONE",
        "IRQ1_STATUS",
        '"mame-irq1-sanity.png"',
        "MC-10 IRQ1 sanity: PASS",
        "machine:exit()",
    )
    missing_mame_irq1_harness_tokens = [
        token for token in mame_irq1_harness_tokens if token not in mame_irq1_harness_text
    ]
    if missing_mame_irq1_harness_tokens:
        fail(
            "MAME Lua IRQ1 harness is missing regression markers: "
            + ", ".join(missing_mame_irq1_harness_tokens)
        )

    xroar_irq1_runner = root / "scripts" / "xroar-irq1-regression.py"
    if not xroar_irq1_runner.is_file():
        fail(f"missing XRoar IRQ1 runner: {xroar_irq1_runner}")
    xroar_irq1_text = xroar_irq1_runner.read_text(encoding="ascii")
    xroar_irq1_tokens = (
        '"-machine",\n        "mc10"',
        '"-run",',
        '"irq1-sanity.c10"',
        "xwininfo",
        "x11_xroar.py",
        "IRQ1: INACTIVE",
        "count_zero_pair",
        "XRoar IRQ1 sanity: PASS",
    )
    missing_xroar_irq1_tokens = [
        token for token in xroar_irq1_tokens if token not in xroar_irq1_text
    ]
    if missing_xroar_irq1_tokens:
        fail(
            "XRoar IRQ1 runner is missing regression markers: "
            + ", ".join(missing_xroar_irq1_tokens)
        )

    manual_lua = root / "scripts" / "mame-manual-play.lua"
    if not manual_lua.is_file():
        fail(f"missing MAME manual-play Lua script: {manual_lua}")
    manual_lua_text = manual_lua.read_text(encoding="ascii")
    manual_lua_tokens = (
        'keyboard:post_coded("CLOADM{ENTER}")',
        'keyboard:post_coded("EXEC{ENTER}")',
        "cassette:play()",
        "cassette:stop()",
        "TAPE_SETTLE_FRAMES",
        "LOAD_TIMEOUT_FRAME",
        "video.throttle_rate",
        "video.throttled",
        "game_main_loop_active",
        "normal speed restored",
    )
    missing_manual_lua_tokens = [
        token for token in manual_lua_tokens if token not in manual_lua_text
    ]
    if missing_manual_lua_tokens:
        fail(
            "MAME manual-play Lua script is missing markers: "
            + ", ".join(missing_manual_lua_tokens)
        )

    manual_launcher = root / "mame-manual-play.ps1"
    if not manual_launcher.is_file():
        fail(f"missing MAME manual-play launcher: {manual_launcher}")
    manual_launcher_text = manual_launcher.read_text(encoding="ascii")
    manual_launcher_tokens = (
        "mame-manual-play.lua",
        "LoadSpeed",
        "-autoboot_script",
        "-speed",
        "-throttle",
        "-cass",
        "-ramsize",
    )
    missing_manual_launcher_tokens = [
        token for token in manual_launcher_tokens if token not in manual_launcher_text
    ]
    if missing_manual_launcher_tokens:
        fail(
            "MAME manual-play launcher is missing markers: "
            + ", ".join(missing_manual_launcher_tokens)
        )

    irq1_launcher = root / "mame-irq1-test.ps1"
    if not irq1_launcher.is_file():
        fail(f"missing MAME IRQ1 launcher: {irq1_launcher}")
    irq1_launcher_text = irq1_launcher.read_text(encoding="ascii")
    irq1_launcher_tokens = (
        "mame-irq1-regression.lua",
        "SecondsToRun",
        "-autoboot_script",
        "-cass",
        "-ramsize",
        "irq1",
    )
    missing_irq1_launcher_tokens = [
        token for token in irq1_launcher_tokens if token not in irq1_launcher_text
    ]
    if missing_irq1_launcher_tokens:
        fail(
            "MAME IRQ1 launcher is missing markers: "
            + ", ".join(missing_irq1_launcher_tokens)
        )

    game_source = root / "src" / "main.s"
    game_text = game_source.read_text(encoding="ascii")
    game_tokens = (
        "CG3_GYBR",
        "SCREEN_BYTES",
        "game_draw_formation",
        "game_render_dynamic",
        "game_render_player_erase",
        "game_render_player_draw",
        "game_render_bullet_erase",
        "game_render_shot_erase",
        "game_render_bonus_erase",
        "game_render_hud",
        "FRAME_START_TICK",
        "BEAM_MIDDLE",
        "ROW_STAGE",
        "game_stage_fill",
        "game_copy_formation_line",
        "game_draw_formation_live_col",
        "game_draw_shields",
        "game_damage_shield",
        "game_alien_shot_update",
        "game_bonus_update",
        "game_restart_keyboard",
        "game_draw_game_over",
        "game_draw_text",
        "game_over_text",
        "game_over_instruction_text",
        "GAME_SCORE_0",
        "GAME_LIVES",
        "GAME_OVER",
        "GAME_FIRE_LATCH",
        "GAME_TICK",
        "TIMER_PHASE",
        "FORMATION_BUSY",
        "FORMATION_OLD_X",
        "FORMATION_NEW_ANIM",
        "game_update_formation_row",
        "BACKGROUND_COLOR",
        "ALIEN_LIVE",
        "$4C00",
        "$4C5A",
        "$4C6B",
    )
    missing_game_tokens = [token for token in game_tokens if token not in game_text]
    if missing_game_tokens:
        fail(f"game source is missing regression markers: {', '.join(missing_game_tokens)}")

    print(
        "regression: build artifacts pass "
        f"(utility ${utility_values['start']:04X}/{utility_values['size']} bytes, "
        f"calibrator ${calibrator_values['start']:04X}/{calibrator_values['size']} bytes, "
        f"irq1 ${irq1_values['start']:04X}/{irq1_values['size']} bytes, "
        f"game ${game_values['start']:04X}/{game_values['size']} bytes)"
    )
    print("regression: cassette framing pass")
    print("regression: source covers all eight MCX bank signatures")
    print("regression: IRQ1 inactive diagnostic markers present")
    print("regression: live timing calibrator markers present")
    print("regression: MAME Lua pixel harness markers present")
    print("regression: MAME Lua game harness markers present")
    print("regression: MAME and XRoar IRQ1 harness markers present")
    print("regression: WSL MAME automatic-calibration launcher markers present")
    print("regression: MAME IRQ1 launcher markers present")
    print("regression: MAME manual-play launcher markers present")
    print("regression: CG3 game layout and gameplay markers present")


def command_exists(command: str) -> bool:
    return shutil.which(command) is not None


def list_xroar_windows() -> list[XWindow]:
    try:
        result = subprocess.run(
            ["xwininfo", "-root", "-tree"],
            check=True,
            capture_output=True,
            text=True,
        )
    except (FileNotFoundError, subprocess.CalledProcessError):
        fail("WSLg X11 utility xwininfo is unavailable")
    return [
        XWindow(window_id, int(width), int(height))
        for window_id, width, height in WINDOW_RE.findall(result.stdout)
        if int(width) >= 300 and int(height) >= 200
    ]


def select_xroar_window(before: set[str]) -> XWindow | None:
    windows = list_xroar_windows()
    new_windows = [window for window in windows if window.window_id not in before]
    candidates = new_windows or windows
    if not candidates:
        return None
    return max(candidates, key=lambda window: window.width * window.height)


def capture_window(root: Path, window: XWindow, path: Path) -> None:
    helper = root / "scripts" / "x11_xroar.py"
    result = subprocess.run(
        [
            "python3",
            str(helper),
            "capture",
            window.window_id,
            str(window.width),
            str(window.height),
            str(path),
        ],
        cwd=root,
        capture_output=True,
        text=True,
    )
    if result.returncode != 0:
        fail(f"X11 capture failed: {result.stderr.strip() or result.stdout.strip()}")


def is_green(pixel: tuple[int, int, int]) -> bool:
    red, green, blue = pixel
    return green >= 40 and green >= red + 20 and green >= blue + 20


def line_pattern(image: object, row: int, count: int) -> tuple[bool, ...]:
    # The type is kept generic so importing Pillow is isolated to the emulator
    # stage. The object is an Image.Image at runtime.
    pattern: list[bool] = []
    for column in range(count):
        x0 = CHAR_X + column * CHAR_WIDTH
        y0 = CHAR_Y + row * CHAR_HEIGHT
        ink = any(
            is_green(image.getpixel((x, y)))  # type: ignore[attr-defined]
            for x in range(x0, x0 + GLYPH_WIDTH)
            for y in range(y0, y0 + GLYPH_HEIGHT)
        )
        pattern.append(ink)
    return tuple(pattern)


def playfield_cell_count(image: object) -> int:
    """Count occupied character cells in the gameplay area."""
    occupied = 0
    for row in range(5, 14):
        y0 = CHAR_Y + row * CHAR_HEIGHT
        for column in range(32):
            x0 = CHAR_X + column * CHAR_WIDTH
            ink = any(
                is_green(image.getpixel((x, y)))  # type: ignore[attr-defined]
                for x in range(x0, min(x0 + GLYPH_WIDTH, SCREEN_SIZE[0]))
                for y in range(y0, min(y0 + GLYPH_HEIGHT, SCREEN_SIZE[1]))
            )
            occupied += int(ink)
    return occupied


def check_screen(path: Path) -> tuple[bool, bool, bool]:
    try:
        from PIL import Image
    except ImportError:
        fail("WSLg screen checks require Python Pillow in the WSL environment")

    with Image.open(path) as original:
        image = original.convert("RGB")
        if image.size != SCREEN_SIZE:
            resampling = getattr(Image, "Resampling", Image)
            image = image.resize(SCREEN_SIZE, resampling.NEAREST)
        mcx_ok = line_pattern(image, 2, len(MCX_OK_PATTERN)) == MCX_OK_PATTERN
        timer_ok = line_pattern(image, 3, len(TIMER_OK_PATTERN)) == TIMER_OK_PATTERN
        playable_ok = playfield_cell_count(image) >= 6
    return mcx_ok, timer_ok, playable_ok


def run_emulator(root: Path, build_dir: Path, xroar: str, rom: Path, timeout: float) -> None:
    if not Path(xroar).is_file() and not command_exists(xroar):
        fail(f"XRoar executable was not found: {xroar}")
    if not rom.is_file():
        fail(f"MCX ROM was not found: {rom}")
    if not command_exists("xwininfo"):
        fail("WSLg screen check requires xwininfo")
    if not command_exists("python3"):
        fail("WSLg screen check requires python3")

    cassette = build_dir / "environment-test.c10"
    screenshot = build_dir / "regression-screen.png"
    log_path = build_dir / "regression-xroar.log"
    before = {window.window_id for window in list_xroar_windows()}
    command = [
        xroar,
        "-q",
        "-machine",
        "mc10",
        "-cart",
        "mcx128",
        "-cart-rom",
        str(rom),
        "-run",
        str(cassette),
        "-no-tape-fast",
        "-no-ratelimit",
    ]
    print("regression: launching patched XRoar screen test")
    log = log_path.open("w", encoding="utf-8", buffering=1)
    process = subprocess.Popen(
        command,
        cwd=root,
        stdout=log,
        stderr=subprocess.STDOUT,
        start_new_session=True,
    )
    try:
        deadline = time.monotonic() + timeout
        last_state = (False, False, False)
        while time.monotonic() < deadline:
            if process.poll() is not None:
                fail(f"XRoar exited before the expected screen state; see {log_path}")
            window = select_xroar_window(before)
            if window is not None:
                capture_window(root, window, screenshot)
                last_state = check_screen(screenshot)
                if last_state[:2] == (True, True):
                    # The timer status is written immediately before the game
                    # state is initialized. Allow the first complete redraw to
                    # finish before retaining the proof capture.
                    time.sleep(0.75)
                    capture_window(root, window, screenshot)
                    last_state = check_screen(screenshot)
                    if last_state == (True, True, True):
                        print(
                            "regression: XRoar screen pass "
                            "(MCX128 RAM: OK, TIMER: OK, playfield rendered)"
                        )
                        return
            time.sleep(0.25)
        fail(
            "XRoar screen did not reach "
            f"MCX128 RAM: OK and TIMER: OK; last state={last_state}; "
            f"capture={screenshot}; log={log_path}"
        )
    finally:
        if process.poll() is None:
            process.terminate()
            try:
                process.wait(timeout=2)
            except subprocess.TimeoutExpired:
                process.kill()
                process.wait(timeout=2)
        log.close()


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--build-dir", type=Path, default=None)
    parser.add_argument("--xroar", default=None, help="WSL path to the XRoar executable")
    parser.add_argument("--rom", type=Path, default=None, help="WSL path to an MCX ROM image")
    parser.add_argument("--timeout", type=float, default=20.0)
    parser.add_argument(
        "--skip-emulator",
        action="store_true",
        help="run build, cassette, and source checks without WSLg",
    )
    args = parser.parse_args()
    root = Path(__file__).resolve().parent.parent
    build_dir = args.build_dir or Path(os.environ.get("MC10_BUILD_DIR", root / "build"))
    if not build_dir.is_absolute():
        build_dir = (root / build_dir).resolve()

    try:
        check_artifacts(root, build_dir)
        if args.skip_emulator:
            print("regression: emulator stage skipped")
            return 0

        xroar = args.xroar or os.environ.get("MC10_XROAR") or "/usr/local/bin/xroar"
        rom_value = args.rom or os.environ.get("MC10_MCX_DIRECT_ROM") or os.environ.get("MC10_MCX_ROM")
        if not rom_value:
            fail(
                "MCX runtime stage requires --rom, MC10_MCX_DIRECT_ROM, or "
                "MC10_MCX_ROM"
            )
        rom = Path(rom_value)
        if not rom.is_absolute():
            rom = (root / rom).resolve()
        run_emulator(root, build_dir, xroar, rom, args.timeout)
        return 0
    except RegressionError as exc:
        print(f"regression: FAIL: {exc}", file=sys.stderr)
        return 1
    except (OSError, subprocess.SubprocessError) as exc:
        print(f"regression: FAIL: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
