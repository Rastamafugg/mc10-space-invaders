#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="${MC10_BUILD_DIR:-$ROOT/build}"
CASSETTE="$BUILD_DIR/space-invaders.c10"
AUTO_SCRIPT="$ROOT/scripts/mame-auto-calibrate.lua"
SNAPSHOT_DIR="${MC10_MAME_SNAPSHOT_DIR:-$BUILD_DIR/mame-snapshots}"
RESULT="$BUILD_DIR/mame-auto-calibration.json"
SECONDS_TO_RUN="${MC10_MAME_CALIBRATION_SECONDS:-180}"
MAME="${MC10_MAME_TIMING:-}"
ROMPATH="${MC10_MAME_ROMPATH:-}"
VIDEO="${MC10_MAME_VIDEO:-soft}"
RUNTIME_DIR="${MC10_MAME_RUNTIME_DIR:-}"

fail() {
    printf 'mame-auto-calibrate: %s\n' "$*" >&2
    exit 1
}

usage() {
    printf '%s\n' \
        'Usage: bash scripts/mame-auto-calibrate.sh' \
        'Environment:' \
        '  MC10_MAME_TIMING       Linux instrumented MAME path or command' \
        '  MC10_MAME_ROMPATH      MAME ROM search path' \
        '  MC10_MAME_RUNTIME_DIR  directory containing bundled Linux runtime libraries' \
        '  MC10_MAME_VIDEO        MAME video backend, default: soft' \
        '  MC10_MAME_CALIBRATION_SECONDS  MAME run limit, default: 180'
}

if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
    usage
    exit 0
fi

case "$SECONDS_TO_RUN" in
    ''|*[!0-9]*)
        fail 'MC10_MAME_CALIBRATION_SECONDS must be a positive integer'
        ;;
esac
if (( SECONDS_TO_RUN < 1 )); then
    fail 'MC10_MAME_CALIBRATION_SECONDS must be a positive integer'
fi

to_wsl_path() {
    local value="$1"
    local part
    local converted
    local result

    if [[ "$value" == *';'* ]]; then
        result=""
        IFS=';' read -r -a parts <<< "$value"
        for part in "${parts[@]}"; do
            converted="$(to_wsl_path "$part")"
            if [[ -n "$result" ]]; then
                result+=:
            fi
            result+="$converted"
        done
        printf '%s' "$result"
        return
    fi

    if [[ "$value" =~ ^[A-Za-z]:[\\/].* ]]; then
        command -v wslpath >/dev/null 2>&1 || fail "wslpath is required to resolve Windows path: $value"
        value="$(wslpath -u "$value")" || fail "could not resolve Windows path: $1"
    fi
    printf '%s' "$value"
}

if [[ -n "$MAME" ]]; then
    MAME="$(to_wsl_path "$MAME")"
else
    for candidate in \
        "$BUILD_DIR/mame0289-mc10-fs-instrumented" \
        "$ROOT/build/mame0289-mc10-fs-instrumented" \
        "/mnt/e/tools/mame0289-mc10-fs-instrumented"; do
        if [[ -x "$candidate" ]]; then
            MAME="$candidate"
            break
        fi
    done
    if [[ -z "$MAME" ]] && command -v mame >/dev/null 2>&1; then
        MAME="$(command -v mame)"
    fi
fi

if [[ "$MAME" != */* ]]; then
    MAME="$(command -v "$MAME" 2>/dev/null || true)"
fi
[[ -n "$MAME" ]] || fail 'no Linux MAME binary found; set MC10_MAME_TIMING'
[[ -f "$MAME" ]] || fail "MAME binary does not exist: $MAME"
[[ -x "$MAME" ]] || fail "MAME binary is not executable: $MAME"
if command -v file >/dev/null 2>&1 && ! file "$MAME" | grep -q 'ELF'; then
    fail "MAME path is not a Linux ELF binary: $MAME"
fi

if [[ -z "$RUNTIME_DIR" && "$MAME" == */* && -d "${MAME}-libs" ]]; then
    RUNTIME_DIR="${MAME}-libs"
