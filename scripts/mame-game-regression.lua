-- MAME 0.289 regression harness for the MC-10 Space Invaders target.
--
-- The cassette image is mounted by MAME before this script starts. The script
-- enters the MC-10 machine-code loader, waits for the complete Space Invaders
-- image, executes it, verifies the first rendered game screen, exercises
-- keyboard movement, firing, and an alien collision, and checks the alien-shot
-- player-hit, life-loss, formation-descent, shield-clearing, visible game-over,
-- and Space-restart paths.
--
-- Run with:
--   mame.exe mc10 -ramsize 20K -cass build/space-invaders.c10 \
--     -autoboot_delay 2 \
--     -autoboot_script scripts/mame-game-regression.lua \
--     -snapshot_directory build/mame-snapshots -seconds_to_run 150

local machine = manager.machine
local cassette = machine.cassettes[":cassette"]
local screen = machine.screens[":screen"]
local keyboard = machine.natkeyboard
local cpu = machine.devices[":maincpu"]
local program_space = cpu and cpu.spaces["program"]

local GAME_FRAME = 0x00E1
local GAME_SCORE_0 = 0x00E2
local GAME_SCORE_1 = 0x00E3
local GAME_SCORE_2 = 0x00E4
local GAME_SCORE_3 = 0x00E5
local GAME_LIVES = 0x00E6
local GAME_OVER = 0x00E7
local GAME_PLAYER_X = 0x00E8
local GAME_BULLET_X = 0x00E9
local GAME_BULLET_Y = 0x00EA
local GAME_BULLET_ACTIVE = 0x00EB
local GAME_ALIEN_SHOT_X = 0x00EC
local GAME_ALIEN_SHOT_Y = 0x00ED
local GAME_ALIEN_SHOT_ACTIVE = 0x00EE
local GAME_ALIEN_SHOT_TICK = 0x00EF
local GAME_INVADER_X = 0x00F0
local GAME_INVADER_Y = 0x00F1
local GAME_INVADER_DIR = 0x00F2
local GAME_INVADER_TICK = 0x00F3
local GAME_ANIM = 0x00F4
local GAME_BONUS_X = 0x00F5
local GAME_BONUS_ACTIVE = 0x00F6
local GAME_SHIELDS_ACTIVE = 0x00FB
local GAME_CAL_MODE = 0x4C70
local GAME_CAL_COMMAND = 0x4C71
local GAME_DEMO_TICK = 0x4C72
local ALIEN_LIVE = 0x4C00
local WORK_TEMP = 0x4C49
local FORMATION_BUSY = 0x4C53

local BEAM_TRANSITION = 0x4CA0
local DRAW_PLAYER_X = 0x4C5B
local DRAW_BONUS_X = 0x4C63
local ALIEN_COUNT = 0x4CB6
local ALIEN_LEFT = 0x4CB7
local ALIEN_RIGHT = 0x4CB8
local PLAYER_START_X = 60

local EXEC_MIN_FRAME = 2400
local EXEC_TIMEOUT_FRAME = 9000
local GAME_TIMEOUT_FRAMES = 600
local GAME_OVER_STABLE_FRAMES = 120
local ACTIVE_WIDTH = 256
local ACTIVE_HEIGHT = 192
local ACTIVE_PIXELS = ACTIVE_WIDTH * ACTIVE_HEIGHT
local SHIELD_LEFT = 2 * 8
local SHIELD_TOP = 2 * 70
local SHIELD_RIGHT = 2 * 24
local SHIELD_BOTTOM = 2 * 77

assert(cassette, "MC-10 cassette device not found")
assert(screen, "MC-10 screen device not found")
assert(keyboard and keyboard.can_post, "MC-10 natural keyboard input is unavailable")
assert(program_space, "MC-10 CPU program address space not found")

keyboard.in_use = true
keyboard:post_coded("CLOADM{ENTER}")
print("MC-10 keyboard: CLOADM{ENTER}")

local frame = 0
local started = false
local exec_sent = false
local deadline = GAME_TIMEOUT_FRAMES
local failed = false
local last_message = nil
local calibration_accept_sent = false
local calibration_ready, on_pass = ...
if type(calibration_ready) ~= "function" then
    calibration_ready = function() return true end
end
local phase = "waiting for initial game screen"
local phase_deadline = GAME_TIMEOUT_FRAMES
local initial_player_x = nil
local live_aliens_at_start = 55
local shield_lit_before = nil
local shields_before_descent = nil
local player_lives_before = nil
local formation_collision_lives_before = nil
local game_over_frame = nil
local game_over_until = nil
local march_steps = {}
local ufo_steps = {}
local saved_live
local edge_phase
local edge_steps = {}

local ports = machine.ioport.ports
local left_key = assert(ports[":pb1"]:field(0x01)) -- A (PA0)
local right_key = assert(ports[":pb4"].fields["D     GOSUB"])
local space_key = assert(ports[":pb7"].fields["SPACE"])

local function press_space(description, next_phase)
    space_key:set_value(1)
    phase = next_phase
    phase_deadline = frame + GAME_TIMEOUT_FRAMES
    print(string.format("MC-10 keyboard: %s at frame %d", description, frame))
end

local function fail(message)
    if failed then
        return
    end
    failed = true
    print("MC-10 game regression: FAIL: " .. message)
    machine:exit()
    error("MC-10 game regression: " .. message)
end

local function read_byte(address)
    return program_space:read_u8(address)
end

local function write_byte(address, value)
    program_space:write_u8(address, value)
end

-- Sample writes in game-field time to detect skipped steps independently
-- of the phase between MAME's frame callback and the game's render loop.
local function field_delta(newer, older)
    return (newer - older) & 0xFF
end

