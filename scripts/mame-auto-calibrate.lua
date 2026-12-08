-- MAME 0.289 automatic timing calibration for the MC-10 Space Invaders image.
--
-- This script requires the companion MAME driver patch:
--   patches/mame0289-mc10-fs-write-probe.patch
--
-- Measure the raster period and phase, then sample nearby phase candidates
-- against the actual scanline and write zone. The driver probe supplies
-- legacy FS statistics for the result file.
--
-- Run through scripts/mame-auto-calibrate.ps1.

local machine = manager.machine
local cassette = machine.cassettes[":cassette"]
local screen = machine.screens[":screen"]
local keyboard = machine.natkeyboard
local cpu = machine.devices[":maincpu"]
local program_space = cpu and cpu.spaces["program"]

local GAME_CAL_MODE = 0x4C70
local GAME_CAL_COMMAND = 0x4C71
local GAME_TIMER_PERIOD_H = 0x4C6C
local GAME_TIMER_PHASE_H = 0x4C6E
local GAME_DEMO_TICK = 0x4C72
local FRAME_START_TICK = 0x4C75
local BEAM_ZONE = 0x4C7B

local PROBE_BASE = 0xBFE0
local PROBE_RESET = PROBE_BASE + 0x0F
local PROBE_MAGIC = 0xA5
local PROBE_VERSION = 0x01

local SAFE_FS_LEVEL = 0 -- legacy result metadata
local CPU_CLOCK = 3579545 / 4
local MEASURED_PERIOD = math.floor(screen.frame_period * CPU_CLOCK + 0.5)
local PHASE_MIN = -0x0040
local PHASE_MAX = 0x0040
local PHASE_STEP = 0x0008
local SETTLE_FRAMES = 2
local SAMPLE_FRAMES = 8
local CANDIDATE_TIMEOUT = 90
local EXEC_MIN_FRAME = 2400
local EXEC_TIMEOUT_FRAME = 9000
local TAPE_SETTLE_FRAMES = 30

assert(cassette, "MC-10 cassette device not found")
assert(screen, "MC-10 screen device not found")
assert(keyboard and keyboard.can_post, "MC-10 natural keyboard input is unavailable")
assert(program_space, "MC-10 CPU program address space not found")

local function read_byte(address)
    return program_space:read_u8(address)
end

local function write_byte(address, value)
    program_space:write_u8(address, value % 0x100)
end

local function read_word(address)
    return 0x100 * read_byte(address) + read_byte(address + 1)
end

local function write_word(address, value)
    value = value % 0x10000
    write_byte(address, math.floor(value / 0x100))
    write_byte(address + 1, value)
end

local function signed_hex(value)
    if value < 0 then
        return string.format("-$%04X", -value)
    end
    return string.format("+$%04X", value)
end

local function probe_word(offset)
    return read_byte(PROBE_BASE + offset) + 0x100 * read_byte(PROBE_BASE + offset + 1)
end

local function probe_sample()
    return {
        edges = probe_word(0x04),
    }
end

local function beam_clock()
    return math.floor((screen.frame_period - screen:time_until_pos(0)) * CPU_CLOCK + 0.5)
        % MEASURED_PERIOD
end

