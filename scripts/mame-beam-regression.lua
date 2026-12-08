-- Run with the same MAME arguments as mame-game-regression.lua,
-- substituting this script as -autoboot_script. MAME 0.289 needs no patch.

local machine = manager.machine
local screen = machine.screens[":screen"]
local cpu = machine.devices[":maincpu"]
local space = cpu.spaces["program"]
local field = 262 * 57
local active_top = 25
local active_end = active_top + 192
local vblank_start = active_end * 57
local first_tick = 0x4C75
local zone_address = 0x4C7B
local transition_address = 0x4CA0

local chosen_phase, demo_frames, ready = nil, 0, false
local marker_count, marker_error, writes, collisions, outside = 0, 0, 0, 0, 0
local demo_writes, late_fields = 0, 0
local game_passed, deep_fields = false, 0
local last_marker, repeated_markers = nil, 0
local transition_writes, transition_collisions = 0, 0
local starts, durations, first_write, last_write = {}, {}, {}, {}
local lower_rows, upper_rows, mixed_rows = 0, 0, 0

local function word(address)
    return (space:read_u8(address) << 8) | space:read_u8(address + 1)
end

local function screen_clock()
    -- MAME 0.289 does not bind screen_device::vpos() to Lua. Recover the
    -- actual raster position from the same device's time to line zero.
    local position = (screen.frame_period - screen:time_until_pos(0, 0)) / screen.frame_period
    return math.floor(position * field + 0.5) % field
end

local function signed_field(value)
    return (value + field // 2) % field - field // 2
end

local function elapsed()
    return (word(0x0009) - word(first_tick)) & 0xFFFF
end

local function beam_frame()
    if not chosen_phase and space:read_u8(0x4C70) == 1 and space:read_u8(0x4C72) ~= 0 then
        chosen_phase = (word(0x4C6E) + signed_field(vblank_start - screen_clock() + elapsed())) & 0xFFFF
        space:write_u8(0x4C6E, chosen_phase >> 8)
        space:write_u8(0x4C6F, chosen_phase & 0xFF)
        space:write_u8(0x4C71, 1)
        print(string.format("MC-10 beam calibration: phase=$%04X", chosen_phase))
    elseif chosen_phase and word(0x4C79) == chosen_phase and space:read_u8(0x4C71) == 0 then
        ready = true
        if space:read_u8(0x4C70) == 1 then demo_frames = demo_frames + 1 end
    end
    -- Count sustained play with several alien rows in the lower half.
    if game_passed and space:read_u8(0x00F1) >= 0x20 then
        deep_fields = deep_fields + 1
        if deep_fields >= 60 then machine:exit() end
    end
end

beam_frame_subscription = emu.add_machine_frame_notifier(beam_frame)

beam_marker_tap = space:install_write_tap(0x0003, 0x0003, "beam_marker", function(_, data)
    local marker = data & 1
    if ready and space:read_u8(transition_address) == 0 then
        marker_count = marker_count + 1
        if marker == last_marker then repeated_markers = repeated_markers + 1 end
        local anchor_error = signed_field(screen_clock() - elapsed() - vblank_start)
        marker_error = math.max(marker_error, math.abs(anchor_error))
    end
    last_marker = marker
end)

beam_zone_tap = space:install_write_tap(zone_address, zone_address, "beam_zone", function(_, data)
    if ready and data <= 2 then
        starts[data] = elapsed()
    end
end)

beam_dispatch_tap = space:install_write_tap(0x4C78, 0x4C78, "beam_dispatch", function()
    local pc = (cpu.state["PC"] or cpu.state["CURPC"]).value
    if ready and space:read_u8(transition_address) == 0 and space:read_u8(0x00E7) == 0
        and pc >= 0x503F and pc <= 0x5088 and elapsed() >= 1280 then
        late_fields = late_fields + 1
    end
end)

beam_vram_tap = space:install_write_tap(0x4000, 0x4BFF, "beam_vram", function(offset)
    if not ready then return end
    local row = (offset - 0x4000) >> 5
    local beam = screen_clock() // 57
    local active = beam >= active_top and beam < active_end
    local same_row = active and ((beam - active_top) >> 1) == row
    if space:read_u8(transition_address) ~= 0 then
        transition_writes = transition_writes + 1
        if same_row then transition_collisions = transition_collisions + 1 end
        return
    end
    writes = writes + 1
    if space:read_u8(0x4C70) == 1 then demo_writes = demo_writes + 1 end
    if same_row then collisions = collisions + 1 end
    local zone = space:read_u8(zone_address)
    if zone == 0 then lower_rows = lower_rows + 1
    elseif zone == 1 then upper_rows = upper_rows + 1
    elseif zone == 2 then mixed_rows = mixed_rows + 1 end
    local wrong_zone = (zone == 0 and (row < 48 or (active and beam >= 121))) or
        (zone == 1 and (row >= 48 or (active and beam < 121))) or
        (zone == 2 and active) or zone > 2
    if wrong_zone then
        outside = outside + 1
        if outside <= 5 then
            print(string.format("MC-10 beam unsafe: VRAM=$%04X row=%d vpos=%d zone=%d t=%d",
                offset, row, beam, zone, elapsed()))
        end
    end
    local tick = elapsed()
    if zone <= 2 then
        durations[zone] = math.max(durations[zone] or 0, tick - (starts[zone] or tick))
        first_write[zone] = math.min(first_write[zone] or tick, tick)
        last_write[zone] = math.max(last_write[zone] or 0, tick)
    end
end)

beam_stop_subscription = emu.add_machine_stop_notifier(function()
    print(string.format("MC-10 beam markers: %d fields, %d repeated levels, anchor error <= %d E-clocks",
        marker_count, repeated_markers, marker_error))
    for zone = 0, 2 do
        print(string.format("MC-10 beam zone %d: entry-to-last <= %d E-clocks, writes t=%d..%d",
            zone, durations[zone] or 0, first_write[zone] or 0, last_write[zone] or 0))
    end
    print(string.format("MC-10 beam writes: %d (%d lower, %d upper, %d mixed), %d beam-row collisions, %d outside zone",
        writes, lower_rows, upper_rows, mixed_rows, collisions, outside))
    print(string.format("MC-10 beam workload: %d CAL writes over %d demo fields, %d descended fields, %d late dispatches",
        demo_writes, demo_frames, deep_fields, late_fields))
    print(string.format("MC-10 whole-screen transitions: %d writes, %d beam-row collisions",
        transition_writes, transition_collisions))
    local pass = marker_count >= 100 and marker_error <= 114 and repeated_markers == 0
        and lower_rows > 0 and upper_rows > 0 and mixed_rows > 0
        and demo_writes > 0 and deep_fields >= 60 and late_fields == 0
        and collisions == 0 and outside == 0 and transition_writes > 0 and transition_collisions == 0
    print("MC-10 beam regression: " .. (pass and "PASS" or "FAIL"))
end)

local source = debug.getinfo(1, "S").source:sub(2)
local harness = assert(loadfile((source:gsub("[^/\\]+$", "mame-game-regression.lua")), "t", _ENV))
harness(function() return demo_frames >= 120 end, function()
    -- Position the fresh formation for a normal edge descent into the lower
    -- half. An unattended full wave can lose a life before reaching it.
    space:write_u8(0x00F0, 20)
    space:write_u8(0x00F1, 25)
    space:write_u8(0x00F2, 1)
    space:write_u8(0x00F3, space:read_u8(0x4CB6) - 1)
    game_passed = true
end)