fi
if [[ -n "$RUNTIME_DIR" ]]; then
    RUNTIME_DIR="$(to_wsl_path "$RUNTIME_DIR")"
    [[ -d "$RUNTIME_DIR" ]] || fail "MAME runtime directory does not exist: $RUNTIME_DIR"
    if [[ -n "${LD_LIBRARY_PATH:-}" ]]; then
        export LD_LIBRARY_PATH="$RUNTIME_DIR:$LD_LIBRARY_PATH"
    else
        export LD_LIBRARY_PATH="$RUNTIME_DIR"
    fi
fi

if [[ -z "$ROMPATH" && -f "${HOME:-}/.xroar/roms/mc10.rom" ]]; then
    ROMPATH="${HOME}/.xroar/roms"
fi

if [[ ! -f "$CASSETTE" ]]; then
    command -v bash >/dev/null 2>&1 || fail 'bash is required to build the cassette'
    printf 'mame-auto-calibrate: cassette missing, building it\n'
    bash "$ROOT/scripts/build.sh" build
fi
[[ -f "$CASSETTE" ]] || fail "cassette build did not produce: $CASSETTE"
[[ -f "$AUTO_SCRIPT" ]] || fail "calibration script is missing: $AUTO_SCRIPT"
command -v python3 >/dev/null 2>&1 || fail 'python3 is required to verify the calibration result'

if [[ -n "$ROMPATH" ]]; then
    ROMPATH="$(to_wsl_path "$ROMPATH")"
    [[ -d "$ROMPATH" ]] || fail "MAME ROM path does not exist: $ROMPATH"
fi

probe_log="$(mktemp)"
trap 'rm -f "$probe_log"' EXIT
if "$MAME" -version >"$probe_log" 2>&1; then
    :
else
    probe_status=$?
    printf '%s\n' 'mame-auto-calibrate: MAME could not be executed.' >&2
    sed -n '1,20p' "$probe_log" >&2
    fail "check the Linux runtime for $MAME, or rebuild MAME inside this WSL distribution (exit $probe_status)"
fi

mkdir -p "$SNAPSHOT_DIR"
rm -f "$RESULT"

mame_args=(
    mc10
    -ramsize 20K
    -cass "$CASSETTE"
    -autoboot_delay 2
    -autoboot_script "$AUTO_SCRIPT"
    -snapshot_directory "$SNAPSHOT_DIR"
    -noreadconfig
    -window
    -nomaximize
    -nothrottle
    -video "$VIDEO"
    -sound none
    -seconds_to_run "$SECONDS_TO_RUN"
)
if [[ -n "$ROMPATH" ]]; then
    mame_args=(-rompath "$ROMPATH" "${mame_args[@]}" )
fi

printf 'mame-auto-calibrate: MAME=%s\n' "$MAME"
printf 'mame-auto-calibrate: cassette=%s\n' "$CASSETTE"
if [[ -n "$ROMPATH" ]]; then
    printf 'mame-auto-calibrate: rompath=%s\n' "$ROMPATH"
fi
printf 'mame-auto-calibrate: starting automatic calibration\n'

if "$MAME" "${mame_args[@]}"; then
    :
else
    mame_status=$?
    fail "MAME automatic calibration failed with exit code $mame_status"
fi

[[ -s "$RESULT" ]] || fail "MAME exited without writing $RESULT"
python3 -c '
import json
import sys
from pathlib import Path

path = Path(sys.argv[1])
data = json.loads(path.read_text(encoding="ascii"))
required = {
    "period", "phase", "phase_hex", "safe_fs_level", "writes",
    "unsafe_writes", "writes_fs_high", "writes_fs_low", "fs_edges",
    "last_address", "last_data",
}
missing = sorted(required.difference(data))
if missing:
    raise SystemExit("missing result fields: " + ", ".join(missing))
if data["writes"] < 10:
    raise SystemExit("calibration result contains too few writes")
print("mame-auto-calibrate: verified " + str(path))
' "$RESULT"
cat "$RESULT"