local movement_cases = {
    {label = "press and hold A",                      a = 1, d = 0, dx = -1, fields = 3},
    {label = "release A",                             a = 0, d = 0, dx =  0, fields = 2},
    {label = "press A and D together from neutral",    a = 1, d = 1, dx =  0, fields = 2},
    {label = "release D with A held",                 a = 1, d = 0, dx = -1, fields = 2},
    {label = "press D with A held",                   a = 1, d = 1, dx =  1, fields = 3},
    {label = "release newer D with A held",           a = 1, d = 0, dx = -1, fields = 2},
    {label = "switch to D only",                      a = 0, d = 1, dx =  1, fields = 3},
    {label = "press A with D held",                   a = 1, d = 1, dx = -1, fields = 3},
    {label = "release newer A with D held",           a = 0, d = 1, dx =  1, fields = 2},
    {label = "press A again with D held",             a = 1, d = 1, dx = -1, fields = 2},
    {label = "release both keys",                     a = 0, d = 0, dx =  0, fields = 2},
}
local movement_index, movement_fields, previous_player_x
local waiting_for_matrix_latch

local function set_movement_case()
    local case = movement_cases[movement_index]
    left_key:set_value(case.a)
    right_key:set_value(case.d)
    movement_fields = 0
    waiting_for_matrix_latch = true
end

-- The game increments GAME_FRAME after each input scan and simulation step.
-- MAME latches input ports once per video frame. Test the game's response
-- on the first game field that sees the new matrix state.
game_player_tap = program_space:install_write_tap(GAME_FRAME, GAME_FRAME,
    "player_field_input", function()
        if phase ~= "checking matrix movement" then return end
        local case = movement_cases[movement_index]
        local a = (ports[":pb1"]:read() & 0x01) ~ 0x01
        local d = (ports[":pb4"]:read() & 0x01) ~ 0x01
        local latched = a == case.a and d == case.d
        local expected_dx = case.dx
        if not latched then
            local previous = movement_cases[movement_index - 1]
            if not waiting_for_matrix_latch or a ~= (previous and previous.a or 0)
                or d ~= (previous and previous.d or 0) then
                fail("MAME matrix did not latch both inputs for " .. case.label)
            end
            expected_dx = previous and previous.dx or 0
        end
        waiting_for_matrix_latch = false
        local x = read_byte(GAME_PLAYER_X)
        if x - previous_player_x ~= expected_dx then
            fail(string.format("%s, field %d: expected X=%d, got %d",
                case.label, movement_fields + 1, previous_player_x + expected_dx, x))
        end
        if read_byte(DRAW_PLAYER_X) ~= previous_player_x then
            fail("player display did not render the preceding field's position")
        end
        previous_player_x = x
        if not latched then return end
        movement_fields = movement_fields + 1
        if movement_fields < case.fields then return end
        print("MC-10 game matrix input: PASS " .. case.label)
        movement_index = movement_index + 1
        if movement_cases[movement_index] then
            set_movement_case()
        else
            left_key:clear_value()
            right_key:clear_value()
            print("MC-10 game player pixel cadence: PASS 1 pixel per field left and right")
            phase = "waiting for collision alignment"
            phase_deadline = frame + GAME_TIMEOUT_FRAMES
        end
    end)

game_march_tap = program_space:install_write_tap(FORMATION_BUSY, FORMATION_BUSY,
    "march_pixel_steps", function(_, data)
        if data ~= 1 or not initial_player_x then return end
        if read_byte(FORMATION_BUSY) ~= 0 then fail("march started before its previous rows finished") end
        local steps = edge_phase and edge_steps or march_steps
        steps[#steps + 1] = {
            field = read_byte(GAME_FRAME), count = read_byte(ALIEN_COUNT),
            x = read_byte(GAME_INVADER_X), anim = read_byte(GAME_ANIM),
            dir = read_byte(GAME_INVADER_DIR), y = read_byte(GAME_INVADER_Y),
        }
    end)