local function anchor_error(beam)
    local elapsed = (read_word(0x0009) - read_word(FRAME_START_TICK)) % 0x10000
    return (217 * 57 - beam + elapsed + MEASURED_PERIOD // 2)
        % MEASURED_PERIOD - MEASURED_PERIOD // 2
end

local function candidate_better(candidate, best)
    if not best then
        return true
    end
    if candidate.risk ~= best.risk then
        return candidate.risk < best.risk
    end
    if candidate.unsafe ~= best.unsafe then
        return candidate.unsafe < best.unsafe
    end
    if candidate.phase_error ~= best.phase_error then
        return candidate.phase_error < best.phase_error
    end
    return candidate.writes > best.writes
end

local function print_candidate(candidate, ordinal, total_candidates)
    print(string.format(
        "MC-10 auto calibration: candidate %d/%d period=$%04X phase=%s writes=%d unsafe=%d high=%d low=%d edges=%d risk=%.6f",
        ordinal,
        total_candidates,
        candidate.period,
        signed_hex(candidate.phase),
        candidate.writes,
        candidate.unsafe,
        candidate.writes_high,
        candidate.writes_low,
        candidate.edges,
        candidate.risk))
end

local function write_calibration_candidate(period, phase)
    write_word(GAME_TIMER_PERIOD_H, period)
    write_word(GAME_TIMER_PHASE_H, phase)
    write_byte(PROBE_RESET, PROBE_MAGIC)
    write_byte(GAME_CAL_COMMAND, 0x01)
end

local unsafe_count = 0
local phase_error = 0
local writes_high, writes_low, last_address, last_data = 0, 0, 0, 0
local sampling = false
calibration_vram_tap = program_space:install_write_tap(0x4000, 0x4BFF, "two_zone_calibration", function(address, data)
    if not sampling then return end
    last_address, last_data = address, data
    if read_byte(PROBE_BASE + 2) == 0 then
        writes_low = writes_low + 1
    else
        writes_high = writes_high + 1
    end
    local clock = beam_clock()
    local beam = clock // 57
    local row = (address - 0x4000) // 32
    local zone = read_byte(BEAM_ZONE)
    local active = beam >= 25 and beam < 217
    if (zone == 0 and (row < 48 or (active and beam >= 121)))
        or (zone == 1 and (row >= 48 or (active and beam < 121)))
        or (zone == 2 and active) or zone > 2 then
        unsafe_count = unsafe_count + 1
    end
    phase_error = math.max(phase_error, math.abs(anchor_error(clock)))
end)

local function score_current_candidate(period, phase)
    local sample = probe_sample()
    local unsafe = unsafe_count
    local writes = writes_low + writes_high
    local risk = 1.0
    if writes > 0 then
        risk = unsafe / writes
    end
    return {
        period = period,
        phase = phase,
        writes = writes,
        unsafe = unsafe,
        writes_high = writes_high,
        writes_low = writes_low,
        edges = sample.edges,
        risk = risk,
        phase_error = phase_error,
        last_address = last_address,
        last_data = last_data,
    }
end

local function write_result(candidate)
    local file, error_message = io.open("build/mame-auto-calibration.json", "w")
    if not file then
        print("MC-10 auto calibration: result file unavailable: " .. tostring(error_message))
        return
    end
    file:write(string.format(
        "{\n  \"period\": %d,\n  \"phase\": %d,\n  \"phase_hex\": \"%s\",\n  \"safe_fs_level\": %d,\n  \"writes\": %d,\n  \"unsafe_writes\": %d,\n  \"writes_fs_high\": %d,\n  \"writes_fs_low\": %d,\n  \"fs_edges\": %d,\n  \"last_address\": %d,\n  \"last_data\": %d\n}\n",
        candidate.period,
        candidate.phase,
        signed_hex(candidate.phase),
        SAFE_FS_LEVEL,
        candidate.writes,
        candidate.unsafe,
        candidate.writes_high,
        candidate.writes_low,
        candidate.edges,
        candidate.last_address,
        candidate.last_data))
    file:close()
end

local function fail(message)
    print("MC-10 auto calibration: FAIL: " .. message)
    machine:exit()
    error("MC-10 auto calibration: " .. message)
end

keyboard.in_use = true
keyboard:post_coded("CLOADM{ENTER}")
print("MC-10 auto calibration: CLOADM{ENTER}")

local frame = 0
local started = false
local exec_sent = false
local tape_end_frame = nil
local state = "load"
local state_frame = 0
local candidate_index = 0
local candidate_list = {}
local best = nil
local selected = nil

local function begin_phase_scan()
    local center = read_word(GAME_TIMER_PHASE_H) + anchor_error(beam_clock())
    for offset = PHASE_MIN, PHASE_MAX, PHASE_STEP do
        local phase = (center + offset + 0x8000) % 0x10000 - 0x8000
        candidate_list[#candidate_list + 1] = {
            period = MEASURED_PERIOD,
            phase = phase,
        }
    end
    candidate_index = 0
    best = nil
    state = "candidate_start"
    state_frame = frame
    print(string.format(
        "MC-10 auto calibration: probe active, scanning %d phase candidates",
        #candidate_list))
end

local function start_next_candidate()
    candidate_index = candidate_index + 1
    if candidate_index > #candidate_list then
        selected = best
        if selected.unsafe ~= 0 then
            fail("every calibration candidate wrote outside its safe beam window")
        end
        write_word(GAME_TIMER_PERIOD_H, selected.period)
        write_word(GAME_TIMER_PHASE_H, selected.phase)
        write_byte(GAME_CAL_COMMAND, 0x02)
        state = "accept"
        state_frame = frame
        print(string.format(
            "MC-10 auto calibration: best period=$%04X phase=%s error=%d E-clocks writes=%d; accepting",
            selected.period, signed_hex(selected.phase), selected.phase_error, selected.writes))
        return
    end
    local candidate = candidate_list[candidate_index]
    write_calibration_candidate(candidate.period, candidate.phase)
    state = "candidate_settle"
    state_frame = frame
end

frame_subscription = emu.add_machine_frame_notifier(function()
    frame = frame + 1

    if not started and frame >= 240 then
        cassette:play()
        started = true
        print(string.format("MC-10 auto calibration: cassette PLAY at frame %d", frame))
    end

    local tape_at_end = cassette.length > 0 and cassette.position >= cassette.length - 0.25
    if started and not exec_sent and tape_at_end and not tape_end_frame then
        tape_end_frame = frame
        print(string.format("MC-10 auto calibration: cassette end at frame %d", frame))
    end
    local end_settled = tape_end_frame and frame >= tape_end_frame + TAPE_SETTLE_FRAMES
    if started and not exec_sent and frame >= EXEC_MIN_FRAME
        and (end_settled or frame >= EXEC_TIMEOUT_FRAME) then
        cassette:stop()
        keyboard:post_coded("EXEC{ENTER}")
        exec_sent = true
        state = "wait_demo"
        state_frame = frame
        print(string.format("MC-10 auto calibration: EXEC{ENTER} at frame %d", frame))
    end

    if not exec_sent then
        return
    end

    if state == "wait_demo" then
        if read_byte(PROBE_BASE) ~= PROBE_MAGIC
            or read_byte(PROBE_BASE + 0x01) ~= PROBE_VERSION then
            if frame - state_frame > CANDIDATE_TIMEOUT then
                fail("instrumented MAME probe is not present; apply the mc10.cpp patch and rebuild MAME")
            end
            return
        end
        if read_byte(GAME_CAL_MODE) == 1 then
            if read_byte(GAME_DEMO_TICK) == 0 then
                return
            end
            begin_phase_scan()
        elseif frame - state_frame > CANDIDATE_TIMEOUT then
            fail("game did not enter calibration demo mode")
        end
        return
    end

    if state == "candidate_start" then
        start_next_candidate()
        return
    end

    if state == "candidate_settle" then
        if read_byte(GAME_CAL_COMMAND) == 0 and frame >= state_frame + SETTLE_FRAMES then
            write_byte(PROBE_RESET, PROBE_MAGIC)
            unsafe_count = 0
            phase_error = 0
            writes_high, writes_low = 0, 0
            sampling = true
            state = "candidate_sample"
            state_frame = frame
        elseif frame - state_frame > CANDIDATE_TIMEOUT then
            fail(string.format("candidate %d was not re-armed", candidate_index))
        end
        return
    end

    if state == "candidate_sample" then
        if frame >= state_frame + SAMPLE_FRAMES then
            sampling = false
            local candidate = score_current_candidate(
                candidate_list[candidate_index].period,
                candidate_list[candidate_index].phase)
            if candidate.writes < 10 then
                fail("demo produced too few visible-RAM writes; renderer or probe is not active")
            end
            if candidate_better(candidate, best) then
                best = candidate
            end
            print_candidate(candidate, candidate_index, #candidate_list)
            state = "candidate_start"
            state_frame = frame
        end
        return
    end

    if state == "accept" then
        if read_byte(GAME_CAL_MODE) == 0 and read_byte(GAME_CAL_COMMAND) == 0
            and read_byte(0x4CA0) == 0 and frame >= state_frame + SETTLE_FRAMES + 4 then
            print(string.format(
                "MC-10 auto calibration: PASS period=$%04X phase=%s FS-level=%d unsafe=%d/%d",
                selected.period,
                signed_hex(selected.phase),
                SAFE_FS_LEVEL,
                selected.unsafe,
                selected.writes))
            write_result(selected)
            local snapshot_error = screen:snapshot("mame-auto-calibration.png")
            if snapshot_error then
                print("MC-10 auto calibration: snapshot warning: " .. tostring(snapshot_error))
            end
            machine:exit()
            state = "done"
        elseif frame - state_frame > CANDIDATE_TIMEOUT then
            fail("game did not accept the selected calibration")
        end
        return
    end
end)
