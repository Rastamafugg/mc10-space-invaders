-- Load the standalone CG3 audio cassette and verify the fast timer cadence.
-- Run with -cass build/audio-experiment.c10 and -wavwrite <output.wav>.

local machine = manager.machine
local cassette = machine.cassettes[":cassette"]
local screen = machine.screens[":screen"]
local keyboard = machine.natkeyboard
local cpu = machine.devices[":maincpu"]
local memory = cpu and cpu.spaces["program"]
assert(cassette and screen and keyboard and keyboard.can_post and memory,
    "MC-10 cassette, screen, keyboard, or memory is unavailable")

local frame = 0
local playing = false
local exec_sent = false
local tape_end_frame = nil
local baseline_frame = nil
local baseline_count = nil
local baseline_foreground = nil
local saw_low_step = false
local saw_high_step = false
local saw_low_output = false
local saw_high_output = false

local function trace(label)
    local pc_entry = cpu.state["PC"] or cpu.state["CURPC"] or cpu.state["rPC"]
    local pc = pc_entry and pc_entry.value or -1
    print(string.format(
        "MC-10 audio trace: %s frame=%d pc=%04X code=%02X tape=%.2f/%.2f playing=%s",
        label, frame, pc, memory:read_u8(0x5000),
        cassette.position, cassette.length, tostring(cassette.is_playing)))
end

local function byte(address)
    return memory:read_u8(address)
end

local function count()
    return byte(0x00E2) * 256 + byte(0x00E3)
end

local function fail(message)
    print("MC-10 audio experiment: FAIL: " .. message)
    machine:exit()
    error(message)
end

keyboard.in_use = true
keyboard:post_coded("CLOADM{ENTER}")

audio_subscription = emu.add_machine_frame_notifier(function()
    frame = frame + 1

    if not playing and frame >= 240 then
        cassette:play()
        playing = true
    end

    if frame == 1200 then
        trace("loading")
    end

    local tape_at_end = cassette.length > 0
        and cassette.position >= cassette.length - 0.25
    if playing and not tape_end_frame and tape_at_end then
        tape_end_frame = frame
    end
    if playing and not exec_sent and frame >= 1800
        and ((tape_end_frame and frame >= tape_end_frame + 30) or frame >= 7200) then
        trace("before-exec")
        cassette:stop()
        keyboard:post_coded("EXEC{ENTER}")
        exec_sent = true
        print("MC-10 audio experiment: EXEC posted at frame " .. frame)
    end

    if exec_sent and not baseline_frame
        and byte(0x4206) == 0x7E and byte(0x00E1) == 0x14 then
        baseline_frame = frame
        baseline_count = count()
        baseline_foreground = byte(0x00E5)
        print(string.format("MC-10 audio baseline: frame=%d count=%d", frame, baseline_count))
    end

    if baseline_frame then
        saw_low_step = saw_low_step or byte(0x00E1) == 0x14
        saw_high_step = saw_high_step or byte(0x00E1) == 0x18
        saw_low_output = saw_low_output or byte(0x00E4) == 0x24
        saw_high_output = saw_high_output or byte(0x00E4) == 0xA4
    end

    if baseline_frame and frame >= baseline_frame + 120 then
        local delta = (count() - baseline_count) % 65536
        local foreground = byte(0x00E5)
        local last = byte(0x00E4)
        local step = byte(0x00E1)
        local compare = byte(0x000B) * 256 + byte(0x000C)
        if delta < 10600 or delta > 11800 then
            fail(string.format("wrong sample count over 120 fields: %d", delta))
        end
        if foreground == baseline_foreground then
            fail("foreground did not advance")
        end
        if last ~= 0x24 and last ~= 0xA4 then
            fail(string.format("CG3/audio output byte is %02X", last))
        end
        if step ~= 0x14 and step ~= 0x18 then
            fail(string.format("audio pitch step is %02X", step))
        end
        if not (saw_low_step and saw_high_step and saw_low_output and saw_high_output) then
            fail("both pitch settings and both one-bit output levels were not observed")
        end
        if compare == 0 then
            fail("output compare register was not scheduled")
        end
        local snapshot_error = screen:snapshot("mame-audio-experiment.png")
        if snapshot_error then
            fail("snapshot failed: " .. tostring(snapshot_error))
        end
        print(string.format(
            "MC-10 audio experiment: PASS: %d samples/120 fields, step=%02X, last=%02X",
            delta, step, last))
        machine:exit()
    end

    if frame >= 12000 then
        trace("timeout")
        fail("cassette execution or audio cadence timed out")
    end
end)
