-- MAME 0.289 manual-play launcher for the MC-10 Space Invaders target.

local machine = manager.machine
local keyboard = machine.natkeyboard
local cpu = machine.devices[":maincpu"]
local program_space = cpu and cpu.spaces["program"]
local video = machine.video
local ui = manager.ui
local cassette_mode = os.getenv("MC10_MAME_MANUAL_MODE") == "cassette"

local frame = 0
local game_started = false

-- game_main_loop through game_beam_poll in the assembler listing.
local GAME_LOOP_FIRST = 0x503F
local GAME_LOOP_LAST = 0x5088
local GAME_CAL_MODE = 0x4C70
local GAME_DEMO_TICK = 0x4C72
local BEAM_TRANSITION = 0x4CA0

assert(cpu and program_space, "MC-10 CPU program address space not found")
assert(video, "MAME video manager is unavailable")
assert(ui, "MAME UI manager is unavailable")

if keyboard then
    keyboard.in_use = cassette_mode
end
ui.show_fps = true

local function cpu_pc()
    local pc_entry = cpu.state["PC"] or cpu.state["CURPC"] or cpu.state["rPC"]
    return pc_entry and pc_entry.value or -1
end

local function game_main_loop_active()
    local pc = cpu_pc()
    -- A frame callback may land in a render subroutine each time. A demo
    -- update also proves the loop has started. Ignore initialization polls.
    return program_space:read_u8(BEAM_TRANSITION) == 0
        and ((pc >= GAME_LOOP_FIRST and pc <= GAME_LOOP_LAST)
            or (program_space:read_u8(GAME_CAL_MODE) == 1
                and program_space:read_u8(GAME_DEMO_TICK) ~= 0))
end

local function set_normal_speed()
    local speed_factor = video.speed_factor
    local normal_rate = 1.0
    if speed_factor and speed_factor > 0 then
        -- throttle_rate is relative to MAME's configured -speed factor.
        normal_rate = 1000.0 / speed_factor
    end
    video.throttle_rate = normal_rate
    video.throttled = true
    return speed_factor, normal_rate
end

local function restore_normal_speed()
    game_started = true
    if keyboard then
        keyboard.in_use = false
    end
    local speed_factor, normal_rate = set_normal_speed()
    print(string.format(
        "MC-10 manual play: game loop reached at frame %d (PC=$%04X), normal speed restored (factor=%d rate=%.3f)",
        frame,
        cpu_pc(),
        speed_factor or 1000,
        normal_rate))
    machine:popmessage("SPACE INVADERS READY: ENTER starts play")
end

if not cassette_mode then
    local LOAD_ADDRESS = 0x5000
    local RAM_END = 0x9000 -- Exclusive, with the launcher's 20K of RAM.
    local BOOT_TIMEOUT_FRAMES = 120
    local START_TIMEOUT_FRAMES = 120
    local binary_path = os.getenv("MC10_MAME_GAME_BIN") or "build/space-invaders.bin"
    local pc_entry = assert(cpu.state["PC"], "MC-10 PC register not found")
    local cc_entry = assert(cpu.state["CC"], "MC-10 condition code register not found")

    local function direct_load_failed(message)
        set_normal_speed()
        machine:popmessage("MC-10 direct load failed: " .. message)
        emu.print_error("MC-10 manual play: " .. message)
    end

    local binary_file, open_error = io.open(binary_path, "rb")
    if not binary_file then
        direct_load_failed(open_error)
        return
    end
    local binary = binary_file:read(RAM_END - LOAD_ADDRESS + 1)
    binary_file:close()
    if not binary or #binary == 0 or #binary > RAM_END - LOAD_ADDRESS then
        direct_load_failed("invalid game binary size: " .. binary_path)
        return
    end

    local injected_frame
    local failed = false
    video.throttled = false
    frame_subscription = emu.add_machine_frame_notifier(function()
        if game_started or failed then
            return
        end
        frame = frame + 1

        if not injected_frame then
            -- The stock ROM probes RAM until about frame 40 on MAME 0.289
            -- with 20K. Wait for BASIC's OK prompt and cursor in video RAM.
            if program_space:read_u8(0x4040) == 0x4F
                and program_space:read_u8(0x4041) == 0x4B
                and program_space:read_u8(0x4060) == 0x8F then
                for index = 1, #binary do
                    program_space:write_u8(LOAD_ADDRESS + index - 1, binary:byte(index))
                end
                -- Mask interrupts before redirecting PC. The entry point
                -- initializes the stack, timer, video and game workspace.
                cc_entry.value = cc_entry.value | 0x10
                pc_entry.value = LOAD_ADDRESS
                injected_frame = frame
                print(string.format(
                    "MC-10 manual play: BASIC ready, injected %d bytes at $%04X and set PC at frame %d",
                    #binary, LOAD_ADDRESS, frame))
            elseif frame >= BOOT_TIMEOUT_FRAMES then
                failed = true
                direct_load_failed("BASIC prompt did not appear")
            end
        elseif game_main_loop_active() then
            restore_normal_speed()
        elseif frame >= injected_frame + START_TIMEOUT_FRAMES then
            failed = true
            direct_load_failed(string.format("game loop did not start (PC=$%04X)", cpu_pc()))
        end
    end)
    return
end

-- MAME starts with the cassette motor stopped. Wait for the actual tape end
-- and let BASIC settle after the transfer before issuing EXEC.
local cassette = assert(machine.cassettes[":cassette"], "MC-10 cassette device not found")
assert(keyboard and keyboard.can_post, "MC-10 natural keyboard input is unavailable")

local CASSETTE_START_FRAME = 240
local EXEC_MIN_FRAME = 2400
local TAPE_SETTLE_FRAMES = 30
local LOAD_TIMEOUT_FRAME = 9000
local cassette_started = false
local tape_end_frame = nil
local exec_sent = false
local load_timeout_reported = false

video.throttled = true
keyboard:post_coded("CLOADM{ENTER}")
machine:popmessage("MC-10 loading Space Invaders")
print("MC-10 manual play: CLOADM{ENTER}")

frame_subscription = emu.add_machine_frame_notifier(function()
    frame = frame + 1

    if not cassette_started and frame >= CASSETTE_START_FRAME then
        cassette:play()
        cassette_started = true
        print(string.format("MC-10 manual play: cassette PLAY at frame %d", frame))
    end

    local tape_at_end = cassette.length > 0
        and cassette.position >= cassette.length - 0.25
    if cassette_started and not exec_sent then
        if tape_at_end and not tape_end_frame then
            tape_end_frame = frame
            print(string.format(
                "MC-10 manual play: cassette end detected at frame %d (%.2f/%.2f)",
                frame,
                cassette.position,
                cassette.length))
        end

        local end_settled = tape_end_frame
            and frame >= tape_end_frame + TAPE_SETTLE_FRAMES
        if frame >= EXEC_MIN_FRAME and end_settled then
            cassette:stop()
            keyboard:post_coded("EXEC{ENTER}")
            exec_sent = true
            print(string.format("MC-10 manual play: EXEC{ENTER} at frame %d", frame))
        elseif frame >= LOAD_TIMEOUT_FRAME and not load_timeout_reported then
            load_timeout_reported = true
            cassette:stop()
            machine:popmessage("MC-10 cassette load timeout")
            print("MC-10 manual play: ERROR cassette end was not detected")
        end
    end

    if exec_sent and not game_started and not keyboard.is_posting and game_main_loop_active() then
        restore_normal_speed()
    end
end)