game_ufo_tap = program_space:install_write_tap(DRAW_BONUS_X, DRAW_BONUS_X,
    "ufo_pixel_steps", function(_, data)
        if data == read_byte(DRAW_BONUS_X) then return end
        if initial_player_x and not edge_phase and read_byte(GAME_BONUS_ACTIVE) == 1 then
            ufo_steps[#ufo_steps + 1] = {x = data, field = read_byte(GAME_FRAME)}
        end
    end)

local function verify_cadences()
    local full, after_kill
    for index = 2, #march_steps do
        local previous, step = march_steps[index - 1], march_steps[index]
        local interval = field_delta(step.field, previous.field)
        assert(step.x - previous.x == 1 and step.anim ~= previous.anim,
            "opening march did not translate one pixel and alternate its animation")
        if previous.count == 55 and step.count == 55 then full = interval end
        if step.count == 54 then after_kill = interval end
    end
    if not full or not after_kill or #ufo_steps < 5
        or read_byte(DRAW_BONUS_X) ~= read_byte(GAME_BONUS_X) then return false end
    assert(full == 55 and after_kill == 54, "expected swarm intervals of 55 then 54 fields")
    print(string.format("MC-10 game swarm cadence: PASS fields=%d->%d aliens=55->54", full, after_kill))
    local direction = ufo_steps[2].x - ufo_steps[1].x
    assert(math.abs(direction) == 1, "UFO did not move one pixel")
    for index = 2, #ufo_steps do
        local previous, step = ufo_steps[index - 1], ufo_steps[index]
        assert(step.x - previous.x == direction and field_delta(step.field, previous.field) == 4,
            "UFO did not move one pixel every four fields")
    end
    local error_message = screen:snapshot("mame-game-ufo.png")
    if error_message then fail("UFO snapshot failed: " .. tostring(error_message)) end
    print(string.format("MC-10 game UFO cadence: PASS %d steps, 1 pixel per 4 fields", #ufo_steps))
    return true
end

local function trace_state(label)
    local pc_entry = cpu.state["PC"] or cpu.state["CURPC"] or cpu.state["rPC"]
    local pc = pc_entry and pc_entry.value or -1
    local b_entry = cpu.state["B"]
    local b = b_entry and b_entry.value or -1
    print(string.format(
        "MC-10 game trace: %s frame=%d pc=%04X b=%02X temp=%02X state=%02X/%02X/%02X/%02X/%02X/%02X/%02X/%02X/%02X/%02X/%02X/%02X",
        label,
        frame,
        pc,
        b,
        read_byte(WORK_TEMP),
        read_byte(GAME_FRAME),
        read_byte(GAME_SCORE_0),
        read_byte(GAME_SCORE_1),
        read_byte(GAME_SCORE_2),
        read_byte(GAME_SCORE_3),
        read_byte(GAME_LIVES),
        read_byte(GAME_PLAYER_X),
        read_byte(GAME_BULLET_ACTIVE),
        read_byte(GAME_ALIEN_SHOT_ACTIVE),
        read_byte(GAME_INVADER_X),
        read_byte(GAME_INVADER_Y),
        read_byte(GAME_SHIELDS_ACTIVE)))
end

local function cpu_pc()
    local pc_entry = cpu.state["PC"] or cpu.state["CURPC"] or cpu.state["rPC"]
    return pc_entry and pc_entry.value or -1
end

local function game_main_loop_active()
    local pc = cpu_pc()
    return read_byte(GAME_CAL_MODE) == 0 and pc >= 0x5000 and pc <= 0x5100
end

local function rgb_from_pixel(value)
    if value <= 0xFF and screen.palette then
        value = screen.palette:pen_color(value)
    end
    local red = math.floor(value / 0x10000) % 0x100
    local green = math.floor(value / 0x100) % 0x100
    local blue = value % 0x100
    return red, green, blue
end

local function color_class(value)
    local red, green, blue = rgb_from_pixel(value)
    if blue >= red + 30 and blue >= green + 30 then
        return "blue"
    end
    if red >= 60 and green >= 60 and red >= blue + 30 and green >= blue + 30 then
        return "yellow"
    end
    if green >= red + 20 and green >= blue + 20 then
        return "green"
    end
    if red >= green + 20 and red >= blue + 20 then
        return "red"
    end
    return "other"
end

local function analyze_pixels()
    local pixels, width, height = screen:pixels()
    assert(type(pixels) == "string", "screen:pixels() did not return a pixel buffer")
    assert(width and height and width > 0 and height > 0, "screen dimensions are invalid")

    local counts = { blue = 0, green = 0, red = 0, yellow = 0, other = 0 }
    local boxes = { blue = nil, green = nil, red = nil, yellow = nil }

    for y = 0, height - 1 do
        for x = 0, width - 1 do
            local kind = color_class(screen:pixel(x, y))
            counts[kind] = counts[kind] + 1
            if boxes[kind] then
                local box = boxes[kind]
                if x < box.left then box.left = x end
                if y < box.top then box.top = y end
                if x + 1 > box.right then box.right = x + 1 end
                if y + 1 > box.bottom then box.bottom = y + 1 end
            elseif kind ~= "other" then
                boxes[kind] = { left = x, top = y, right = x + 1, bottom = y + 1 }
            end
        end
    end

    return {
        pixels = pixels,
        width = width,
        height = height,
        total = width * height,
        counts = counts,
        boxes = boxes,
    }
end

local function format_bbox(box)
    if not box then
        return "none"
    end
    return string.format("%d,%d-%d,%d", box.left, box.top, box.right, box.bottom)
end

local function count_region(metrics, kind, left, top, right, bottom)
    local box = metrics.boxes.blue
    local count = 0
    for y = math.max(0, top), math.min(ACTIVE_HEIGHT, bottom) - 1 do
        for x = math.max(0, left), math.min(ACTIVE_WIDTH, right) - 1 do
            local actual = color_class(screen:pixel(box.left + x, box.top + y))
            if actual == kind then
                count = count + 1
            end
        end
    end
    return count
end

local function print_metrics(metrics, rows, shields, player, score, lives, hud)
    print(string.format(
        "MC-10 game pixels: size=%dx%d blue=%d green=%d red=%d yellow=%d other=%d blue-box=%s green-box=%s red-box=%s yellow-box=%s",
        metrics.width,
        metrics.height,
        metrics.counts.blue,
        metrics.counts.green,
        metrics.counts.red,
        metrics.counts.yellow,
        metrics.counts.other,
        format_bbox(metrics.boxes.blue),
        format_bbox(metrics.boxes.green),
        format_bbox(metrics.boxes.red),
        format_bbox(metrics.boxes.yellow)))
    print(string.format(
        "MC-10 game regions: alien-rows=%d/%d/%d/%d/%d shields=%d player=%d score=%d lives=%d hud=%d",
        rows[1], rows[2], rows[3], rows[4], rows[5], shields, player, score, lives, hud))
end

local function game_state_ready()
    local state = {
        frame = read_byte(GAME_FRAME),
        score0 = read_byte(GAME_SCORE_0),
        score1 = read_byte(GAME_SCORE_1),
        score2 = read_byte(GAME_SCORE_2),
        score3 = read_byte(GAME_SCORE_3),
        lives = read_byte(GAME_LIVES),
        player_x = read_byte(GAME_PLAYER_X),
        bullet_active = read_byte(GAME_BULLET_ACTIVE),
        alien_shot_active = read_byte(GAME_ALIEN_SHOT_ACTIVE),
        invader_x = read_byte(GAME_INVADER_X),
        invader_y = read_byte(GAME_INVADER_Y),
        bonus_active = read_byte(GAME_BONUS_ACTIVE),
        shields_active = read_byte(GAME_SHIELDS_ACTIVE),
    }

    if state.score0 ~= 0 or state.score1 ~= 0 or state.score2 ~= 0 or state.score3 ~= 0 then
        return nil, string.format(
            "initial score is not zero: %02X%02X%02X%02X",
            state.score0,
            state.score1,
            state.score2,
            state.score3)
    end
    if state.lives ~= 3 then
        return nil, string.format("initial lives expected 3, got %d", state.lives)
    end
    if state.player_x ~= PLAYER_START_X then
        return nil, string.format("initial player X expected 60, got %d", state.player_x)
    end
    if read_byte(ALIEN_COUNT) ~= 55 then
        return nil, "initial alien count is not 55"
    end
    if state.invader_x < 0x08 or state.invader_x > 0x20 or state.invader_y ~= 0x04 then
        return nil, string.format(
            "initial formation position is outside the opening band: got %02X/%02X",
            state.invader_x,
            state.invader_y)
    end
    if state.bonus_active ~= 0 or state.shields_active ~= 1 then
        return nil, "initial bonus or shield state is incorrect"
    end

    for offset = 0, 54 do
        if read_byte(ALIEN_LIVE + offset) ~= 1 then
            return nil, string.format("alien live table entry %d is not initialized", offset)
        end
    end
    return state
end

local function count_live_aliens()
    local count = 0
    for offset = 0, 54 do
        if read_byte(ALIEN_LIVE + offset) ~= 0 then
            count = count + 1
        end
    end
    return count
end

local function score_is_nonzero()
    return read_byte(GAME_SCORE_0) ~= 0
        or read_byte(GAME_SCORE_1) ~= 0
        or read_byte(GAME_SCORE_2) ~= 0
        or read_byte(GAME_SCORE_3) ~= 0
end

local function shield_lit_count(metrics, left, right)
    return count_region(metrics, "yellow", left, SHIELD_TOP, right, SHIELD_BOTTOM)
        + count_region(metrics, "green", left, SHIELD_TOP, right, SHIELD_BOTTOM)
end

local function all_shield_lit_count(metrics)
    return shield_lit_count(metrics, 0, ACTIVE_WIDTH)
end

local function player_lit_count(metrics)
    return count_region(metrics, "green", 0, 2 * 82, ACTIVE_WIDTH, 2 * 87)
        + count_region(metrics, "yellow", 0, 2 * 82, ACTIVE_WIDTH, 2 * 87)
        + count_region(metrics, "red", 0, 2 * 82, ACTIVE_WIDTH, 2 * 87)
end

local function verify_initial_screen()
    local state, state_error = game_state_ready()
    if not state then
        return nil, state_error
    end

    local metrics = analyze_pixels()
    local blue_box = metrics.boxes.blue
    if not blue_box then
        return nil, "no blue CG3 background was rendered"
    end
    if blue_box.right - blue_box.left ~= ACTIVE_WIDTH
        or blue_box.bottom - blue_box.top ~= ACTIVE_HEIGHT then
        return nil, string.format(
            "blue CG3 surface has unexpected size %dx%d",
            blue_box.right - blue_box.left,
            blue_box.bottom - blue_box.top)
    end
    -- The opening formation, shields, player, and HUD occupy roughly 17% of
    -- the active surface, so the blue background threshold leaves room for
    -- the intended playfield contents.
    if metrics.counts.blue < ACTIVE_PIXELS * 0.70 then
        return nil, string.format("blue CG3 background is too small: %d pixels", metrics.counts.blue)
    end

    -- Source coordinates are doubled in the 256x192 MAME capture. The five
    -- formation rows start at logical Y=4 and are seven logical pixels apart.
    local expected = { "red", "green", "green", "yellow", "yellow" }
    local secondary = { "yellow", "yellow", "yellow", "red", "red" }
    local rows = {}
    for index = 1, 5 do
        local top = 2 * (4 + (index - 1) * 7)
        rows[index] = count_region(metrics, expected[index], 0, top, ACTIVE_WIDTH, top + 10)
        if rows[index] < 40 then
            return nil, string.format(
                "formation row %d lacks %s pixels: %d",
                index,
                expected[index],
                rows[index])
        end
        if count_region(metrics, secondary[index], 0, top, ACTIVE_WIDTH, top + 10) < 40 then
            return nil, string.format("formation row %d lacks %s pixels", index, secondary[index])
        end
    end

    local shields = all_shield_lit_count(metrics)
    if shields ~= 4 * 90 * 4 then
        return nil, string.format("expected 360 lit logical shield pixels, got %d", shields // 4)
    end

    local player = player_lit_count(metrics)
    if player ~= 24 * 4 then
        return nil, string.format("expected 24 lit logical player pixels, got %d", player // 4)
    end
    local ground = count_region(metrics, "green", 0, 2 * 88, ACTIVE_WIDTH, 2 * 89)
    if ground ~= ACTIVE_WIDTH * 2 then
        return nil, string.format("ground line is incomplete: %d green pixels", ground)
    end

    local score = count_region(metrics, "yellow", 0, 2 * 89, 2 * 40, ACTIVE_HEIGHT)
    if score < 10 then
        return nil, string.format("score is missing from the lower-left HUD: %d yellow pixels", score)
    end

    local lives = count_region(metrics, "yellow", 2 * 80, 2 * 89, ACTIVE_WIDTH, ACTIVE_HEIGHT)
    if lives < 10 then
        return nil, string.format("life icons are missing from the lower-right HUD: %d yellow pixels", lives)
    end

    local hud = score + lives
    if hud < 30 then
        return nil, string.format("score/lives HUD is missing: %d yellow pixels", hud)
    end

    print_metrics(metrics, rows, shields, player, score, lives, hud)
    local error_message = screen:snapshot("mame-game-initial.png")
    if error_message then
        fail("game snapshot failed: " .. tostring(error_message))
    end
    print(string.format(
        "MC-10 game state: frame=%02X score=0000 lives=%d player-x=%02X formation=%02X/%02X",
        state.frame,
        state.lives,
        state.player_x,
        state.invader_x,
        state.invader_y))
    print("MC-10 game initial screen: PASS")
    return true
end

local function seed_laser(x, y)
    write_byte(GAME_BULLET_X, x)
    write_byte(GAME_BULLET_Y, y)
    write_byte(GAME_BULLET_ACTIVE, 1)
end

local function verify_swarm_edges()
    local x = read_byte(GAME_INVADER_X)
    local y = read_byte(GAME_INVADER_Y)
    local dir = read_byte(GAME_INVADER_DIR)
    local busy = read_byte(FORMATION_BUSY) ~= 0
    if edge_phase == "full left" and x == 0 and not busy then
        assert(dir == 0 and y == 4, "full formation reversed before reaching x=0")
        write_byte(GAME_INVADER_TICK, read_byte(ALIEN_COUNT) - 1)
        edge_phase = "full left reversal"
    elseif edge_phase == "full left reversal" and dir == 1 and not busy then
        assert(x == 0 and y == 11, "full formation did not descend at x=0")
        for offset = 0, 54 do write_byte(ALIEN_LIVE + offset, 0) end
        for _, offset in ipairs({44, 45, 53, 54}) do write_byte(ALIEN_LIVE + offset, 1) end
        write_byte(ALIEN_COUNT, 4)
        write_byte(GAME_INVADER_TICK, 0)
        seed_laser(3, y + 31)
        edge_phase = "kill left"
    elseif edge_phase == "kill left" and read_byte(ALIEN_COUNT) == 3 then
        assert(read_byte(ALIEN_LEFT) == 10, "left live edge did not update after a kill")
        seed_laser(103, y + 31)
        edge_phase = "kill right"
    elseif edge_phase == "kill right" and read_byte(ALIEN_COUNT) == 2 and not busy then
        assert(read_byte(ALIEN_RIGHT) == 90, "right live edge did not update after a kill")
        write_byte(GAME_INVADER_X, (-9) & 0xFF)
        write_byte(GAME_INVADER_DIR, 0)
        write_byte(GAME_INVADER_TICK, 5)
        edge_steps = {}
        edge_phase = "sparse left"
    elseif edge_phase == "sparse left" and #edge_steps >= 2 and not busy then
        local arrival, reversal = edge_steps[1], edge_steps[2]
        assert(arrival.x == ((-10) & 0xFF) and arrival.dir == 0 and arrival.y == 11,
            "sparse formation reversed before its live alien reached x=0")
        assert(reversal.x == arrival.x and reversal.dir == 1 and y == 18,
            "sparse formation did not descend at its live left edge")
        assert(field_delta(reversal.field, arrival.field) == 6, "fast swarm interval was not six fields")
        print("MC-10 game fast swarm: PASS 6 fields between steps with 2 aliens")
        local top = 2 * (y + 28 + 2)
        assert(count_region(analyze_pixels(), "yellow", 0, top, 2, top + 2) == 4,
            "the leftmost live sprite did not render at pixel 0")
        local error_message = screen:snapshot("mame-game-live-left.png")
        if error_message then fail("live-left snapshot failed: " .. tostring(error_message)) end
        write_byte(GAME_INVADER_X, 29)
        write_byte(GAME_INVADER_TICK, 5)
        edge_steps = {}
        edge_phase = "sparse right"
    elseif edge_phase == "sparse right" and #edge_steps >= 2 and not busy then
        local arrival, reversal = edge_steps[1], edge_steps[2]
        assert(arrival.x == 30 and arrival.dir == 1 and arrival.y == 18,
            "sparse formation reversed before its live alien reached x=120")
        assert(reversal.x == arrival.x and reversal.dir == 0 and y == 25,
            "sparse formation did not descend at its live right edge")
        local top = 2 * (y + 28 + 2)
        assert(count_region(analyze_pixels(), "yellow", 254, top, 256, top + 2) == 4,
            "the rightmost live sprite did not render at pixel 127")
        local error_message = screen:snapshot("mame-game-live-right.png")
        if error_message then fail("live-right snapshot failed: " .. tostring(error_message)) end
        print("MC-10 game swarm edges: PASS full left=0, sparse left=0 (-10+10), sparse right=120 (30+90)")
        for offset = 0, 54 do write_byte(ALIEN_LIVE + offset, saved_live[offset]) end
        write_byte(ALIEN_COUNT, count_live_aliens())
        write_byte(ALIEN_LEFT, 0)
        write_byte(ALIEN_RIGHT, 100)
        write_byte(GAME_INVADER_X, 0x14)
        write_byte(GAME_INVADER_Y, 0x19)
        write_byte(GAME_INVADER_DIR, 1)
        write_byte(GAME_INVADER_TICK, read_byte(ALIEN_COUNT) - 1)
        print("MC-10 game fixture: formation seeded at X=14 Y=19 facing right")
        phase = "waiting for formation descent"
        phase_deadline = frame + GAME_TIMEOUT_FRAMES
    end
    return true
end

local function verify_game_input()
    local player_x = read_byte(GAME_PLAYER_X)

    if phase == "waiting for initial game screen" then
        local ok, message = verify_initial_screen()
        if not ok then
            return nil, message
        end
        initial_player_x = player_x
        previous_player_x = player_x
        movement_index = 1
        phase = "checking matrix movement"
        phase_deadline = frame + GAME_TIMEOUT_FRAMES
        set_movement_case()
        return true
    end

    if phase == "checking matrix movement" then return true end

    if phase == "waiting for collision alignment" then
        -- Wait for two full-population steps before firing down the central gap.
        if #march_steps >= 2 then
            write_byte(GAME_PLAYER_X, 61)
            phase = "waiting for cannon position"
        end
        return true
    end

    if phase == "waiting for cannon position" then
        if read_byte(DRAW_PLAYER_X) == player_x then
            print(string.format("MC-10 game input: COLLISION ALIGN PASS player-x=%02X", player_x))
            live_aliens_at_start = count_live_aliens()
            press_space("SPACE (fire)", "waiting for bullet launch")
        end
        return true
    end

    if phase == "waiting for bullet launch" then
        if read_byte(GAME_BULLET_ACTIVE) ~= 0 then
            space_key:clear_value()
            local bullet_x = read_byte(GAME_BULLET_X)
            local bullet_y = read_byte(GAME_BULLET_Y)
            if bullet_x ~= player_x + 3 then
                return nil, string.format(
                    "Space launched a bullet at unexpected X: player=%02X bullet=%02X",
                    player_x,
                    bullet_x)
            end
            if bullet_y == 0 or bullet_y > 0x4D then
                return nil, string.format("Space launched a bullet at unexpected Y: %02X", bullet_y)
            end
            -- Game state can advance before MAME finishes the corresponding
            -- scanlines. Capture only once the five-pixel bullet is visible.
            local metrics = analyze_pixels()
            local x = 2 * bullet_x
            local visible = false
            for y = bullet_y, math.min(bullet_y + 2, 77) do
                local top = 2 * y
                if count_region(metrics, "yellow", x, top, x + 2, top + 6) == 12
                    and count_region(metrics, "green", x, top + 6, x + 2, top + 10) == 8 then
                    visible = true
                    break
                end
            end
            if not visible then
                return nil, "the active bullet's five-pixel sprite has not rendered"
            end
            local error_message = screen:snapshot("mame-game-fired.png")
            if error_message then
                fail("firing snapshot failed: " .. tostring(error_message))
            end
            print(string.format(
                "MC-10 game input: FIRE PASS bullet=%02X/%02X",
                bullet_x,
                bullet_y))
            phase = "waiting for alien collision"
            phase_deadline = frame + GAME_TIMEOUT_FRAMES
            return true
        end
        return nil, "Space did not launch an active bullet"
    end

    if phase == "waiting for alien collision" then
        local live_aliens = count_live_aliens()
        if live_aliens < live_aliens_at_start and score_is_nonzero() then
            assert(read_byte(ALIEN_COUNT) == live_aliens, "alien count did not track the kill")
            local metrics = analyze_pixels()
            local error_message = screen:snapshot("mame-game-collision.png")
            if error_message then
                fail("collision snapshot failed: " .. tostring(error_message))
            end
            print(string.format(
                "MC-10 game collision: PASS live-aliens=%d->%d bullet-active=%d score=%02X%02X%02X%02X",
                live_aliens_at_start,
                live_aliens,
                read_byte(GAME_BULLET_ACTIVE),
                read_byte(GAME_SCORE_0),
                read_byte(GAME_SCORE_1),
                read_byte(GAME_SCORE_2),
                read_byte(GAME_SCORE_3)))
            print(string.format(
                "MC-10 game collision pixels: size=%dx%d blue=%d green=%d red=%d yellow=%d other=%d",
                metrics.width,
                metrics.height,
                metrics.counts.blue,
                metrics.counts.green,
                metrics.counts.red,
                metrics.counts.yellow,
                metrics.counts.other))
            phase = "waiting for movement cadences"
            phase_deadline = frame + GAME_TIMEOUT_FRAMES
            return true
        end
        return nil, string.format(
            "keyboard-fired bullet did not collide with an alien: live=%d/%d score=%02X%02X%02X%02X",
            live_aliens,
            live_aliens_at_start,
            read_byte(GAME_SCORE_0),
            read_byte(GAME_SCORE_1),
            read_byte(GAME_SCORE_2),
            read_byte(GAME_SCORE_3))
    end

    if phase == "waiting for movement cadences" then
        if verify_cadences() then
            edge_phase = "pending"
            phase = "waiting for natural alien shot"
            phase_deadline = frame + GAME_TIMEOUT_FRAMES
        end
        return true
    end

    if phase == "waiting for natural alien shot" then
        if read_byte(GAME_ALIEN_SHOT_ACTIVE) ~= 0 then
            local shot_x = read_byte(GAME_ALIEN_SHOT_X)
            local shot_y = read_byte(GAME_ALIEN_SHOT_Y)
            if shot_x > 0x1F then
                return nil, string.format("alien shot X is outside the playfield: %02X", shot_x)
            end
            if shot_y < 0x20 or shot_y > 0x53 then
                return nil, string.format("alien shot Y is outside the descent path: %02X", shot_y)
            end
            local error_message = screen:snapshot("mame-game-alien-shot.png")
            if error_message then
                fail("alien-shot snapshot failed: " .. tostring(error_message))
            end
            print(string.format(
                "MC-10 game input: ALIEN SHOT PASS shot=%02X/%02X tick=%02X",
                shot_x,
                shot_y,
                read_byte(GAME_ALIEN_SHOT_TICK)))

            local metrics = analyze_pixels()
            shield_lit_before = shield_lit_count(metrics, SHIELD_LEFT, SHIELD_RIGHT)
            if read_byte(GAME_SHIELDS_ACTIVE) == 0 then
                return nil, "shields became inactive before the shield-damage fixture"
            end
            if shield_lit_before < 20 then
                return nil, string.format(
                    "first shield has insufficient lit pixels before damage: %d",
                    shield_lit_before)
            end

            -- Keep the natural activation check above, then place the active
            -- projectile one update above a known lit pixel in the first
            -- shield. This makes shield damage deterministic while the normal
            -- game_alien_shot_update routine performs the collision.
            program_space:write_u8(GAME_ALIEN_SHOT_X, 0x04)
            program_space:write_u8(GAME_ALIEN_SHOT_Y, 0x41)
            program_space:write_u8(GAME_ALIEN_SHOT_TICK, 0x01)
            program_space:write_u8(GAME_ALIEN_SHOT_ACTIVE, 0x01)
            print("MC-10 game fixture: alien shot seeded at shield X=04 Y=41 TICK=01")
            phase = "waiting for shield damage"
            phase_deadline = frame + GAME_TIMEOUT_FRAMES
            return true
        end
        return nil, "alien shot did not become active"
    end

    if phase == "waiting for shield damage" then
        if read_byte(GAME_ALIEN_SHOT_ACTIVE) == 0 then
            local metrics = analyze_pixels()
            local shield_lit_after = shield_lit_count(metrics, SHIELD_LEFT, SHIELD_RIGHT)
            if shield_lit_after >= shield_lit_before then
                return nil, string.format(
                    "alien shot ended without reducing first-shield lit pixels: %d->%d",
                    shield_lit_before,
                    shield_lit_after)
            end
            local error_message = screen:snapshot("mame-game-shield-damage.png")
            if error_message then
                fail("shield-damage snapshot failed: " .. tostring(error_message))
            end
            print(string.format(
                "MC-10 game shield damage: PASS lit=%d->%d shot-active=%d",
                shield_lit_before,
                shield_lit_after,
                read_byte(GAME_ALIEN_SHOT_ACTIVE)))
            -- Seed the normal alien-shot collision one pixel-coordinate step
            -- above the player. The next game update must spend one life and
            -- reset the active formation and player state.
            player_lives_before = read_byte(GAME_LIVES)
            write_byte(GAME_ALIEN_SHOT_X, (player_x + 3) // 4)
            write_byte(GAME_ALIEN_SHOT_Y, 0x4D)
            write_byte(GAME_ALIEN_SHOT_TICK, 0x01)
            write_byte(GAME_ALIEN_SHOT_ACTIVE, 0x01)
            print(string.format("MC-10 game fixture: alien shot seeded at player X=%02X Y=4D TICK=01", player_x))
            phase = "waiting for player damage"
            phase_deadline = frame + GAME_TIMEOUT_FRAMES
            return true
        end
        return nil, string.format(
            "seeded alien shot has not reached the shield: y=%02X active=%d",
            read_byte(GAME_ALIEN_SHOT_Y),
            read_byte(GAME_ALIEN_SHOT_ACTIVE))
    end

    if phase == "waiting for player damage" then
        if player_lives_before == 3
            and read_byte(GAME_LIVES) == player_lives_before - 1
            and read_byte(GAME_ALIEN_SHOT_ACTIVE) == 0
            and read_byte(GAME_PLAYER_X) == PLAYER_START_X
            and read_byte(GAME_INVADER_X) == 0x08
            and read_byte(GAME_INVADER_Y) == 0x04 then
            local error_message = screen:snapshot("mame-game-player-hit.png")
            if error_message then
                fail("player-hit snapshot failed: " .. tostring(error_message))
            end
            print("MC-10 game player damage: PASS lives=3->2 player/formation reset")
            local metrics = analyze_pixels()
            shields_before_descent = all_shield_lit_count(metrics)
            if read_byte(GAME_SHIELDS_ACTIVE) == 0 or shields_before_descent < 20 then
                return nil, string.format(
                    "shields are not available before descent: active=%d lit=%d",
                    read_byte(GAME_SHIELDS_ACTIVE),
                    shields_before_descent)
            end

            saved_live = {}
            for offset = 0, 54 do saved_live[offset] = read_byte(ALIEN_LIVE + offset) end
            write_byte(GAME_INVADER_X, 1)
            write_byte(GAME_INVADER_DIR, 0)
            write_byte(GAME_INVADER_TICK, read_byte(ALIEN_COUNT) - 1)
            phase = "checking swarm edges"
            edge_phase = "full left"
            phase_deadline = frame + GAME_TIMEOUT_FRAMES
            return true
        end
        return nil, string.format(
            "alien shot did not damage the player: lives=%d shot-active=%d player=%02X formation=%02X/%02X",
            read_byte(GAME_LIVES),
            read_byte(GAME_ALIEN_SHOT_ACTIVE),
            read_byte(GAME_PLAYER_X),
            read_byte(GAME_INVADER_X),
            read_byte(GAME_INVADER_Y))
    end

    if phase == "checking swarm edges" then return verify_swarm_edges() end

    if phase == "waiting for formation descent" then
        if read_byte(GAME_INVADER_Y) == 0x20
            and read_byte(GAME_INVADER_DIR) == 0
            and read_byte(GAME_SHIELDS_ACTIVE) == 0 then
            local metrics = analyze_pixels()
            local shields_after = all_shield_lit_count(metrics)
            if shields_after >= shields_before_descent then
                return nil, string.format(
                    "formation descended but shield pixels did not clear: %d->%d",
                    shields_before_descent,
                    shields_after)
            end
            if shields_after > 0 then
                return nil, string.format(
                    "formation descent left shield pixels visible: %d",
                    shields_after)
            end
            local error_message = screen:snapshot("mame-game-descent-shield-clear.png")
            if error_message then
                fail("descent snapshot failed: " .. tostring(error_message))
            end
            print("MC-10 game formation descent: PASS y=19->20 dir=01->00")
            print(string.format(
                "MC-10 game shield clear: PASS lit=%d->%d shields-active=1->0",
                shields_before_descent,
                shields_after))
            -- Force the next left-edge descent to reach the player level.
            -- Y=31 plus seven pixels becomes Y=38, which is the
            -- formation/player collision threshold.
            formation_collision_lives_before = read_byte(GAME_LIVES)
            write_byte(GAME_INVADER_X, 0)
            write_byte(GAME_INVADER_Y, 0x31)
            write_byte(GAME_INVADER_DIR, 0x00)
            write_byte(GAME_INVADER_TICK, read_byte(ALIEN_COUNT) - 1)
            write_byte(FORMATION_BUSY, 0x00)
            print("MC-10 game fixture: formation seeded at X=00 Y=31 facing left")
            phase = "waiting for formation player collision"
            phase_deadline = frame + GAME_TIMEOUT_FRAMES
            return true
        end
        return nil, string.format(
            "formation did not descend and clear shields: x=%02X y=%02X dir=%02X tick=%02X active=%d",
            read_byte(GAME_INVADER_X),
            read_byte(GAME_INVADER_Y),
            read_byte(GAME_INVADER_DIR),
            read_byte(GAME_INVADER_TICK),
            read_byte(GAME_SHIELDS_ACTIVE))
    end

    if phase == "waiting for formation player collision" then
        if formation_collision_lives_before == 2
            and read_byte(GAME_LIVES) == formation_collision_lives_before - 1
            and read_byte(GAME_OVER) == 0
            and read_byte(GAME_PLAYER_X) == PLAYER_START_X
            and read_byte(GAME_INVADER_Y) == 0x04 then
            local error_message = screen:snapshot("mame-game-formation-player-collision.png")
            if error_message then
                fail("formation-player-collision snapshot failed: " .. tostring(error_message))
            end
            print(string.format(
                "MC-10 game formation/player collision: PASS lives=2->1 after descent formation-x=%02X",
                read_byte(GAME_INVADER_X)))

            -- Repeat the same collision with the final remaining life. The
            -- normal game_set_game_over path must latch GAME_OVER and stop
            -- simulation updates.
            write_byte(GAME_INVADER_X, 0)
            write_byte(GAME_INVADER_Y, 0x31)
            write_byte(GAME_INVADER_DIR, 0x00)
            write_byte(GAME_INVADER_TICK, read_byte(ALIEN_COUNT) - 1)
            write_byte(FORMATION_BUSY, 0x00)
            print("MC-10 game fixture: final formation collision seeded at X=00 Y=31")
            phase = "waiting for final life loss"
            phase_deadline = frame + GAME_TIMEOUT_FRAMES
            return true
        end
        return nil, string.format(
            "formation/player collision did not spend one life: lives=%d gameover=%d player=%02X formation=%02X/%02X",
            read_byte(GAME_LIVES),
            read_byte(GAME_OVER),
            read_byte(GAME_PLAYER_X),
            read_byte(GAME_INVADER_X),
            read_byte(GAME_INVADER_Y))
    end

    if phase == "waiting for final life loss" then
        if read_byte(GAME_LIVES) == 0
            and read_byte(GAME_OVER) == 1
            and read_byte(GAME_INVADER_X) == 0
            and read_byte(GAME_INVADER_Y) == 0x38
            and read_byte(GAME_INVADER_DIR) == 0x01 then
            game_over_frame = read_byte(GAME_FRAME)
            print(string.format(
                "MC-10 game final-life: PASS lives=1->0 game-over=1 frame=%02X",
                game_over_frame))
            phase = "checking game-over stability"
            game_over_until = frame + GAME_OVER_STABLE_FRAMES
            phase_deadline = game_over_until + GAME_TIMEOUT_FRAMES
            return true
        end
        return nil, string.format(
            "final formation/player collision did not enter game over: lives=%d gameover=%d formation=%02X/%02X dir=%02X",
            read_byte(GAME_LIVES),
            read_byte(GAME_OVER),
            read_byte(GAME_INVADER_X),
            read_byte(GAME_INVADER_Y),
            read_byte(GAME_INVADER_DIR))
    end

    if phase == "checking game-over stability" then
        if read_byte(GAME_LIVES) ~= 0
            or read_byte(GAME_OVER) ~= 1
            or read_byte(GAME_FRAME) ~= game_over_frame then
            return nil, string.format(
                "game-over state changed after final life: lives=%d gameover=%d frame=%02X expected=%02X",
                read_byte(GAME_LIVES),
                read_byte(GAME_OVER),
                read_byte(GAME_FRAME),
                game_over_frame)
        end
        if frame >= game_over_until then
            local metrics = analyze_pixels()
            local title = count_region(metrics, "red", 2 * 18, 2 * 23, 2 * 110, 2 * 35)
            local instruction = count_region(metrics, "yellow", 2 * 8, 2 * 49, 2 * 120, 2 * 57)
            if title < 50 then
                return nil, string.format("visible GAME OVER title is missing: %d red pixels", title)
            end
            if instruction < 20 then
                return nil, string.format(
                    "restart instruction is missing: %d yellow pixels",
                    instruction)
            end
            local error_message = screen:snapshot("mame-game-over.png")
            if error_message then
                fail("game-over snapshot failed: " .. tostring(error_message))
            end
            print(string.format(
                "MC-10 game over screen: PASS title-red=%d instruction-yellow=%d",
                title,
                instruction))
            press_space("SPACE (restart after game over)", "waiting for restart")
            return true
        end
        return true
    end

    if phase == "waiting for restart" then
        local state, state_error = game_state_ready()
        if state and read_byte(GAME_OVER) == 0 then
            space_key:clear_value()
            if state.bullet_active ~= 0 or state.alien_shot_active ~= 0 then
                return nil, "restart restored the game with an active projectile"
            end
            local metrics = analyze_pixels()
            local blue_box = metrics.boxes.blue
            local player = player_lit_count(metrics)
            local shields = all_shield_lit_count(metrics)
            if not blue_box or metrics.counts.blue < ACTIVE_PIXELS * 0.70 then
                return nil, "restart did not restore the blue CG3 playfield"
            end
            if player ~= 24 * 4 or shields ~= 4 * 90 * 4 then
                return nil, string.format(
                    "restart did not restore player/shields: player=%d shields=%d",
                    player,
                    shields)
            end
            local error_message = screen:snapshot("mame-game-restart.png")
            if error_message then
                fail("restart snapshot failed: " .. tostring(error_message))
            end
            print(string.format(
                "MC-10 game restart: PASS lives=%d score=%02X%02X%02X%02X player-x=%02X",
                state.lives,
                state.score0,
                state.score1,
                state.score2,
                state.score3,
                state.player_x))
            print("MC-10 game regression: PASS")
            phase = "complete"
            if on_pass then on_pass() else machine:exit() end
            return true
        end
        return nil, state_error or "restart did not restore the opening game state"
    end

    return nil, "unknown game input phase: " .. phase
end

frame_subscription = emu.add_machine_frame_notifier(function()
    frame = frame + 1

    if not started and frame >= 240 then
        cassette:play()
        started = true
        print(string.format("MC-10 cassette: PLAY at frame %d", frame))
    end

    local tape_at_end = cassette.length > 0 and cassette.position >= cassette.length - 0.25
    if started and not exec_sent and frame >= EXEC_MIN_FRAME
        and (tape_at_end or frame >= EXEC_TIMEOUT_FRAME) then
        trace_state("before-exec")
        cassette:stop()
        keyboard:post_coded("EXEC{ENTER}")
        exec_sent = true
        deadline = frame + GAME_TIMEOUT_FRAMES
        phase = "waiting for initial game screen"
        phase_deadline = deadline
        print(string.format("MC-10 keyboard: EXEC{ENTER} at frame %d", frame))
    end

    if exec_sent and frame % 120 == 0 then
        trace_state("waiting")
    end

    if exec_sent and not calibration_accept_sent and not keyboard.is_posting
        and read_byte(GAME_CAL_MODE) == 1
        and read_byte(GAME_DEMO_TICK) ~= 0 and calibration_ready() then
        keyboard.in_use = false
        write_byte(GAME_CAL_COMMAND, 0x02)
        calibration_accept_sent = true
        print(string.format("MC-10 MAME host command accepts startup calibration at frame %d", frame))
    end

    local game_over_ready = phase == "checking game-over stability"
        and read_byte(BEAM_TRANSITION) == 0
    if exec_sent and phase ~= "complete" and frame <= phase_deadline
        and (game_main_loop_active() or game_over_ready) then
        local called, ok, message = pcall(verify_game_input)
        if not called then fail(ok) end
        if ok then
            last_message = nil
            return
        end
        last_message = message
        if frame == phase_deadline then
            fail(message or (phase .. " timed out"))
        end
    elseif exec_sent and phase ~= "complete" and frame > phase_deadline then
        fail(last_message or (phase .. " timed out"))
    end
end)
