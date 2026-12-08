; Space Invaders for the Tandy MC-10.
;
; CG3 game target. The previous environment and MCX diagnostic is retained in
; src/environment-test.s and is built with the utility target.
;
; CG3 is 128x96, four-color, two bits per pixel, using 3 KiB at $4000-$4BFF.
; $BFFF=$24 selects CG3 with the MC6847 GYBR color set.

        NAM     SPACE-INVADERS-CG3
        CPU     6803
        OUTPUT  HEX

SCREEN          EQU     $4000
VIDEO_MODE      EQU     $BFFF
CG3_GYBR        EQU     $24
SCREEN_BYTES    EQU     $0C00
BACKGROUND_COLOR EQU   $02        ; GYBR blue
BACKGROUND_BYTE  EQU   $AA        ; four blue pixels
SHIP_MAX_X      EQU     120         ; left pixel of an eight-pixel ship
SHIP_WIDTH      EQU     8
PLAYER_BARREL   EQU     3
PLAYER_START_X  EQU     60
BONUS_STEP      EQU     4           ; fields per pixel
MARCH_MIN       EQU     6           ; five staged rows plus one idle field
ALIEN_COLUMNS   EQU     11
ALIEN_ROWS      EQU     5
ALIEN_PITCH     EQU     10
PLAYER_Y        EQU     82
PLAYER_HEIGHT   EQU     5
BONUS_HEIGHT    EQU     4           ; begins at scanline zero
SHOT_HEIGHT     EQU     5
SHIELD_Y        EQU     70
SHIELD_HEIGHT   EQU     7
SHIELD_X        EQU     2           ; byte columns 2, 10, 18, 26
GROUND_Y        EQU     88

; MC6803 timer and keyboard registers.
TIMER_CSR       EQU     $0008
TIMER_COUNTER   EQU     $0009
TIMER_DDR2      EQU     $0001
TIMER_PORT2     EQU     $0003
TIMER_PERIOD    EQU     $3A56       ; 14,934 E clocks at 59.923 Hz
TIMER_PHASE     EQU     $0000       ; signed initial beam offset
PORT1_DDR       EQU     $0000
PORT1           EQU     $0002
KEYBOARD_ROWS   EQU     $BFFF

; Direct-page game state. The stack is kept below the state at $00DF.
GAME_PENDING    EQU     $00E0
GAME_FRAME      EQU     $00E1
GAME_SCORE_0    EQU     $00E2       ; decimal thousands
GAME_SCORE_1    EQU     $00E3       ; decimal hundreds
GAME_SCORE_2    EQU     $00E4       ; decimal tens
GAME_SCORE_3    EQU     $00E5       ; decimal ones
GAME_LIVES      EQU     $00E6
GAME_OVER       EQU     $00E7
GAME_PLAYER_X   EQU     $00E8       ; left pixel, 0..120
GAME_BULLET_X   EQU     $00E9       ; laser pixel, 0..127
GAME_BULLET_Y   EQU     $00EA
GAME_BULLET_ACTIVE EQU  $00EB
GAME_ALIEN_SHOT_X EQU    $00EC
GAME_ALIEN_SHOT_Y EQU    $00ED
GAME_ALIEN_SHOT_ACTIVE EQU $00EE
GAME_ALIEN_SHOT_TICK EQU  $00EF
GAME_INVADER_X  EQU     $00F0       ; column-zero origin, modulo 256
GAME_INVADER_Y  EQU     $00F1       ; top pixel coordinate
GAME_INVADER_DIR EQU     $00F2       ; 1=right, 0=left
GAME_INVADER_TICK EQU   $00F3
GAME_ANIM       EQU     $00F4
GAME_BONUS_X    EQU     $00F5       ; left pixel, 0..120
GAME_BONUS_ACTIVE EQU   $00F6
GAME_BONUS_DIR  EQU     $00F7
GAME_BONUS_TICK EQU     $00F8
GAME_RNG        EQU     $00F9
GAME_FIRE_LATCH EQU     $00FA
GAME_SHIELDS_ACTIVE EQU $00FB
GAME_RENDER_MODE EQU    $00FC       ; 0=erase, 1=draw
GAME_TICK       EQU     $00FD       ; formation redraw pending
GAME_TEMP       EQU     $00FE
GAME_TEMP2      EQU     $00FF

; Extended working storage follows the 3 KiB CG3 surface. The MC6803
; direct-page RAM ends before $0100; addresses $0100-$015A are not portable
; MC-10 RAM and are unmapped by MAME. $4C00 is outside the visible
; $4000-$4BFF video surface and is present in the base 4 KiB RAM window.
ALIEN_LIVE      EQU     $4C00       ; 5 rows x 11 columns, one byte each
WORK_SPRITE     EQU     $4C38       ; 16-bit sprite pointer
WORK_ADDR       EQU     $4C3A       ; 16-bit current screen address
WORK_ROW_PTR    EQU     $4C3C       ; 16-bit live-array pointer
WORK_SHAPE      EQU     $4C3E
WORK_COLOR_BASE EQU     $4C3F
WORK_COLOR_RESULT EQU   $4C40
WORK_WIDTH      EQU     $4C41
WORK_HEIGHT     EQU     $4C42
WORK_COL        EQU     $4C43
WORK_ROW        EQU     $4C44
WORK_XBYTE      EQU     $4C45
WORK_Y         EQU      $4C46
WORK_TYPE       EQU     $4C47
WORK_DIGIT      EQU     $4C48
WORK_TEMP       EQU      $4C49
WORK_TEMP2      EQU     $4C4A
PLOT_X          EQU     $4C4B
PLOT_Y          EQU     $4C4C
PLOT_COLOR      EQU     $4C4D
PLOT_BYTE       EQU     $4C4E
PLOT_SHIFT      EQU     $4C4F
PLOT_MASK       EQU     $4C50
PLOT_ENCODED    EQU     $4C51
WORK_COLOR      EQU     $4C52
FORMATION_BUSY  EQU     $4C53       ; formation translation has rows pending
FORMATION_ROW   EQU     $4C54       ; next row to stage
FORMATION_OLD_X EQU     $4C55       ; previous formation pixel X
FORMATION_OLD_Y EQU     $4C56       ; previous formation top Y
FORMATION_OLD_ANIM EQU  $4C57       ; sprite frame at previous position
FORMATION_NEW_ANIM EQU  $4C58       ; sprite frame at current position
FORMATION_SAVE_X EQU     $4C59      ; reserved legacy formation scratch
FORMATION_SAVE_Y EQU     $4C5A

; Screen-state positions for dirty-region rendering. These values describe
; what is currently visible, not merely the latest game state. Keeping them
; separate permits a moving object to be erased only when its state changed.
DRAW_PLAYER_X   EQU     $4C5B
DRAW_BULLET_ACTIVE EQU  $4C5C
DRAW_BULLET_X   EQU     $4C5D
DRAW_BULLET_Y   EQU     $4C5E
DRAW_SHOT_ACTIVE EQU    $4C5F
DRAW_SHOT_X     EQU     $4C60
DRAW_SHOT_Y     EQU     $4C61
DRAW_BONUS_ACTIVE EQU   $4C62
DRAW_BONUS_X    EQU     $4C63

; Legacy formation span slots and the active staging column counter.
FORMATION_DRAW_FIRST EQU $4C64
FORMATION_DRAW_LAST  EQU $4C65
FORMATION_DRAW_COL   EQU $4C66
DRAW_SCORE_0    EQU     $4C67
DRAW_SCORE_1    EQU     $4C68
DRAW_SCORE_2    EQU     $4C69
DRAW_SCORE_3    EQU     $4C6A
DRAW_LIVES      EQU     $4C6B

; Runtime timing and startup calibration state. The nominal constants remain
; the power-on defaults; the runtime copies let MAME or the operator adjust
; the schedule without rebuilding the cassette image.
GAME_TIMER_PERIOD_H EQU $4C6C
GAME_TIMER_PHASE_H  EQU $4C6E       ; signed two's-complement E-clock offset
GAME_CAL_MODE       EQU $4C70       ; 1=demo/calibration, 0=play
GAME_CAL_COMMAND    EQU $4C71       ; 1=re-arm, 2=accept and start game
GAME_DEMO_TICK      EQU $4C72
GAME_DEMO_PLAYER_DIR EQU $4C73      ; 1=right, 0=left
GAME_CAL_KEY_LATCH  EQU $4C74       ; A,D,W,S,R,Enter,Space edge latches

FRAME_START_TICK EQU    $4C75       ; free-running counter at virtual VBlank start
BEAM_DRAW_TICK  EQU     $4C77       ; field already dispatched by the main loop
BEAM_PHASE      EQU     $4C79       ; phase applied at the last re-arm
BEAM_ZONE       EQU     $4C7B       ; write pass, also read by the MAME beam probe
ROW_PASS        EQU     $4C7C
ROW_Y           EQU     $4C7D
ROW_OLD_Y       EQU     $4C7E       ; $FF if there are no vacated scanlines
ROW_HEIGHT      EQU     $4C7F
ROW_READY       EQU     $4C80
ROW_STAGE_PTR   EQU     $4C81
BLIT_SAVED_SP   EQU     $4C83
ROW_KILLED      EQU     $4C85       ; $FF if no alien row needs a hit redraw
ROW_VISIBLE_Y   EQU     $4C86       ; five actual row origins, $FF if absent
SHIELD_CLEAR    EQU     $4C8B
SHIELD_HITS     EQU     $4C8C
SHIELD_HIT_XY   EQU     $4C8D       ; two (pixel X, row Y) pairs
SHOT_OLD_PASS   EQU     $4C91
SHOT_NEW_PASS   EQU     $4C92
BULLET_OLD_PASS EQU     $4C93
BULLET_NEW_PASS EQU     $4C94
PLAYER_DIRTY    EQU     $4C95
PROJECTILE_BASE EQU     $4C96       ; saved background for the current projectile
BULLET_BASE     EQU     $4CAC       ; five bytes each, top to bottom
SHOT_BASE       EQU     $4CB1
ROW_COPY_Y      EQU     $4C9E
ROW_COPY_HEIGHT EQU     $4C9F
BEAM_TRANSITION EQU     $4CA0       ; whole-screen initialize/game-over
BULLET_NEXT_X   EQU     $4CA1       ; planned position, followed by Y
SHOT_NEXT_X     EQU     $4CA3
ROW_STAGE_INDEX EQU     $4CA5
PROJECTILE_PAIR EQU     $4CA6
BONUS_DIRTY     EQU     $4CA7
BONUS_ERASED    EQU     $4CA8
STAGE_TABLE_OFFSET EQU  $4CA9
PROJECTILE_ACTION EQU   $4CAA
ROW_COLUMNS     EQU     $4CAB
ALIEN_COUNT     EQU     $4CB6
ALIEN_LEFT      EQU     $4CB7       ; pixel offsets of the outer live columns
ALIEN_RIGHT     EQU     $4CB8
GAME_MOVE_KEYS  EQU     $4CB9       ; previous field: bit 0=A, bit 1=D
GAME_MOVE_DIR   EQU     $4CBA       ; -1=left, 0=stopped, +1=right
ROW_STAGE       EQU     $4D00       ; five 32-byte CG3 scanlines

BEAM_MIDDLE     EQU     $24F6
BEAM_VBLANK     EQU     $0F96       ; 70 TV scanlines x 57 E-clocks
BEAM_START_MAX  EQU     $0500       ; reserve VBlank time for the mixed pass
BEAM_LOWER      EQU     $00
BEAM_UPPER      EQU     $01
BEAM_MIXED      EQU     $02         ; both halves idle at VBlank start
BEAM_IDLE       EQU     $FF

        *       = $5000

start = *
        SEI
        LDS     #$00DF
        LDAA    #CG3_GYBR
        STAA    VIDEO_MODE
        LDD     #TIMER_PERIOD
        STD     GAME_TIMER_PERIOD_H
        LDD     #TIMER_PHASE
        STD     GAME_TIMER_PHASE_H
        STD     BEAM_PHASE
        LDAA    #$01
        STAA    GAME_CAL_MODE
        CLRA
        STAA    GAME_CAL_COMMAND
        STAA    GAME_PENDING
        STAA    TIMER_PORT2
        STAA    TIMER_CSR
        LDAA    #$01
        STAA    TIMER_DDR2
        LDD     TIMER_COUNTER
        ADDD    GAME_TIMER_PHASE_H
        STD     FRAME_START_TICK
        JSR     game_initialize
        JSR     game_calibration_initialize
        LDD     FRAME_START_TICK
        STD     BEAM_DRAW_TICK

game_main_loop = *
        JSR     game_beam_poll
        LDX     FRAME_START_TICK
        CPX     BEAM_DRAW_TICK
        BEQ     game_main_loop
        STX     BEAM_DRAW_TICK
        SUBD    #BEAM_START_MAX
        BCC     game_main_loop
        JSR     game_render_zone_zero
game_wait_midpoint = *
        JSR     game_beam_poll
        SUBD     #BEAM_MIDDLE
        BCS     game_wait_midpoint
        JSR     game_render_zone_one
        JSR     game_finish_field
        BRA     game_main_loop

; Read the latched high/low counter pair. Advance from the previous anchor so
; dispatch latency does not accumulate, including across $FFFF and skipped
; fields. Long screen transitions poll between rows/glyphs to bound elapsed.
game_beam_poll = *
        LDD     TIMER_COUNTER
        SUBD    FRAME_START_TICK
        BMI     game_beam_future
        SUBD    GAME_TIMER_PERIOD_H
        BCS     game_beam_elapsed
        LDD     FRAME_START_TICK
        ADDD    GAME_TIMER_PERIOD_H
        STD     FRAME_START_TICK
        LDAA    TIMER_PORT2
        EORA    #$01
        STAA    TIMER_PORT2
        BRA     game_beam_poll
game_beam_elapsed = *
        ADDD    GAME_TIMER_PERIOD_H
        RTS
game_beam_future = *
        CLRA
        CLRB
game_beam_done = *
        RTS

game_loop_last = *

; Shift the existing anchor by the change in calibrated phase. Period edits
; change subsequent field lengths while keeping the same reference edge.
game_rearm_timer_locked = *
        LDD     GAME_TIMER_PHASE_H
        SUBD    BEAM_PHASE
        ADDD    FRAME_START_TICK
        STD     FRAME_START_TICK
        STD     BEAM_DRAW_TICK
        LDD     GAME_TIMER_PHASE_H
        STD     BEAM_PHASE
        RTS

game_finish_field = *
        LDAA    GAME_CAL_COMMAND
        BEQ     game_finish_update
        CLRB
        STAB    GAME_CAL_COMMAND
        CMPA    #$01
        BEQ     game_rearm_timer_locked
        CMPA    #$02
        BNE     game_finish_update
        STAB    GAME_CAL_MODE
        LDD     GAME_TIMER_PHASE_H
        SUBD     BEAM_PHASE
        BEQ     game_finish_accept
        JSR     game_rearm_timer_locked
game_finish_accept = *
        JMP     game_initialize
game_finish_update = *
        JSR     game_update
        JSR     game_prepare_formation
        JMP     game_plan_projectiles

; Whole-screen transitions service the clock between each group of writes.
game_initialize = *
        LDAA    #$01
        STAA    BEAM_TRANSITION
        JSR     game_clear_screen
        CLRA
        STAA    GAME_FRAME
        STAA    GAME_SCORE_0
        STAA    GAME_SCORE_1
        STAA    GAME_SCORE_2
        STAA    GAME_SCORE_3
        STAA    GAME_OVER
        STAA    GAME_BULLET_ACTIVE
        STAA    GAME_ALIEN_SHOT_ACTIVE
        STAA    GAME_BONUS_ACTIVE
        STAA    GAME_FIRE_LATCH
        STAA    GAME_MOVE_KEYS
        STAA    GAME_MOVE_DIR
        STAA    GAME_INVADER_TICK
        STAA    GAME_ALIEN_SHOT_TICK
        STAA    GAME_BONUS_TICK
        STAA    GAME_ANIM
        STAA    GAME_TICK
        STAA    FORMATION_BUSY
        STAA    FORMATION_ROW
        STAA    ROW_READY
        STAA    SHIELD_HITS
        STAA    SHIELD_CLEAR
        STAA    PLAYER_DIRTY
        LDAA    #$FF
        STAA    ROW_KILLED
        STAA    BEAM_ZONE
        LDAA    #$03
        STAA    GAME_LIVES
        LDAA    #PLAYER_START_X
        STAA    GAME_PLAYER_X
        LDAA    #$08
        STAA    GAME_INVADER_X
        STAA    FORMATION_OLD_X
        LDAA    #$01
        STAA    GAME_INVADER_DIR
        STAA    GAME_SHIELDS_ACTIVE
        STAA    GAME_RENDER_MODE
        LDAA    #$04
        STAA    GAME_INVADER_Y
        STAA    FORMATION_OLD_Y
        CLRA
        STAA    FORMATION_OLD_ANIM
        STAA    FORMATION_NEW_ANIM
        LDAA    #$5A
        STAA    GAME_RNG

        JSR     game_initialize_aliens
        JSR     game_wait_lower_transition
        JSR     game_draw_shields
        JSR     game_draw_formation
        JSR     game_wait_lower_transition
        JSR     game_draw_player
        JSR     game_draw_ground
        JSR     game_draw_score
        JSR     game_draw_lives
        JSR     game_sync_dynamic_draw_state
        JSR     game_sync_hud_draw_state
        JSR     game_plan_projectiles
        JSR     game_resume_next_field
        LDAA    #BEAM_IDLE
        STAA    BEAM_ZONE
        CLR     BEAM_TRANSITION
        RTS

game_clear_screen = *
        LDAA    #BEAM_UPPER
        STAA    ROW_PASS
        LDX     #SCREEN
game_clear_screen_loop = *
        JSR     game_wait_formation_window
        JSR     game_clear_scanline
        CPX     #SCREEN+$0600
        BNE     game_clear_screen_next
        CLR     ROW_PASS
game_clear_screen_next = *
        CPX     #SCREEN+SCREEN_BYTES
        BCS     game_clear_screen_loop
        RTS

; Start the larger lower-half initialization blits early in the field.
game_wait_lower_transition = *
        JSR     game_beam_poll
        SUBD    #2000
        BCC     game_wait_lower_transition
        RTS

; A multi-field rebuild has no pending normal render for its last field.
game_resume_next_field = *
        JSR     game_beam_poll
        LDD     FRAME_START_TICK
        STD     BEAM_DRAW_TICK
        RTS

game_initialize_aliens = *
        LDX     #ALIEN_LIVE
        LDAA    #$01
        LDAB    #ALIEN_ROWS*ALIEN_COLUMNS
        STAB    ALIEN_COUNT
        CLR     ALIEN_LEFT
        LDAA    #(ALIEN_COLUMNS-1)*ALIEN_PITCH
        STAA    ALIEN_RIGHT
        LDAA    #1
game_initialize_aliens_loop = *
        STAA    0,X
        INX
        DECB
        BNE     game_initialize_aliens_loop
        RTS

; Startup calibration uses the actual game renderer with a deliberately mixed
; workload: moving ship, player shot, alien shot, bonus ship, formation
; animation, HUD, and internal holes in the alien rows. It does not use the
; normal collision or input update paths, so the visual witness remains stable
; while timing candidates are compared.
game_calibration_initialize = *
        CLRA
        STAA    GAME_DEMO_TICK
        STAA    GAME_CAL_KEY_LATCH
        LDAA    #$01
        STAA    GAME_DEMO_PLAYER_DIR

        LDAA    #$01
        STAA    BEAM_TRANSITION
        CLRA
        STAA    ALIEN_LIVE+2
        STAA    ALIEN_LIVE+5
        STAA    ALIEN_LIVE+8
        STAA    ALIEN_LIVE+12
        STAA    ALIEN_LIVE+17
        STAA    ALIEN_LIVE+21
        STAA    ALIEN_LIVE+25
        STAA    ALIEN_LIVE+33
        STAA    ALIEN_LIVE+37
        STAA    ALIEN_LIVE+42
        STAA    ALIEN_LIVE+46
        STAA    ALIEN_LIVE+52
        STAA    ALIEN_LIVE+54
        LDAA    #42                    ; thirteen holes in the calibration formation
        STAA    ALIEN_COUNT
        LDAA    #$01
        STAA    GAME_RENDER_MODE
        JSR     game_draw_formation

        ; Keep all four moving-object classes active throughout the witness.
        LDAA    GAME_PLAYER_X
        ADDA    #PLAYER_BARREL
        STAA    GAME_BULLET_X
        LDAA    #$40
        STAA    GAME_BULLET_Y
        LDAA    #$01
        STAA    GAME_BULLET_ACTIVE
        LDAA    #$1B
        STAA    GAME_ALIEN_SHOT_X
        LDAA    #$18
        STAA    GAME_ALIEN_SHOT_Y
        CLRA
        STAA    GAME_ALIEN_SHOT_TICK
        LDAA    #$01
        STAA    GAME_ALIEN_SHOT_ACTIVE
        LDAA    #112
        STAA    GAME_BONUS_X
        CLRA
        STAA    GAME_BONUS_DIR
        STAA    GAME_BONUS_TICK
        LDAA    #$01
        STAA    GAME_BONUS_ACTIVE
        JSR     game_plan_projectiles
        JSR     game_wait_lower_transition
        JSR     game_render_zone_zero
        LDAA    #BEAM_UPPER
        STAA    ROW_PASS
        JSR     game_wait_formation_window
        JSR     game_render_zone_one
        JSR     game_draw_calibration_status
        LDAA    #BEAM_IDLE
        STAA    BEAM_ZONE
        CLR     BEAM_TRANSITION
        RTS

; Put the CAL label below the demo formation, clear of the moving objects.
game_draw_calibration_status = *
        LDAA    #$03
        STAA    WORK_COLOR
        CLRA
        STAA    WORK_XBYTE
        LDAA    #40                    ; below the demo formation
        STAA    WORK_Y
        LDAA    #$01
        STAA    WORK_WIDTH
        LDAA    #$03
        STAA    WORK_TEMP2
        LDX     #calibration_text
        STX     WORK_ROW_PTR
        JSR     game_draw_text
        RTS

; Move the demo through both playfield halves so phase tuning exercises
; the same write windows as a running game.
game_update_calibration_demo = *
        INC     GAME_DEMO_TICK

        ; Exercise every horizontal phase at the gameplay sweep rate.
        LDAA    GAME_DEMO_PLAYER_DIR
        BEQ     game_demo_player_left
        LDAA    GAME_PLAYER_X
        CMPA    #SHIP_MAX_X
        BCS     game_demo_player_right_step
        CLRA
        STAA    GAME_DEMO_PLAYER_DIR
        LDAA    GAME_PLAYER_X
        DECA
        STAA    GAME_PLAYER_X
        BRA     game_demo_player_done
game_demo_player_right_step = *
        INCA
        STAA    GAME_PLAYER_X
        BRA     game_demo_player_done
game_demo_player_left = *
        LDAA    GAME_PLAYER_X
        BNE     game_demo_player_left_step
        LDAA    #$01
        STAA    GAME_DEMO_PLAYER_DIR
        STAA    GAME_PLAYER_X
        BRA     game_demo_player_done
game_demo_player_left_step = *
        DECA
        STAA    GAME_PLAYER_X
game_demo_player_done = *

        ; Recycle the player shot without collision logic.
        LDAA    GAME_BULLET_Y
        BNE     game_demo_bullet_step
        LDAA    GAME_PLAYER_X
        ADDA    #PLAYER_BARREL
        STAA    GAME_BULLET_X
        LDAA    #$40
        STAA    GAME_BULLET_Y
        BRA     game_demo_bullet_done
game_demo_bullet_step = *
        DECA
        STAA    GAME_BULLET_Y
game_demo_bullet_done = *

        ; Recycle the alien shot across the lower playfield.
        LDAA    GAME_ALIEN_SHOT_Y
        INCA
        CMPA    #$46
        BCS     game_demo_shot_store
        LDAA    #$18
game_demo_shot_store = *
        STAA    GAME_ALIEN_SHOT_Y

        ; Sweep the bonus ship at the gameplay flight rate.
        INC     GAME_BONUS_TICK
        LDAA    GAME_BONUS_TICK
        BITA    #BONUS_STEP-1
        BNE     game_demo_bonus_done
        LDAA    GAME_BONUS_DIR
        BEQ     game_demo_bonus_left
        LDAA    GAME_BONUS_X
        CMPA    #SHIP_MAX_X
        BCS     game_demo_bonus_right_step
        CLRA
        STAA    GAME_BONUS_DIR
        LDAA    GAME_BONUS_X
        DECA
        STAA    GAME_BONUS_X
        BRA     game_demo_bonus_done
game_demo_bonus_right_step = *
        INCA
        STAA    GAME_BONUS_X
        BRA     game_demo_bonus_done
game_demo_bonus_left = *
        LDAA    GAME_BONUS_X
        TSTA
        BNE     game_demo_bonus_left_step
        LDAA    #$01
        STAA    GAME_BONUS_DIR
        INCA
        STAA    GAME_BONUS_X
        BRA     game_demo_bonus_done
game_demo_bonus_left_step = *
        DECA
        STAA    GAME_BONUS_X
game_demo_bonus_done = *

        ; Animate one staged row per field when the next move is due.
        LDAA    FORMATION_BUSY
        BNE     game_demo_render
        LDAA    GAME_DEMO_TICK
        BITA    #$0F
        BNE     game_demo_render
        JSR     game_begin_formation_animation
game_demo_render = *
        RTS

; Calibration controls are edge-triggered so a held key produces one change.
; A/D adjust only the timer period, W/S adjust only the phase, R restores the
; nominal pair, and Enter accepts the current pair and starts the game.
game_calibration_keyboard = *
        LDAA    #$FF
        STAA    PORT1_DDR

        LDAA    #$FD                    ; A: PB1/PA0
        STAA    PORT1
        LDAA    KEYBOARD_ROWS
        BITA    #$01
        BNE     game_cal_a_up
        LDAA    GAME_CAL_KEY_LATCH
        BITA    #$01
        BNE     game_cal_d
        ORAA    #$01
        STAA    GAME_CAL_KEY_LATCH
        LDD     GAME_TIMER_PERIOD_H
        SUBD    #$0001
        STD     GAME_TIMER_PERIOD_H
        JSR     game_rearm_timer_locked
        BRA     game_cal_d
game_cal_a_up = *
        LDAA    GAME_CAL_KEY_LATCH
        ANDA    #$FE
        STAA    GAME_CAL_KEY_LATCH

game_cal_d = *
        LDAA    #$EF                    ; D: PB4/PA0
        STAA    PORT1
        LDAA    KEYBOARD_ROWS
        BITA    #$01
        BNE     game_cal_d_up
        LDAA    GAME_CAL_KEY_LATCH
        BITA    #$02
        BNE     game_cal_w
        ORAA    #$02
        STAA    GAME_CAL_KEY_LATCH
        LDD     GAME_TIMER_PERIOD_H
        ADDD    #$0001
        STD     GAME_TIMER_PERIOD_H
        JSR     game_rearm_timer_locked
        BRA     game_cal_w
game_cal_d_up = *
        LDAA    GAME_CAL_KEY_LATCH
        ANDA    #$FD
        STAA    GAME_CAL_KEY_LATCH

game_cal_w = *
        LDAA    #$7F                    ; W: PB7/PA2
        STAA    PORT1
        LDAA    KEYBOARD_ROWS
        BITA    #$04
        BNE     game_cal_w_up
        LDAA    GAME_CAL_KEY_LATCH
        BITA    #$04
        BNE     game_cal_s
        ORAA    #$04
        STAA    GAME_CAL_KEY_LATCH
        LDD     GAME_TIMER_PHASE_H
        SUBD    #$0008
        STD     GAME_TIMER_PHASE_H
        JSR     game_rearm_timer_locked
        BRA     game_cal_s
game_cal_w_up = *
        LDAA    GAME_CAL_KEY_LATCH
        ANDA    #$FB
        STAA    GAME_CAL_KEY_LATCH

game_cal_s = *
        LDAA    #$F7                    ; S: PB3/PA2
        STAA    PORT1
        LDAA    KEYBOARD_ROWS
        BITA    #$04
        BNE     game_cal_s_up
        LDAA    GAME_CAL_KEY_LATCH
        BITA    #$08
        BNE     game_cal_r
        ORAA    #$08
        STAA    GAME_CAL_KEY_LATCH
        LDD     GAME_TIMER_PHASE_H
        ADDD    #$0008
        STD     GAME_TIMER_PHASE_H
        JSR     game_rearm_timer_locked
        BRA     game_cal_r
game_cal_s_up = *
        LDAA    GAME_CAL_KEY_LATCH
        ANDA    #$F7
        STAA    GAME_CAL_KEY_LATCH

game_cal_r = *
        LDAA    #$FB                    ; R: PB2/PA2
        STAA    PORT1
        LDAA    KEYBOARD_ROWS
        BITA    #$04
        BNE     game_cal_r_up
        LDAA    GAME_CAL_KEY_LATCH
        BITA    #$10
        BNE     game_cal_enter
        ORAA    #$10
        STAA    GAME_CAL_KEY_LATCH
        LDD     #TIMER_PERIOD
        STD     GAME_TIMER_PERIOD_H
        LDD     #TIMER_PHASE
        STD     GAME_TIMER_PHASE_H
        JSR     game_rearm_timer_locked
        BRA     game_cal_enter
game_cal_r_up = *
        LDAA    GAME_CAL_KEY_LATCH
        ANDA    #$EF
        STAA    GAME_CAL_KEY_LATCH

game_cal_enter = *
        LDAA    #$BF                    ; Enter: PB6/PA3
        STAA    PORT1
        LDAA    KEYBOARD_ROWS
        BITA    #$08
        BNE     game_cal_enter_up
        LDAA    GAME_CAL_KEY_LATCH
        BITA    #$20
        BNE     game_cal_keyboard_done
        ORAA    #$20
        STAA    GAME_CAL_KEY_LATCH
        LDAA    #$02
        STAA    GAME_CAL_COMMAND
        BRA     game_cal_keyboard_done
game_cal_enter_up = *
        LDAA    GAME_CAL_KEY_LATCH
        ANDA    #$DF
        STAA    GAME_CAL_KEY_LATCH
game_cal_space = *
        LDAA    #$7F                    ; Space: PB7/PA3
        STAA    PORT1
        LDAA    KEYBOARD_ROWS
        BITA    #$08
        BNE     game_cal_space_up
        LDAA    GAME_CAL_KEY_LATCH
        BITA    #$40
        BNE     game_cal_keyboard_done
        ORAA    #$40
        STAA    GAME_CAL_KEY_LATCH
        LDAA    #$02
        STAA    GAME_CAL_COMMAND
        BRA     game_cal_keyboard_done
game_cal_space_up = *
        LDAA    GAME_CAL_KEY_LATCH
        ANDA    #$BF
        STAA    GAME_CAL_KEY_LATCH
game_cal_keyboard_done = *
        LDAA    #$FF
        STAA    PORT1
        RTS

; Simulate one field after its two write passes. Changes to persistent
; shields and moving objects are committed by the next field's renderer.
game_update = *
        LDAA    GAME_CAL_MODE
        BEQ     game_update_playing_mode
        JSR     game_calibration_keyboard
        JSR     game_update_calibration_demo
        RTS
game_update_playing_mode = *
        LDAA    GAME_OVER
        BEQ     game_update_playing
        JSR     game_restart_keyboard
        BRA     game_update_done
game_update_playing = *

        JSR     game_keyboard
        JSR     game_player_bullet_update
        JSR     game_alien_shot_update
        JSR     game_bonus_update
        JSR     game_invader_update

        LDAA    GAME_OVER
        BNE     game_update_done
        INC     GAME_FRAME
game_update_done = *
        RTS

; While GAME_OVER is latched, Space restarts the game. Keep the normal fire
; latch set after initialization so a held key cannot immediately fire again.
game_restart_keyboard = *
        LDAA    #$FF
        STAA    PORT1_DDR
        LDAA    #$7F                    ; PB7/PA3: Space
        STAA    PORT1
        LDAA    KEYBOARD_ROWS
        BITA    #$08
        BNE     game_restart_release
        LDAA    GAME_FIRE_LATCH
        BNE     game_restart_done
        LDAA    #$01
        STAA    GAME_FIRE_LATCH
        JSR     game_initialize
        LDAA    #$01                    ; suppress a held Space on next update
        STAA    GAME_FIRE_LATCH
        BRA     game_restart_done
game_restart_release = *
        CLRA
        STAA    GAME_FIRE_LATCH
game_restart_done = *
        LDAA    #$FF
        STAA    PORT1
        RTS

; Keyboard scan for A/D and Space. Rows are active-low and one Port 1 column
; is selected at a time.
game_keyboard = *
        LDAA    #$FF
        STAA    PORT1_DDR
        CLRB

        LDAA    #$FD                    ; PB1/PA0: A
        STAA    PORT1
        LDAA    KEYBOARD_ROWS
        BITA    #$01
        BNE     game_keyboard_scan_right
        INCB

game_keyboard_scan_right = *
        LDAA    #$EF                    ; PB4/PA0: D
        STAA    PORT1
        LDAA    KEYBOARD_ROWS
        BITA    #$01
        BNE     game_keyboard_direction
        ADDB    #$02

game_keyboard_direction = *
        TBA
        CMPB    #$03
        BNE     game_keyboard_save_keys
        ; With both held, XOR gives the new press bits. If neither or
        ; both are new, preserve the current direction.
        EORA    GAME_MOVE_KEYS
game_keyboard_save_keys = *
        STAB    GAME_MOVE_KEYS
        CMPA    #$01
        BEQ     game_keyboard_choose_left
        CMPA    #$02
        BEQ     game_keyboard_choose_right
        TSTB
        BNE     game_keyboard_apply
        CLRA
        BRA     game_keyboard_save_dir
game_keyboard_choose_left = *
        LDAA    #$FF
        BRA     game_keyboard_save_dir
game_keyboard_choose_right = *
        LDAA    #$01
game_keyboard_save_dir = *
        STAA    GAME_MOVE_DIR
game_keyboard_apply = *
        LDAA    GAME_MOVE_DIR
        BEQ     game_keyboard_fire
        BMI     game_keyboard_left
        LDAA    GAME_PLAYER_X
        CMPA    #SHIP_MAX_X
        BCC     game_keyboard_fire
        INCA
        BRA     game_keyboard_store_x
game_keyboard_left = *
        LDAA    GAME_PLAYER_X
        BEQ     game_keyboard_fire
        DECA
game_keyboard_store_x = *
        STAA    GAME_PLAYER_X

game_keyboard_fire = *
        LDAA    #$7F                    ; PB7/PA3: Space
        STAA    PORT1
        LDAA    KEYBOARD_ROWS
        BITA    #$08
        BNE     game_fire_release
        LDAA    GAME_FIRE_LATCH
        BNE     game_keyboard_done
        LDAA    #$01
        STAA    GAME_FIRE_LATCH
        LDAA    GAME_BULLET_ACTIVE
        BNE     game_keyboard_done
        LDAA    GAME_PLAYER_X
        ADDA    #PLAYER_BARREL
        STAA    GAME_BULLET_X
        LDAA    #PLAYER_Y-SHOT_HEIGHT+1  ; update moves up before the first draw
        STAA    GAME_BULLET_Y
        LDAA    #$01
        STAA    GAME_BULLET_ACTIVE
        BRA     game_keyboard_done

game_fire_release = *
        CLRA
        STAA    GAME_FIRE_LATCH
game_keyboard_done = *
        LDAA    #$FF
        STAA    PORT1
        RTS

; The mixed pass runs first in VBlank. Zone 0 then writes the lower half.
; Zone 1 starts at the midpoint and writes the upper half.
game_render_zone_zero = *
        LDAA    GAME_OVER
        BNE     game_render_zone_done
        LDAA    #BEAM_MIXED
        STAA    BEAM_ZONE
        JSR     game_render_dynamic
        LDAA    #BEAM_LOWER
        STAA    BEAM_ZONE
        JSR     game_render_player_erase
        JSR     game_render_dynamic
        JSR     game_render_player_draw
        JSR     game_render_hud
        LDAA    #BEAM_IDLE
        STAA    BEAM_ZONE
        LDAA    ROW_READY
        CMPA    #$02
        BNE     game_render_zone_done
        JMP     game_stage_fill
game_render_zone_done = *
        LDAA    #BEAM_IDLE
        STAA    BEAM_ZONE
        RTS

game_render_zone_one = *
        LDAA    GAME_OVER
        BNE     game_render_zone_done
        LDAA    #BEAM_UPPER
        STAA    BEAM_ZONE
        CLR     BONUS_DIRTY
        CLR     BONUS_ERASED
        JSR     game_render_bonus_erase
        JSR     game_render_dynamic
        JSR     game_render_bonus_draw
        BRA     game_render_zone_done

game_render_dynamic = *
        ; When a base layer changes or projectiles share a byte column, peel
        ; the old overlays in reverse order and apply the new pair in order.
        LDAA    ROW_READY
        CMPA    #$01
        BNE     game_render_check_pair
        LDAA    ROW_PASS
        CMPA    BEAM_ZONE
        BEQ     game_render_projectile_pair
game_render_check_pair = *
        LDAA    PROJECTILE_PAIR
        BNE     game_render_projectile_pair
        LDAA    BEAM_ZONE
        BNE     game_render_projectiles_atomic
        LDAA    SHIELD_HITS
        ORAA    SHIELD_CLEAR
        BNE     game_render_projectile_pair
game_render_projectiles_atomic = *
        JSR     game_render_bullet_erase
        JSR     game_render_bullet_draw
        JSR     game_render_shot_erase
        JMP     game_render_shot_draw
game_render_projectile_pair = *
        JSR     game_render_shot_erase
        JSR     game_render_bullet_erase
        JSR     game_update_formation_row
        LDAA    BEAM_ZONE
        BNE     game_render_projectile_pair_draw
        JSR     game_render_shield_changes
game_render_projectile_pair_draw = *
        JSR     game_render_bullet_draw
        JMP     game_render_shot_draw

; A is the first affected scanline and B is the exclusive end.
game_classify_span = *
        CMPA    #48
        BCC     game_span_lower
        CMPB    #48
        BHI     game_span_mixed
        LDAA    #BEAM_UPPER
        RTS
game_span_lower = *
        LDAA    #BEAM_LOWER
        RTS
game_span_mixed = *
        LDAA    #BEAM_MIXED
        RTS

; Freeze the next positions and passes before the field starts. A pair of
; overlapping old/new rectangles uses one pass, including at the midpoint.
game_plan_projectiles = *
        LDD     GAME_BULLET_X
        STD     BULLET_NEXT_X
        LDD     GAME_ALIEN_SHOT_X
        STD     SHOT_NEXT_X
        JSR     game_plan_projectile_pair
        LDD     BULLET_NEXT_X
        STD     WORK_XBYTE
        LDAA    GAME_BULLET_ACTIVE
        STAA    PROJECTILE_ACTION
        LDX     #DRAW_BULLET_ACTIVE
        JSR     game_plan_projectile
        STD     BULLET_OLD_PASS
        LDD     SHOT_NEXT_X
        STD     WORK_XBYTE
        LDAA    GAME_ALIEN_SHOT_ACTIVE
        STAA    PROJECTILE_ACTION
        LDX     #DRAW_SHOT_ACTIVE
        JSR     game_plan_projectile
        STD     SHOT_OLD_PASS
        ; A projectile sharing bytes with a midpoint update must be peeled
        ; in the same pass. Distant shots or teleports keep their own pass.
        LDAA    PROJECTILE_PAIR
        BEQ     game_plan_projectile_pair_done
        LDAA    #BEAM_MIXED
        CMPA    BULLET_OLD_PASS
        BEQ     game_plan_projectile_cluster
        CMPA    BULLET_NEW_PASS
        BEQ     game_plan_projectile_cluster
        CMPA    SHOT_OLD_PASS
        BEQ     game_plan_projectile_cluster
        CMPA    SHOT_NEW_PASS
        BNE     game_plan_projectile_pair_done
game_plan_projectile_cluster = *
        LDX     #BULLET_OLD_PASS
        JSR     game_plan_midpoint_member
        INX
        JSR     game_plan_midpoint_member
        LDX     #SHOT_OLD_PASS
        JSR     game_plan_midpoint_member
        INX
game_plan_midpoint_member = *
        TST     0,X
        BMI     game_plan_midpoint_done
        LDAA    #BEAM_MIXED
        STAA    0,X
game_plan_midpoint_done = *
        RTS

game_plan_projectile_pair = *
        CLR     PROJECTILE_PAIR
        LDAA    DRAW_BULLET_ACTIVE
        ORAA    GAME_BULLET_ACTIVE
        BEQ     game_plan_projectile_pair_done
        LDAA    DRAW_SHOT_ACTIVE
        ORAA    GAME_ALIEN_SHOT_ACTIVE
        BEQ     game_plan_projectile_pair_done
        LDAA    DRAW_BULLET_X
        LSRA
        LSRA
        CMPA    DRAW_SHOT_X
        BEQ     game_plan_projectiles_share_column
        CMPA    SHOT_NEXT_X
        BEQ     game_plan_projectiles_share_column
        LDAA    BULLET_NEXT_X
        LSRA
        LSRA
        CMPA    DRAW_SHOT_X
        BEQ     game_plan_projectiles_share_column
        CMPA    SHOT_NEXT_X
        BNE     game_plan_projectile_pair_done
game_plan_projectiles_share_column = *
        INC     PROJECTILE_PAIR
game_plan_projectile_pair_done = *
        RTS

game_plan_projectile = *
        LDAA    #BEAM_IDLE
        STAA    WORK_TEMP
        STAA    WORK_TEMP2
        LDAA    0,X
        BEQ     game_plan_new_projectile
        LDAA    PROJECTILE_ACTION
        BEQ     game_plan_old_projectile
        LDAA    PROJECTILE_PAIR
        ORAA    SHIELD_HITS
        ORAA    SHIELD_CLEAR
        BNE     game_plan_old_projectile
        LDD     1,X
        SUBD    WORK_XBYTE
        BEQ     game_plan_projectile_done
game_plan_old_projectile = *
        LDAA    2,X
        TAB
        ADDB    #SHOT_HEIGHT
        JSR     game_classify_span
        STAA    WORK_TEMP
game_plan_new_projectile = *
        LDAA    PROJECTILE_ACTION
        BEQ     game_plan_projectile_done
        LDAA    WORK_Y
        TAB
        ADDB    #SHOT_HEIGHT
        JSR     game_classify_span
        STAA    WORK_TEMP2
        LDAA    WORK_TEMP
        BMI     game_plan_projectile_done
        CMPA    WORK_TEMP2
        BEQ     game_plan_projectile_done

        ; Keep cross-half movement atomic, including a CAL projectile wrap.
        LDAA    #BEAM_MIXED
        STAA    WORK_TEMP
        STAA    WORK_TEMP2
game_plan_projectile_done = *
        LDD     WORK_TEMP
        RTS

game_render_player_erase = *
        LDAA    GAME_PLAYER_X
        CMPA    DRAW_PLAYER_X
        BEQ     game_render_player_erase_done
        INC     PLAYER_DIRTY
        CLR     GAME_RENDER_MODE
        LDAA    DRAW_PLAYER_X
        JMP     game_draw_player_at
game_render_player_erase_done = *
        RTS

game_render_player_draw = *
        LDAA    PLAYER_DIRTY
        BEQ     game_render_player_draw_done
        CLR     PLAYER_DIRTY
        LDAA    GAME_PLAYER_X
        STAA    DRAW_PLAYER_X
        LDAA    #$01
        STAA    GAME_RENDER_MODE
        JSR     game_draw_player
game_render_player_draw_done = *
        RTS

game_render_bonus_erase = *
        LDAA    DRAW_BONUS_ACTIVE
        BEQ     game_render_bonus_erase_done
        LDAA    GAME_BONUS_ACTIVE
        BEQ     game_render_bonus_erase_old
        LDAA    GAME_BONUS_X
        CMPA    DRAW_BONUS_X
        BEQ     game_render_bonus_erase_done
game_render_bonus_erase_old = *
        CLR     DRAW_BONUS_ACTIVE
        INC     BONUS_ERASED
        CLR     GAME_RENDER_MODE
        LDAA    DRAW_BONUS_X
        JMP     game_draw_bonus_at
game_render_bonus_erase_done = *
        RTS

game_render_bonus_draw = *
        LDAA    GAME_BONUS_ACTIVE
        BEQ     game_render_bonus_draw_done
        LDAA    DRAW_BONUS_ACTIVE
        BEQ     game_render_bonus_paint
        LDAA    BONUS_DIRTY
        BEQ     game_render_bonus_draw_done
game_render_bonus_paint = *
        LDAA    #$01
        STAA    DRAW_BONUS_ACTIVE
        STAA    GAME_RENDER_MODE
        LDAA    GAME_BONUS_X
        STAA    DRAW_BONUS_X
        JMP     game_draw_bonus_at
game_render_bonus_draw_done = *
        RTS

game_render_bullet_erase = *
        LDAA    BULLET_OLD_PASS
        CMPA    BEAM_ZONE
        BNE     game_render_bullet_done
        CLR     DRAW_BULLET_ACTIVE
        CLR     PROJECTILE_ACTION
        JSR     game_bullet_blit_setup
        JMP     game_projectile_blit
game_render_bullet_draw = *
        LDAA    BULLET_NEW_PASS
        CMPA    BEAM_ZONE
        BNE     game_render_bullet_done
        LDAA    #$01
        STAA    DRAW_BULLET_ACTIVE
        STAA    PROJECTILE_ACTION
        LDD     BULLET_NEXT_X
        STD     DRAW_BULLET_X
        JSR     game_bullet_blit_setup
        JMP     game_projectile_blit
game_render_bullet_done = *
        RTS

game_render_shot_erase = *
        LDAA    SHOT_OLD_PASS
        CMPA    BEAM_ZONE
        BNE     game_render_shot_done
        CLR     DRAW_SHOT_ACTIVE
        CLR     PROJECTILE_ACTION
        JSR     game_shot_blit_setup
        JMP     game_projectile_blit
game_render_shot_draw = *
        LDAA    SHOT_NEW_PASS
        CMPA    BEAM_ZONE
        BNE     game_render_shot_done
        LDAA    #$01
        STAA    DRAW_SHOT_ACTIVE
        STAA    PROJECTILE_ACTION
        LDD     SHOT_NEXT_X
        STD     DRAW_SHOT_X
        JSR     game_shot_blit_setup
        JMP     game_projectile_blit
game_render_shot_done = *
        RTS

game_bullet_blit_setup = *
        LDX     #BULLET_BASE
        STX     PROJECTILE_BASE
        LDD     DRAW_BULLET_X
        STAB    WORK_Y
        TAB
        LSRA
        LSRA
        STAA    WORK_XBYTE
        ANDB    #3
        ASLB
        LDX     #bullet_sprite_ptrs
        ABX
        LDX     0,X
        STX     WORK_SPRITE
        RTS

game_shot_blit_setup = *
        LDX     #SHOT_BASE
        STX     PROJECTILE_BASE
        LDD     DRAW_SHOT_X
        STD     WORK_XBYTE
        LDX     #alien_shot_a_sprite
        BITB    #1
        BEQ     game_shot_sprite_ready
        LDX     #alien_shot_b_sprite
game_shot_sprite_ready = *
        STX     WORK_SPRITE
        RTS

; Save and restore five scanlines in pairs plus a tail. For painting, the
; sprite stream contains a keep mask and the lit pixel values for each row.
game_projectile_fast = *
        TSTA
        BEQ     game_projectile_fast_restore
        LDX     WORK_ADDR
        LDAA    0,X
        LDAB    32,X
        LDX     PROJECTILE_BASE
        STD     0,X
        LDX     WORK_ADDR
        LDAA    64,X
        LDAB    96,X
        LDX     PROJECTILE_BASE
        STD     2,X
        LDX     WORK_ADDR
        LDAA    128,X
        LDX     PROJECTILE_BASE
        STAA    4,X
        STS     BLIT_SAVED_SP
        LDX     WORK_SPRITE
        TXS
        LDX     WORK_ADDR
        PULA
        ANDA    0,X
        STAA    GAME_TEMP
        PULA
        ORAA    GAME_TEMP
        STAA    0,X
        PULA
        ANDA    32,X
        STAA    GAME_TEMP
        PULA
        ORAA    GAME_TEMP
        STAA    32,X
        PULA
        ANDA    64,X
        STAA    GAME_TEMP
        PULA
        ORAA    GAME_TEMP
        STAA    64,X
        PULA
        ANDA    96,X
        STAA    GAME_TEMP
        PULA
        ORAA    GAME_TEMP
        STAA    96,X
        PULA
        ANDA    128,X
        STAA    GAME_TEMP
        PULA
        ORAA    GAME_TEMP
        STAA    128,X
        LDS     BLIT_SAVED_SP
        RTS
game_projectile_fast_restore = *
        LDX     PROJECTILE_BASE
        LDD     0,X
        LDX     WORK_ADDR
        STAA    0,X
        STAB    32,X
        LDX     PROJECTILE_BASE
        LDD     2,X
        LDX     WORK_ADDR
        STAA    64,X
        STAB    96,X
        LDX     PROJECTILE_BASE
        LDAA    4,X
        LDX     WORK_ADDR
        STAA    128,X
        RTS

; Keep saved terrain beneath projectiles. The general path clips repaints
; to the formation region or handles interactions with the two ship layers.
game_projectile_blit = *
        JSR     game_set_draw_address
        LDAA    PROJECTILE_ACTION
        CMPA    #2
        BEQ     game_projectile_slow
        LDAB    WORK_Y
        CMPB    #BONUS_HEIGHT
        BCS     game_projectile_slow
        CMPB    #PLAYER_Y-SHOT_HEIGHT+1
        BCS     game_projectile_blit_fast
        CMPB    #PLAYER_Y+PLAYER_HEIGHT
        BCS     game_projectile_slow
game_projectile_blit_fast = *
        JMP     game_projectile_fast
game_projectile_slow = *
        LDAA    #SHOT_HEIGHT
        STAA    WORK_TEMP
game_projectile_blit_line = *
        LDAA    PROJECTILE_ACTION
        BEQ     game_projectile_restore
        CMPA    #2
        BNE     game_projectile_paint
        LDAA    WORK_Y
        SUBA    ROW_COPY_Y
        CMPA    ROW_COPY_HEIGHT
        BCC     game_projectile_blit_next
game_projectile_paint = *
        LDX     WORK_ADDR
        LDAA    0,X
        LDX     PROJECTILE_BASE
        STAA    0,X
        LDX     WORK_SPRITE
        ANDA    0,X
        ORAA    1,X
        BRA     game_projectile_store
game_projectile_restore = *
        LDX     PROJECTILE_BASE
        LDAA    0,X
game_projectile_store = *
        LDX     WORK_ADDR
        LDAB    WORK_Y
        CMPB    #BONUS_HEIGHT
        BCC     game_projectile_check_player
        INC     BONUS_DIRTY
        TST     PROJECTILE_ACTION
        BNE     game_projectile_store_byte
        TST     BONUS_ERASED
        BEQ     game_projectile_store_byte
        LDAB    DRAW_BONUS_X
        BRA     game_projectile_check_erased_ship
game_projectile_check_player = *
        CMPB    #PLAYER_Y
        BCS     game_projectile_store_byte
        CMPB    #PLAYER_Y+PLAYER_HEIGHT
        BCC     game_projectile_store_byte
        INC     PLAYER_DIRTY
        ; Ship pixels are redrawn as the top layer, even when stationary.
        ; A saved byte from the old ship must not restore its old position.
        TST     PROJECTILE_ACTION
        BNE     game_projectile_store_byte
        LDAB    GAME_PLAYER_X
        CMPB    DRAW_PLAYER_X
        BEQ     game_projectile_store_byte
        LDAB    DRAW_PLAYER_X
game_projectile_check_erased_ship = *
        JSR     game_projectile_in_ship_span
        BCC     game_projectile_store_byte
        LDAA    #BACKGROUND_BYTE
game_projectile_store_byte = *
        STAA    0,X
game_projectile_blit_next = *
        INC     WORK_Y
        LDX     WORK_SPRITE
        INX
        INX
        STX     WORK_SPRITE
        LDX     PROJECTILE_BASE
        INX
        STX     PROJECTILE_BASE
        LDD     WORK_ADDR
        ADDD    #$0020
        STD     WORK_ADDR
        DEC     WORK_TEMP
        BEQ     game_projectile_blit_done
        JMP     game_projectile_blit_line
game_projectile_blit_done = *
        RTS

; B is the old ship pixel X. Compare the projectile byte against its
; two-byte aligned or three-byte shifted footprint, preserving A and X.
game_projectile_in_ship_span = *
        BITB    #3
        BNE     game_projectile_shifted_ship
        LSRB
        LSRB
        NEGB
        ADDB    WORK_XBYTE
        CMPB    #2
        RTS
game_projectile_shifted_ship = *
        LSRB
        LSRB
        NEGB
        ADDB    WORK_XBYTE
        CMPB    #3
        RTS

game_repaint_formation_projectiles = *
        LDAA    BEAM_TRANSITION
        BNE     game_repaint_formation_done
        LDAA    ROW_COPY_Y
        CMPA    #87
        BCC     game_repaint_formation_bullet
        ADDA    ROW_COPY_HEIGHT
        CMPA    #82
        BLS     game_repaint_formation_bullet
        INC     PLAYER_DIRTY
game_repaint_formation_bullet = *
        LDAA    DRAW_BULLET_ACTIVE
        BEQ     game_repaint_formation_shot
        JSR     game_bullet_blit_setup
        JSR     game_repaint_formation_projectile
game_repaint_formation_shot = *
        LDAA    DRAW_SHOT_ACTIVE
        BEQ     game_repaint_formation_done
        JSR     game_shot_blit_setup
game_repaint_formation_projectile = *
        LDAA    WORK_Y
        SUBA    ROW_COPY_Y
        CMPA    ROW_COPY_HEIGHT
        BCS     game_repaint_formation_overlap
        CMPA    #256-SHOT_HEIGHT+1
        BCS     game_repaint_formation_done
game_repaint_formation_overlap = *
        LDAA    #2
        STAA    PROJECTILE_ACTION
        JMP     game_projectile_blit
game_repaint_formation_done = *
        RTS



; Commit the visible state after all changed moving sprites have been drawn.
game_sync_dynamic_draw_state = *
        LDAA    GAME_PLAYER_X
        STAA    DRAW_PLAYER_X
        LDAA    GAME_BULLET_ACTIVE
        STAA    DRAW_BULLET_ACTIVE
        LDAA    GAME_BULLET_X
        STAA    DRAW_BULLET_X
        LDAA    GAME_BULLET_Y
        STAA    DRAW_BULLET_Y
        LDAA    GAME_ALIEN_SHOT_ACTIVE
        STAA    DRAW_SHOT_ACTIVE
        LDAA    GAME_ALIEN_SHOT_X
        STAA    DRAW_SHOT_X
        LDAA    GAME_ALIEN_SHOT_Y
        STAA    DRAW_SHOT_Y
        LDAA    GAME_BONUS_ACTIVE
        STAA    DRAW_BONUS_ACTIVE
        LDAA    GAME_BONUS_X
        STAA    DRAW_BONUS_X
        RTS

; The HUD is persistent and does not need to be rewritten on every game
; update. Keeping it out of the moving-sprite path reduces unrelated video
; writes during the player's critical render window.
game_render_hud = *
        LDAA    GAME_SCORE_0
        CMPA    DRAW_SCORE_0
        BNE     game_render_score_changed
        LDAA    GAME_SCORE_1
        CMPA    DRAW_SCORE_1
        BNE     game_render_score_changed
        LDAA    GAME_SCORE_2
        CMPA    DRAW_SCORE_2
        BNE     game_render_score_changed
        LDAA    GAME_SCORE_3
        CMPA    DRAW_SCORE_3
        BEQ     game_render_check_lives
game_render_score_changed = *
        JSR     game_draw_score
game_render_check_lives = *
        LDAA    GAME_LIVES
        CMPA    DRAW_LIVES
        BEQ     game_render_hud_done
        JSR     game_draw_lives
game_render_hud_done = *
        JSR     game_sync_hud_draw_state
        RTS

game_sync_hud_draw_state = *
        LDAA    GAME_SCORE_0
        STAA    DRAW_SCORE_0
        LDAA    GAME_SCORE_1
        STAA    DRAW_SCORE_1
        LDAA    GAME_SCORE_2
        STAA    DRAW_SCORE_2
        LDAA    GAME_SCORE_3
        STAA    DRAW_SCORE_3
        LDAA    GAME_LIVES
        STAA    DRAW_LIVES
        RTS

; Compose one formation row over blue, then overwrite its visible bytes.
; Visit rows bottom-to-top. On descent, row n+1 must vacate its old Y before
; row n arrives. The same order keeps lower/mixed staging ahead of the
; upper blits, leaving the latter part of the field free for upper prep.
game_prepare_formation = *
        LDAA    GAME_TICK
        BEQ     game_prepare_dirty_row
        CLR     GAME_TICK
        JSR     game_draw_formation
        JSR     game_resume_next_field
game_prepare_dirty_row = *
        LDAA    ROW_KILLED
        BPL     game_prepare_formation_row
        LDAA    FORMATION_BUSY
        BEQ     game_prepare_formation_done
        LDAA    FORMATION_ROW
game_prepare_formation_row = *
        STAA    WORK_ROW
        JSR     game_describe_formation_row
        LDAA    ROW_PASS
        CMPA    #BEAM_UPPER
        BNE     game_stage_fill
        ; Reuse Zone 0 idle time for the upper row. Only lower/mixed rows
        ; must be fully staged at the next field opening.
        LDAA    #$02
        STAA    ROW_READY
game_prepare_formation_done = *
        RTS

game_describe_formation_row = *
        ; Select the row height, destination and currently displayed origin.
        LDAA    WORK_ROW
        STAA    ROW_STAGE_INDEX
        TAB
        LDX     #formation_row_offsets
        ABX
        LDAA    0,X
        ADDA    GAME_INVADER_Y
        STAA    ROW_Y
        LDX     #ROW_VISIBLE_Y
        ABX
        LDAA    0,X
        CMPA    ROW_Y
        BNE     game_stage_save_old
        LDAA    #$FF
game_stage_save_old = *
        STAA    ROW_OLD_Y
        LDAA    #$05
        STAA    ROW_HEIGHT

        LDAA    ROW_Y
        JSR     game_classify_formation_row
        STAA    ROW_PASS
        LDAA    ROW_OLD_Y
        BMI     game_describe_formation_done
        JSR     game_classify_formation_row
        CMPA    ROW_PASS
        BEQ     game_describe_formation_done
        LDAA    #BEAM_MIXED
        STAA    ROW_PASS
game_describe_formation_done = *
        RTS

game_stage_fill = *
        LDAA    ROW_STAGE_INDEX
        STAA    WORK_ROW
        LDX     #ROW_STAGE
        JSR     game_clear_scanline
        JSR     game_clear_scanline
        JSR     game_clear_scanline
        JSR     game_clear_scanline
        JSR     game_clear_scanline
        JSR     game_select_row_pointer
        LDAA    WORK_ROW
        BEQ     game_stage_select_frame
        LDAA    #$08                    ; crab pointer group
        LDAB    WORK_ROW
        CMPB    #$03
        BCS     game_stage_select_frame
        ASLA                            ; octopus pointer group
game_stage_select_frame = *
        LDAB    GAME_ANIM
        BEQ     game_stage_frame_ready
        ADDA    #$04
game_stage_frame_ready = *
        ASLA                            ; byte offset into the pointer table
        STAA    STAGE_TABLE_OFFSET
        LDAA    GAME_INVADER_X
        STAA    WORK_XBYTE
        LDAA    #ALIEN_COLUMNS
        STAA    ROW_COLUMNS
game_draw_formation_live_col = *
        LDX     WORK_ROW_PTR
        LDAA    0,X
        INX
        STX     WORK_ROW_PTR
        TSTA
        BEQ     game_stage_next_col
        JSR     game_stage_alien
game_stage_next_col = *
        LDAA    WORK_XBYTE
        ADDA    #ALIEN_PITCH
        STAA    WORK_XBYTE
        DEC     ROW_COLUMNS
        BEQ     game_stage_row_ready
        LDAA    ROW_COLUMNS
        BITA    #$03
        BNE     game_draw_formation_live_col
        JSR     game_beam_poll
        BRA     game_draw_formation_live_col
game_stage_row_ready = *
        LDAA    #$01
        STAA    ROW_READY
        RTS

; Stream the pre-shifted bytes via the stack pointer. Only the first byte
; can share pixels with the prior alien. The other bytes overwrite blue.
; Preserve the call stack while SEI keeps interrupts masked.
game_stage_alien = *
        LDAA    WORK_XBYTE
        TAB
        LSRA
        LSRA
        STAA    ROW_STAGE_PTR+1
        LDAA    #$4D
        STAA    ROW_STAGE_PTR
        ANDB    #$03
        ASLB
        ADDB    STAGE_TABLE_OFFSET
        LDX     #alien_sprite_ptrs
        ABX
        STS     BLIT_SAVED_SP
        LDX     0,X
        TXS
        LDX     ROW_STAGE_PTR
        BITB    #$06
        BEQ     game_stage_alien_aligned
        PULA
        EORA    0,X
        STAA    0,X
        PULA
        PULB
        STD     1,X
        PULA
        EORA    32,X
        STAA    32,X
        PULA
        PULB
        STD     33,X
        PULA
        EORA    64,X
        STAA    64,X
        PULA
        PULB
        STD     65,X
        PULA
        EORA    96,X
        STAA    96,X
        PULA
        PULB
        STD     97,X
        PULA
        EORA    128,X
        STAA    128,X
        PULA
        PULB
        STD     129,X
        BRA     game_stage_alien_done
game_stage_alien_aligned = *
        PULA
        PULB
        STD     0,X
        PULA
        PULB
        STD     32,X
        PULA
        PULB
        STD     64,X
        PULA
        PULB
        STD     96,X
        PULA
        PULB
        STD     128,X
game_stage_alien_done = *
        LDS     BLIT_SAVED_SP
        RTS

game_classify_formation_row = *
        TAB
        ADDB    ROW_HEIGHT
        JMP     game_classify_span

game_update_formation_row = *
        LDAA    ROW_READY
        CMPA    #$01
        BNE     game_update_formation_row_done
        LDAA    ROW_PASS
        CMPA    BEAM_ZONE
        BNE     game_update_formation_row_done
        LDAA    ROW_KILLED
        BPL     game_update_killed_row
        LDAA    FORMATION_ROW
        STAA    WORK_ROW
        JSR     game_commit_formation_row
        DEC     FORMATION_ROW
        BPL     game_update_formation_row_done
        CLR     FORMATION_ROW
        CLR     FORMATION_BUSY
        RTS
game_update_killed_row = *
        STAA    WORK_ROW
        JSR     game_commit_formation_row
        LDAA    #$FF
        STAA    ROW_KILLED
game_update_formation_row_done = *
        RTS

game_commit_formation_row = *
        LDAA    ROW_OLD_Y
        BMI     game_commit_new_row
        JSR     game_clear_formation_row
game_commit_new_row = *
        LDAA    ROW_Y
        STAA    ROW_COPY_Y
        JSR     game_formation_copy_height
        JSR     game_formation_screen_address
        STS     BLIT_SAVED_SP
        LDS     #ROW_STAGE-1
game_copy_formation_line = *
        PULA
        PULB
        STD     0,X
        PULA
        PULB
        STD     2,X
        PULA
        PULB
        STD     4,X
        PULA
        PULB
        STD     6,X
        PULA
        PULB
        STD     8,X
        PULA
        PULB
        STD     10,X
        PULA
        PULB
        STD     12,X
        PULA
        PULB
        STD     14,X
        PULA
        PULB
        STD     16,X
        PULA
        PULB
        STD     18,X
        PULA
        PULB
        STD     20,X
        PULA
        PULB
        STD     22,X
        PULA
        PULB
        STD     24,X
        PULA
        PULB
        STD     26,X
        PULA
        PULB
        STD     28,X
        PULA
        PULB
        STD     30,X
        LDAB    #$20
        ABX
        DEC     WORK_TEMP
        BNE     game_copy_formation_line
        LDS     BLIT_SAVED_SP
        JSR     game_repaint_formation_projectiles
        LDX     #ROW_VISIBLE_Y
        LDAB    WORK_ROW
        ABX
        LDAA    ROW_Y
        STAA    0,X
        CLR     ROW_READY
        RTS

game_clear_formation_row = *
        STAA    ROW_COPY_Y
        JSR     game_formation_copy_height
        JSR     game_formation_screen_address
game_clear_formation_line = *
        JSR     game_clear_scanline
        DEC     WORK_TEMP
        BNE     game_clear_formation_line
        JMP     game_repaint_formation_projectiles

; A bottom row can overlap the cannon before the next descent forces a
; life loss. Clip its blit so the ground and HUD remain persistent.
game_formation_copy_height = *
        LDAB    ROW_HEIGHT
        CMPA    #GROUND_Y-4
        BCS     game_formation_copy_height_ready
        PSHA
        NEGA
        ADDA    #GROUND_Y
        TAB
        PULA
game_formation_copy_height_ready = *
        STAB    ROW_COPY_HEIGHT
        STAB    WORK_TEMP
        RTS

game_formation_screen_address = *
        ASLA
        TAB
        LDX     #screen_row_ptrs
        ABX
        LDX     0,X
        RTS

; Write one complete blue scanline at X and advance X.
game_clear_scanline = *
        LDD     #$AAAA
        STD     0,X
        STD     2,X
        STD     4,X
        STD     6,X
        STD     8,X
        STD     10,X
        STD     12,X
        STD     14,X
        STD     16,X
        STD     18,X
        STD     20,X
        STD     22,X
        STD     24,X
        STD     26,X
        STD     28,X
        STD     30,X
        LDAB    #$20
        ABX
        RTS

; Full draw shares the same stage/copy code as the incremental renderer.
; The life/wave paths can take several safe windows to finish their redraw.
game_draw_formation = *
        CLRA
        STAA    WORK_ROW
        LDX     #ROW_VISIBLE_Y
        LDAA    #$FF
        STAA    0,X
        STAA    1,X
        STAA    2,X
        STAA    3,X
        STAA    4,X
game_draw_formation_row = *
        JSR     game_describe_formation_row
        JSR     game_stage_fill
        JSR     game_wait_formation_window
        JSR     game_commit_formation_row
        LDAA    #BEAM_IDLE
        STAA    BEAM_ZONE
        JSR     game_beam_poll
        INC     WORK_ROW
        LDAA    WORK_ROW
        CMPA    #$05
        BCS     game_draw_formation_row
        RTS

game_clear_visible_formation = *
        CLR     WORK_ROW
game_reset_clear_row = *
        LDX     #ROW_VISIBLE_Y
        LDAB    WORK_ROW
        ABX
        LDAA    0,X
        STAA    ROW_OLD_Y
        LDAA    #$05
        STAA    ROW_HEIGHT
        LDAA    ROW_OLD_Y
        BMI     game_reset_next_row
        JSR     game_classify_formation_row
        STAA    ROW_PASS
        JSR     game_wait_formation_window
        LDAA    ROW_OLD_Y
        JSR     game_clear_formation_row
game_reset_next_row = *
        INC     WORK_ROW
        LDAA    WORK_ROW
        CMPA    #$05
        BCS     game_reset_clear_row
        LDAA    #BEAM_IDLE
        STAA    BEAM_ZONE
        RTS

game_reset_formation = *
        JSR     game_clear_visible_formation
        LDAA    #$04
        STAA    GAME_INVADER_Y
        STAA    FORMATION_OLD_Y
        LDAA    #$08
        STAA    GAME_INVADER_X
        STAA    FORMATION_OLD_X
        LDAA    #$01
        STAA    GAME_INVADER_DIR
        LDAA    GAME_ANIM
        STAA    FORMATION_OLD_ANIM
        STAA    FORMATION_NEW_ANIM
        LDAA    #$FF
        STAA    ROW_KILLED
        JSR     game_draw_formation
        JMP     game_resume_next_field

; For synchronous rebuilds, reserve 1,600 clocks for the copy and overlays.
; During a whole-screen transition the clock is still serviced between rows.
game_wait_formation_window = *
        TST     ROW_PASS
        BEQ     game_wait_formation_lower_poll
        LDAA    ROW_PASS
        CMPA    #BEAM_MIXED
        BEQ     game_wait_formation_mixed_poll
        JSR     game_beam_poll
        SUBD    #BEAM_MIDDLE
        BCC     game_wait_formation_done
        ADDD    #BEAM_MIDDLE
        SUBD    #BEAM_VBLANK-1600
        BCC     game_wait_formation_window
        BRA     game_wait_formation_done
game_wait_formation_lower_poll = *
        JSR     game_beam_poll
        SUBD    #BEAM_MIDDLE-1600
        BCC     game_wait_formation_window
        BRA     game_wait_formation_done
game_wait_formation_mixed_poll = *
        JSR     game_beam_poll
        SUBD    #BEAM_VBLANK-1600
        BCC     game_wait_formation_window
game_wait_formation_done = *
        LDAA    ROW_PASS
        STAA    BEAM_ZONE
        RTS

game_draw_player = *
        LDAA    GAME_PLAYER_X
game_draw_player_at = *
        LDAB    #PLAYER_Y
        STAB    WORK_Y
        LDX     #player_sprite_ptrs
        BRA     game_ship_setup
game_draw_bonus_at = *
        CLR     WORK_Y
        LDX     #bonus_sprite_ptrs
        BITA    #4
        BEQ     game_ship_setup
        LDX     #bonus_sprite_ptrs+8

; Use the phase to select the sprite and exact byte footprint.
game_ship_setup = *
        TAB
        LSRA
        LSRA
        STAA    WORK_XBYTE
        ANDB    #3
        STAB    WORK_WIDTH
        ASLB
        ABX
        LDX     0,X
        STX     WORK_SPRITE
        JSR     game_set_draw_address
        LDX     WORK_ADDR
        TST     GAME_RENDER_MODE
        BEQ     game_ship_erase
        STS     BLIT_SAVED_SP
        LDS     WORK_SPRITE
        DES
        TST     WORK_WIDTH
        BEQ     game_ship_draw_aligned
game_ship_draw_shifted = *
        PULA
        PULB
        STD     0,X
        PULA
        STAA    2,X
        PULA
        PULB
        STD     32,X
        PULA
        STAA    34,X
        PULA
        PULB
        STD     64,X
        PULA
        STAA    66,X
        PULA
        PULB
        STD     96,X
        PULA
        STAA    98,X
        TST     WORK_Y
        BEQ     game_ship_draw_done
        PULA
        PULB
        STD     128,X
        PULA
        STAA    130,X
        BRA     game_ship_draw_done
game_ship_draw_aligned = *
        PULA
        PULB
        STD     0,X
        PULA
        PULB
        STD     32,X
        PULA
        PULB
        STD     64,X
        PULA
        PULB
        STD     96,X
        TST     WORK_Y
        BEQ     game_ship_draw_done
        PULA
        PULB
        STD     128,X
game_ship_draw_done = *
        LDS     BLIT_SAVED_SP
        RTS

game_ship_erase = *
        LDD     #$AAAA
        STD     0,X
        STD     32,X
        STD     64,X
        STD     96,X
        TST     WORK_Y
        BEQ     game_ship_erase_phase
        STD     128,X
game_ship_erase_phase = *
        TST     WORK_WIDTH
        BEQ     game_ship_erase_done
        STAA    2,X
        STAA    34,X
        STAA    66,X
        STAA    98,X
        TST     WORK_Y
        BEQ     game_ship_erase_done
        STAA    130,X
game_ship_erase_done = *
        RTS

game_set_draw_address = *
        LDAA    WORK_Y
        ASLA
        TAB
        LDX     #screen_row_ptrs
        ABX
        LDD     0,X
        STD     WORK_ADDR
        LDAB    WORK_XBYTE
        LDX     WORK_ADDR
        ABX
        STX     WORK_ADDR
        RTS

; All byte-aligned art already contains the CG3 palette. The shared blitter
; reads one small scanline at a time from the selected sprite.
game_draw_byte_sprite = *
        LDAA    WORK_HEIGHT
        STAA    WORK_TEMP
game_draw_byte_row = *
        LDAA    WORK_WIDTH
        STAA    WORK_COL
        LDX     WORK_ADDR
game_draw_byte_col = *
        PSHX
        LDX     WORK_SPRITE
        LDAA    0,X
        INX
        STX     WORK_SPRITE
        PULX
        STAA    0,X
        INX
        DEC     WORK_COL
        BNE     game_draw_byte_col
        LDD     WORK_ADDR
        ADDD    #$0020
        STD     WORK_ADDR
        DEC     WORK_TEMP
        BNE     game_draw_byte_row
        RTS

; Initial shield structures are persistent pixels in video RAM. Damage writes
; background pixels into them, producing the arcade-style burrowing holes.
game_draw_shields = *
        LDAA    #4
        STAA    WORK_WIDTH
        LDAA    #SHIELD_HEIGHT
        STAA    WORK_HEIGHT
        LDAA    #SHIELD_Y
        STAA    WORK_Y
        LDAA    #SHIELD_X
        STAA    WORK_XBYTE
        LDAA    #$04
        STAA    WORK_TEMP2
game_draw_shields_loop = *
        LDX     #shield_sprite
        STX     WORK_SPRITE
        JSR     game_set_draw_address
        JSR     game_draw_byte_sprite
        LDAA    WORK_XBYTE
        ADDA    #8
        STAA    WORK_XBYTE
        DEC     WORK_TEMP2
        BNE     game_draw_shields_loop
        RTS

game_clear_shields = *
        CLR     GAME_SHIELDS_ACTIVE
        LDAA    #SHIELD_HEIGHT
        STAA    WORK_TEMP
        LDX     #SCREEN+SHIELD_Y*32+SHIELD_X
game_clear_shield_line = *
        LDD     #$AAAA
        STD     0,X
        STD     2,X
        STD     8,X
        STD     10,X
        STD     16,X
        STD     18,X
        STD     24,X
        STD     26,X
        LDAB    #32
        ABX
        DEC     WORK_TEMP
        BNE     game_clear_shield_line
        RTS

game_draw_ground = *
        LDAA    ground_line_byte
        TAB
        LDX     #SCREEN+GROUND_Y*32
game_draw_ground_pair = *
        STD     0,X
        INX
        INX
        CPX     #SCREEN+(GROUND_Y+1)*32
        BCS     game_draw_ground_pair
        RTS

; The digit cells always have the same footprint. Replace their five
; pre-colored bytes directly, including blue pixels in the new digit.
game_draw_score = *
        LDAA    #$5A
        STAA    WORK_Y
        LDAA    GAME_SCORE_0
        STAA    WORK_DIGIT
        LDAA    #$01
        STAA    WORK_XBYTE
        JSR     game_draw_digit
        LDAA    GAME_SCORE_1
        STAA    WORK_DIGIT
        LDAA    #$03
        STAA    WORK_XBYTE
        JSR     game_draw_digit
        LDAA    GAME_SCORE_2
        STAA    WORK_DIGIT
        LDAA    #$05
        STAA    WORK_XBYTE
        JSR     game_draw_digit
        LDAA    GAME_SCORE_3
        STAA    WORK_DIGIT
        LDAA    #$07
        STAA    WORK_XBYTE
        JSR     game_draw_digit
        RTS

game_draw_digit = *
        LDAA    WORK_DIGIT
        ASLA
        TAB
        LDX     #digit_ptrs
        ABX
        LDD     0,X
        STD     WORK_SPRITE
        LDAA    #$01
        STAA    WORK_WIDTH
        LDAA    #$05
        STAA    WORK_HEIGHT
        JSR     game_set_draw_address
        JSR     game_draw_byte_sprite
        RTS

; Draw one life icon for each remaining life at the lower right.
game_draw_lives = *
        LDAA    #$03
        STAA    WORK_TEMP2
        LDAA    #$5C
        STAA    WORK_Y
        LDAA    #$1E
        STAA    WORK_XBYTE
game_draw_lives_loop = *
        LDX     #life_sprite
        LDAA    #4
        SUBA    WORK_TEMP2
        CMPA    GAME_LIVES
        BLS     game_draw_life_cell
        LDX     #empty_life_sprite
game_draw_life_cell = *
        STX     WORK_SPRITE
        LDAA    #2
        STAA    WORK_WIDTH
        LDAA    #4
        STAA    WORK_HEIGHT
        JSR     game_set_draw_address
        JSR     game_draw_byte_sprite
        LDAA    WORK_XBYTE
        SUBA    #3
        STAA    WORK_XBYTE
        DEC     WORK_TEMP2
        BNE     game_draw_lives_loop
        RTS

; Player projectile update and collisions.
game_player_bullet_update = *
        LDAA    GAME_BULLET_ACTIVE
        BEQ     game_player_bullet_done
        LDAA    GAME_BULLET_Y
        BEQ     game_player_bullet_remove
        DECA
        STAA    GAME_BULLET_Y
        JSR     game_bullet_hit_bonus
        LDAA    GAME_BULLET_ACTIVE
        BEQ     game_player_bullet_done
        JSR     game_bullet_hit_alien
        LDAA    GAME_BULLET_ACTIVE
        BEQ     game_player_bullet_done
        LDAA    GAME_BULLET_Y
        CMPA    #SHIELD_Y
        BCS     game_player_bullet_done
        CMPA    #SHIELD_Y+SHIELD_HEIGHT
        BCC     game_player_bullet_done
        JSR     game_prepare_bullet_plot
        LDAA    GAME_SHIELDS_ACTIVE
        BEQ     game_player_bullet_done
        JSR     game_get_shield_pixel
        TSTA
        BEQ     game_player_bullet_done
        JSR     game_queue_shield_hit
        CLRA
        STAA    GAME_BULLET_ACTIVE
        RTS
game_player_bullet_remove = *
        CLRA
        STAA    GAME_BULLET_ACTIVE
game_player_bullet_done = *
        RTS

game_bullet_hit_bonus = *
        LDAA    GAME_BONUS_ACTIVE
        BEQ     game_bullet_bonus_done
        LDAB    GAME_BULLET_Y
        CMPB    #BONUS_HEIGHT
        BCC     game_bullet_bonus_done
        LDAA    GAME_BULLET_X
        SUBA    GAME_BONUS_X
        CMPA    #SHIP_WIDTH
        BCC     game_bullet_bonus_done
        LDX     #bonus_0_hit
        LDAB    GAME_BONUS_X
        BITB    #4
        BEQ     game_bullet_bonus_frame
        LDX     #bonus_1_hit
game_bullet_bonus_frame = *
        LDAB    GAME_BULLET_Y
        ABX
        LDAB    0,X
        JSR     game_test_sprite_pixel
        BEQ     game_bullet_bonus_done
        CLR     GAME_BONUS_ACTIVE
        CLR     GAME_BONUS_TICK
        CLR     GAME_BULLET_ACTIVE
        JMP     game_add_score_50
game_bullet_bonus_done = *
        RTS

; The rising tip is the only new pixel. Test the row's visible position
; during the five-field march, then test a live sprite's actual pixel mask.
game_bullet_hit_alien = *
        LDAA    GAME_BULLET_Y
        CMPA    FORMATION_OLD_Y
        BCS     game_bullet_alien_done
        SUBA    GAME_INVADER_Y
        BMI     game_bullet_alien_find_row
        CMPA    #33
        BCC     game_bullet_alien_done
game_bullet_alien_find_row = *
        LDAA    #ALIEN_ROWS-1
        STAA    WORK_ROW
game_bullet_alien_row = *
        LDAA    WORK_ROW
        TAB
        LDX     #ROW_VISIBLE_Y
        ABX
        LDAA    GAME_BULLET_Y
        SUBA    0,X
        CMPA    #5
        BCS     game_bullet_alien_test_row
        DEC     WORK_ROW
        BPL     game_bullet_alien_row
game_bullet_alien_done = *
        RTS
game_bullet_alien_test_row = *
        STAA    WORK_Y                 ; pixel Y relative to the sprite
        LDAA    GAME_INVADER_X
        LDAB    GAME_ANIM
        TST     FORMATION_BUSY
        BEQ     game_bullet_alien_origin
        LDAA    FORMATION_ROW
        CMPA    WORK_ROW
        BCS     game_bullet_alien_new_origin
        LDAA    FORMATION_OLD_X
        LDAB    FORMATION_OLD_ANIM
        BRA     game_bullet_alien_origin
game_bullet_alien_new_origin = *
        LDAA    GAME_INVADER_X
game_bullet_alien_origin = *
        STAA    WORK_XBYTE             ; modulo-256 until a live column is found
        STAB    WORK_TEMP2             ; visible animation frame
        JSR     game_select_row_pointer
        LDAA    #ALIEN_COLUMNS
        STAA    WORK_COL
game_bullet_alien_col = *
        LDX     WORK_ROW_PTR
        LDAA    0,X
        BEQ     game_bullet_alien_col_next
        LDAA    GAME_BULLET_X
        SUBA    WORK_XBYTE
        CMPA    #SHIP_WIDTH
        BCS     game_bullet_alien_test_pixel
game_bullet_alien_col_next = *
        INX
        STX     WORK_ROW_PTR
        LDAA    WORK_XBYTE
        ADDA    #ALIEN_PITCH
        STAA    WORK_XBYTE
        DEC     WORK_COL
        BNE     game_bullet_alien_col
        RTS
game_bullet_alien_test_pixel = *
        LDAB    WORK_ROW
        LDX     #alien_hit_ptrs
        TSTB
        BEQ     game_bullet_alien_hit_group
        LDX     #alien_hit_ptrs+4
        CMPB    #3
        BCS     game_bullet_alien_hit_group
        LDX     #alien_hit_ptrs+8
game_bullet_alien_hit_group = *
        LDAB    WORK_TEMP2
        ASLB
        ABX
        LDX     0,X
        LDAB    WORK_Y
        ABX
        LDAB    0,X
        JSR     game_test_sprite_pixel
        BEQ     game_bullet_alien_done
        LDX     WORK_ROW_PTR
        CLR     0,X
        DEC     ALIEN_COUNT
        TST     FORMATION_BUSY
        BEQ     game_bullet_alien_dirty
        LDAA    FORMATION_ROW
        CMPA    WORK_ROW
        BCC     game_bullet_alien_score
game_bullet_alien_dirty = *
        LDAA    WORK_ROW
        STAA    ROW_KILLED
game_bullet_alien_score = *
        JSR     game_add_score_for_row
        CLR     GAME_BULLET_ACTIVE
        TST     ALIEN_COUNT
        BNE     game_bullet_alien_refresh_edges
        JMP     game_check_wave
game_bullet_alien_refresh_edges = *
        JMP     game_refresh_live_edges

; A is the pixel column and B is the eight-pixel opacity mask.
game_test_sprite_pixel = *
        PSHB
        TAB
        LDX     #sprite_hit_bits
        ABX
        PULB
        ANDB    0,X
        RTS

game_select_row_pointer = *
        LDAA    WORK_ROW
        ASLA
        TAB
        LDX     #alien_row_ptrs
        ABX
        LDD     0,X
        STD     WORK_ROW_PTR
        RTS

game_check_wave = *
        JSR     game_clear_visible_formation
        JSR     game_initialize_aliens
        LDAA    #$FF
        STAA    ROW_KILLED
        CLRA
        STAA    GAME_INVADER_TICK
        STAA    FORMATION_BUSY
        STAA    FORMATION_ROW
        LDAA    #$08
        STAA    GAME_INVADER_X
        LDAA    #$01
        STAA    GAME_INVADER_DIR
        LDAA    #$04
        STAA    GAME_INVADER_Y
        STAA    FORMATION_OLD_Y
        LDAA    GAME_INVADER_X
        STAA    FORMATION_OLD_X
        LDAA    GAME_ANIM
        STAA    FORMATION_OLD_ANIM
        STAA    FORMATION_NEW_ANIM
        LDAA    #$01
        STAA    GAME_TICK
        RTS

; Probe only the outer columns until a surviving column is found.
game_refresh_live_edges = *
        CLRB
game_refresh_left = *
        JSR     game_lowest_live_alien
        BNE     game_refresh_left_found
        INCB
        BRA     game_refresh_left
game_refresh_left_found = *
        JSR     game_alien_column_offset
        STAA    ALIEN_LEFT
        LDAB    #ALIEN_COLUMNS-1
game_refresh_right = *
        JSR     game_lowest_live_alien
        BNE     game_refresh_right_found
        DECB
        BRA     game_refresh_right
game_refresh_right_found = *
        JSR     game_alien_column_offset
        STAA    ALIEN_RIGHT
        RTS

; B is a logical column. Return the bottom live sprite's exclusive Y
; offset in A, or zero when the column is empty. Preserve B.
game_lowest_live_alien = *
        LDX     #ALIEN_LIVE
        ABX
        LDAA    #33
        TST     44,X
        BNE     game_lowest_live_done
        LDAA    #26
        TST     33,X
        BNE     game_lowest_live_done
        LDAA    #19
        TST     22,X
        BNE     game_lowest_live_done
        LDAA    #12
        TST     11,X
        BNE     game_lowest_live_done
        LDAA    #5
        TST     0,X
        BNE     game_lowest_live_done
        CLRA
game_lowest_live_done = *
        TSTA
        RTS

game_alien_column_offset = *
        LDX     #alien_column_offsets
        ABX
        LDAA    0,X
        RTS

game_add_score_for_row = *
        LDAA    WORK_ROW
        BEQ     game_add_score_30
        CMPA    #$03
        BCS     game_add_score_20
        BRA     game_add_score_10

game_add_score_10 = *
        INC     GAME_SCORE_2
        LDAA    GAME_SCORE_2
        CMPA    #$0A
        BCS     game_add_score_10_carry
        RTS
game_add_score_10_carry = *
        CLRA
        STAA    GAME_SCORE_2
        INC     GAME_SCORE_1
        LDAA    GAME_SCORE_1
        CMPA    #$0A
        BCS     game_add_score_10_hcarry
        RTS
game_add_score_10_hcarry = *
        CLRA
        STAA    GAME_SCORE_1
        INC     GAME_SCORE_0
        LDAA    GAME_SCORE_0
        CMPA    #$0A
        BCS     game_add_score_10_done
        CLRA
        STAA    GAME_SCORE_0
game_add_score_10_done = *
        RTS

game_add_score_20 = *
        JSR     game_add_score_10
        JSR     game_add_score_10
        RTS

game_add_score_30 = *
        JSR     game_add_score_10
        JSR     game_add_score_10
        JSR     game_add_score_10
        RTS

game_add_score_50 = *
        JSR     game_add_score_10
        JSR     game_add_score_10
        JSR     game_add_score_10
        JSR     game_add_score_10
        JSR     game_add_score_10
        RTS

; Alien projectile cadence, shield damage, and player collision.
game_alien_shot_update = *
        LDAA    GAME_ALIEN_SHOT_ACTIVE
        BNE     game_alien_shot_move
        INC     GAME_ALIEN_SHOT_TICK
        LDAA    GAME_ALIEN_SHOT_TICK
        CMPA    #$30
        BCC     game_alien_shot_spawn
        RTS
game_alien_shot_spawn = *
        JSR     game_rng_next
        LDAA    GAME_RNG
        ANDA    #$0F
        CMPA    #$0B
        BCS     game_alien_shot_column
game_alien_shot_mod = *
        SUBA    #$0B
game_alien_shot_column = *
        ; Advance to a live column before interpreting the wrapped origin.
        TAB
game_alien_shot_live_column = *
        JSR     game_lowest_live_alien
        BNE     game_alien_shot_live_found
        INCB
        CMPB    #ALIEN_COLUMNS
        BCS     game_alien_shot_live_column
        CLRB
        BRA     game_alien_shot_live_column
game_alien_shot_live_found = *
        ADDA    GAME_INVADER_Y
        STAA    GAME_ALIEN_SHOT_Y
        JSR     game_alien_column_offset
        ADDA    GAME_INVADER_X
        ADDA    #4
        LSRA
        LSRA
        STAA    GAME_ALIEN_SHOT_X
        CLRA
        STAA    GAME_ALIEN_SHOT_TICK
        LDAA    #$01
        STAA    GAME_ALIEN_SHOT_ACTIVE
        RTS

game_alien_shot_move = *
        INC     GAME_ALIEN_SHOT_TICK
        LDAA    GAME_ALIEN_SHOT_TICK
        CMPA    #$02
        BCS     game_alien_shot_done
        CLRA
        STAA    GAME_ALIEN_SHOT_TICK
        INC     GAME_ALIEN_SHOT_Y
        LDAA    GAME_ALIEN_SHOT_Y
        ADDA    #SHOT_HEIGHT-1         ; check the leading, bottom pixel
        CMPA    #SHIELD_Y
        BCS     game_alien_shot_player_check
        CMPA    #SHIELD_Y+SHIELD_HEIGHT
        BCC     game_alien_shot_player_check
        LDAA    GAME_SHIELDS_ACTIVE
        BEQ     game_alien_shot_player_check
        JSR     game_prepare_alien_shot_plot
        JSR     game_get_shield_pixel
        TSTA
        BEQ     game_alien_shot_player_check
        JSR     game_queue_shield_hit
        CLRA
        STAA    GAME_ALIEN_SHOT_ACTIVE
        RTS
game_alien_shot_player_check = *
        LDAA    GAME_ALIEN_SHOT_Y
        ADDA    #SHOT_HEIGHT-1
        CMPA    #PLAYER_Y
        BCS     game_alien_shot_bottom_check
        CMPA    #PLAYER_Y+PLAYER_HEIGHT
        BCC     game_alien_shot_bottom_check
        JSR     game_prepare_alien_shot_plot
        LDAA    PLOT_X
        SUBA    GAME_PLAYER_X
        CMPA    #SHIP_WIDTH
        BCC     game_alien_shot_bottom_check
        JSR     game_lose_life
        RTS
game_alien_shot_bottom_check = *
        LDAA    GAME_ALIEN_SHOT_Y
        CMPA    #GROUND_Y-SHOT_HEIGHT+1
        BCS     game_alien_shot_done
        CLRA
        STAA    GAME_ALIEN_SHOT_ACTIVE
game_alien_shot_done = *
        RTS

game_prepare_alien_shot_plot = *
        LDAA    GAME_ALIEN_SHOT_X
        ASLA
        ASLA
        INCA                           ; frame A ends in pixel lane 1
        LDAB    GAME_ALIEN_SHOT_Y
        BITB    #1
        BEQ     game_shot_plot_lane
        INCA                           ; frame B ends in pixel lane 2
game_shot_plot_lane = *
        ADDB    #SHOT_HEIGHT-1
        STD     PLOT_X
        RTS

game_prepare_bullet_plot = *
        LDAA    GAME_BULLET_X
        STAA    PLOT_X
        LDAA    GAME_BULLET_Y
        STAA    PLOT_Y
        RTS


; Collision detection reads the display during simulation. Queue mutations
; for Zone 0, retaining both hits if projectiles strike in the same field.
game_queue_shield_hit = *
        LDAB    SHIELD_HITS
        ASLB
        LDX     #SHIELD_HIT_XY
        ABX
        LDD     PLOT_X
        STD     0,X
        INC     SHIELD_HITS
        RTS

game_render_shield_changes = *
        LDAA    SHIELD_CLEAR
        BEQ     game_render_shield_hits
        CLR     SHIELD_CLEAR
        JSR     game_clear_shields
        BRA     game_render_shields_done
game_render_shield_hits = *
        LDAA    SHIELD_HITS
        BEQ     game_render_shields_done
        LDD     SHIELD_HIT_XY
        STD     PLOT_X
        JSR     game_damage_shield
        DEC     SHIELD_HITS
        BEQ     game_render_shields_done
        LDD     SHIELD_HIT_XY+2
        STD     PLOT_X
        JSR     game_damage_shield
game_render_shields_done = *
        CLR     SHIELD_HITS
        RTS

game_damage_shield = *
        LDAA    PLOT_X
        STAA    WORK_TEMP
        JSR     game_plot_black
        LDAA    WORK_TEMP
        INCA
        STAA    PLOT_X
        JSR     game_plot_black
        LDAA    WORK_TEMP
        DECA
        STAA    PLOT_X
        JSR     game_plot_black
        LDAA    WORK_TEMP
        STAA    PLOT_X
        LDAA    PLOT_Y
        INCA
        STAA    PLOT_Y
        JSR     game_plot_black
        RTS

game_plot_black = *
        LDAA    #BACKGROUND_COLOR
        STAA    PLOT_COLOR
        JSR     game_plot_pixel
        RTS

; Return a nonzero value for a lit pixel at PLOT_X/PLOT_Y.
; A moving shot can overlap its own previous five-byte footprint. Test
; the saved terrain there so only shield pixels can register a shield hit.
game_get_shield_pixel = *
        LDAA    PLOT_X
        LSRA
        LSRA
        TST     DRAW_BULLET_ACTIVE
        BEQ     game_get_shield_check_shot
        LDAB    DRAW_BULLET_X
        LSRB
        LSRB
        CBA
        BNE     game_get_shield_check_shot
        LDAB    PLOT_Y
        SUBB    DRAW_BULLET_Y
        CMPB    #SHOT_HEIGHT
        BCC     game_get_shield_check_shot
        LDX     #BULLET_BASE
        BRA     game_get_shield_saved
game_get_shield_check_shot = *
        TST     DRAW_SHOT_ACTIVE
        BEQ     game_get_pixel
        CMPA    DRAW_SHOT_X
        BNE     game_get_pixel
        LDAB    PLOT_Y
        SUBB    DRAW_SHOT_Y
        CMPB    #SHOT_HEIGHT
        BCC     game_get_pixel
        LDX     #SHOT_BASE
game_get_shield_saved = *
        ABX
        LDAA    0,X
        LDAB    PLOT_X
        ANDB    #3
        EORB    #3
        ASLB
        BRA     game_get_pixel_shift

game_get_pixel = *
        LDAA    PLOT_X
        TAB
        LSRA
        LSRA
        STAA    PLOT_BYTE
        ANDB    #$03
        STAB    PLOT_SHIFT
        LDAA    PLOT_Y
        ASLA
        TAB
        LDX     #screen_row_ptrs
        ABX
        LDD     0,X
        STD     WORK_ADDR
        LDAB    PLOT_BYTE
        LDX     WORK_ADDR
        ABX
        LDAA    0,X
        LDAB    PLOT_SHIFT
        LDX     #pixel_right_shifts
        ABX
        LDAB    0,X
game_get_pixel_shift = *
        TSTB
        BEQ     game_get_pixel_mask
        LSRA
        DECB
        BRA     game_get_pixel_shift
game_get_pixel_mask = *
        ANDA    #$03
        CMPA    #BACKGROUND_COLOR
        BNE     game_get_pixel_non_background
        CLRA
        RTS
game_get_pixel_non_background = *
        ; Green is a valid alien color but has numeric value zero. Return a
        ; nonzero sentinel so collision callers still recognize it as lit.
        TSTA
        BNE     game_get_pixel_lit
        LDAA    #$01
game_get_pixel_lit = *
        RTS

game_plot_pixel = *
        LDAA    PLOT_X
        TAB
        LSRA
        LSRA
        STAA    PLOT_BYTE
        ANDB    #$03
        STAB    PLOT_SHIFT
        LDAB    PLOT_SHIFT
        LDX     #pixel_clear_masks
        ABX
        LDAA    0,X
        STAA    PLOT_MASK
        LDAA    PLOT_SHIFT
        ASLA
        ASLA
        ADDA    PLOT_COLOR
        TAB
        LDX     #pixel_color_table
        ABX
        LDAA    0,X
        STAA    PLOT_ENCODED
        LDAA    PLOT_Y
        ASLA
        TAB
        LDX     #screen_row_ptrs
        ABX
        LDD     0,X
        STD     WORK_ADDR
        LDAB    PLOT_BYTE
        LDX     WORK_ADDR
        ABX
        LDAA    0,X
        ANDA    PLOT_MASK
        ORAA    PLOT_ENCODED
        STAA    0,X
        RTS

; Formation movement, descent, shield removal, and player collision.
game_invader_update = *
        INC     GAME_INVADER_TICK
        LDAA    ALIEN_COUNT
        CMPA    #MARCH_MIN
        BCC     game_invader_check_tick
        LDAA    #MARCH_MIN
game_invader_check_tick = *
        CMPA    GAME_INVADER_TICK
        BHI     game_invader_done
        TST     FORMATION_BUSY
        BNE     game_invader_done
        TST     ROW_KILLED
        BPL     game_invader_done
        CLR     GAME_INVADER_TICK
        LDAA    GAME_INVADER_X
        STAA    FORMATION_OLD_X
        LDAB    GAME_INVADER_Y
        STAB    FORMATION_OLD_Y
        TST     GAME_INVADER_DIR
        BEQ     game_invader_left
        ADDA    ALIEN_RIGHT
        CMPA    #SHIP_MAX_X
        BCC     game_invader_edge
        INC     GAME_INVADER_X
        BRA     game_begin_formation_update
game_invader_left = *
        ADDA    ALIEN_LEFT
        BEQ     game_invader_edge
        DEC     GAME_INVADER_X
        BRA     game_begin_formation_update
game_invader_edge = *
        LDAA    GAME_INVADER_DIR
        EORA    #1
        STAA    GAME_INVADER_DIR
        JSR     game_begin_formation_update
        JMP     game_invader_descend
game_invader_done = *
        RTS

game_begin_formation_update = *
        LDAA    GAME_ANIM
        STAA    FORMATION_OLD_ANIM
        EORA    #1
        STAA    GAME_ANIM
        STAA    FORMATION_NEW_ANIM
        LDAA    #1
        STAA    FORMATION_BUSY
        LDAA    #ALIEN_ROWS-1
        STAA    FORMATION_ROW
        RTS

game_begin_formation_animation = *
        LDAA    GAME_INVADER_X
        STAA    FORMATION_OLD_X
        LDAA    GAME_INVADER_Y
        STAA    FORMATION_OLD_Y
        BRA     game_begin_formation_update

game_invader_descend = *
        LDAA    GAME_INVADER_Y
        ADDA    #$07
        STAA    GAME_INVADER_Y
        CMPA    #$20
        BCS     game_invader_player_level
        LDAA    GAME_SHIELDS_ACTIVE
        BEQ     game_invader_player_level

        CLR     GAME_SHIELDS_ACTIVE
        LDAA    #$01
        STAA    SHIELD_CLEAR
game_invader_player_level = *
        LDAA    GAME_INVADER_Y
        CMPA    #63                    ; the next descent would cross the ground
        BCC     game_invader_invasion
        ADDA    #28+5                  ; bottom-row exclusive end
        CMPA    #PLAYER_Y
        BLS     game_invader_descend_done
        LDX     #ALIEN_LIVE+44
        LDAA    GAME_INVADER_X
        LDAB    #ALIEN_COLUMNS
game_invader_player_col = *
        ; For a live column, the pixel origin is in screen range after adding its pitch.
        TST     0,X
        BEQ     game_invader_player_next
        SUBA    GAME_PLAYER_X
        ADDA    #SHIP_WIDTH-1
        CMPA    #2*SHIP_WIDTH-1
        BCS     game_invader_invasion
        SUBA    #SHIP_WIDTH-1
        ADDA    GAME_PLAYER_X
game_invader_player_next = *
        ADDA    #ALIEN_PITCH
        INX
        DECB
        BNE     game_invader_player_col
game_invader_descend_done = *
        RTS
game_invader_invasion = *
        JMP     game_lose_life

game_lose_life = *
        LDAA    GAME_LIVES
        BEQ     game_set_game_over
        DECA
        STAA    GAME_LIVES
        BEQ     game_set_game_over

        JSR     game_reset_formation
        CLRA
        STAA    GAME_INVADER_TICK
        STAA    FORMATION_BUSY
        STAA    FORMATION_ROW
        STAA    GAME_BULLET_ACTIVE
        STAA    GAME_ALIEN_SHOT_ACTIVE
        LDAA    #PLAYER_START_X
        STAA    GAME_PLAYER_X
        RTS

game_set_game_over = *
        LDAA    #$01
        STAA    GAME_OVER
        CLRA
        STAA    GAME_BULLET_ACTIVE
        STAA    GAME_ALIEN_SHOT_ACTIVE
        STAA    GAME_BONUS_ACTIVE
        STAA    GAME_TICK
        STAA    FORMATION_BUSY
        JSR     game_draw_game_over
        CLR     DRAW_BULLET_ACTIVE
        CLR     DRAW_SHOT_ACTIVE
        CLR     DRAW_BONUS_ACTIVE
        CLR     ROW_READY
        JMP     game_resume_next_field

; Replace the playfield with a visible restart prompt. The 4x5 font is drawn
; one CG3 pixel at a time because this path runs once per game over and keeps
; the normal sprite renderer unchanged.
game_draw_game_over = *
        LDAA    #$01
        STAA    BEAM_TRANSITION
        JSR     game_clear_screen

        LDAA    #$03                    ; red GAME OVER
        STAA    WORK_COLOR
        LDAA    #$13                    ; centered 9-character title
        STAA    WORK_XBYTE
        LDAA    #$18
        STAA    WORK_Y
        LDAA    #$02                    ; two-pixel scale
        STAA    WORK_WIDTH
        LDAA    #$09
        STAA    WORK_TEMP2
        LDX     #game_over_text
        STX     WORK_ROW_PTR
        JSR     game_draw_text

        LDAA    #$01                    ; yellow restart instruction
        STAA    WORK_COLOR
        LDAA    #$09
        STAA    WORK_XBYTE
        LDAA    #$32
        STAA    WORK_Y
        LDAA    #$01                    ; one-pixel scale, 22 characters
        STAA    WORK_WIDTH
        LDAA    #$16
        STAA    WORK_TEMP2
        LDX     #game_over_instruction_text
        STX     WORK_ROW_PTR
        JSR     game_draw_text
        LDAA    #BEAM_IDLE
        STAA    BEAM_ZONE
        CLR     BEAM_TRANSITION
        RTS

; Draw a fixed-width 4x5 word. WORK_ROW_PTR points to a table of glyph
; pointers; WORK_XBYTE/WORK_Y are the origin, WORK_WIDTH is 1 or 2, and
; WORK_TEMP2 is the number of glyphs.
game_draw_text = *
        CLR     ROW_PASS
        LDAA    WORK_Y
        CMPA    #48
        BCC     game_draw_text_char
        INC     ROW_PASS
game_draw_text_char = *
        LDX     WORK_ROW_PTR
        LDD     0,X
        STD     WORK_SPRITE
        INX
        INX
        STX     WORK_ROW_PTR
        CLRA
        STAA    WORK_ROW
game_draw_text_row = *
        JSR     game_wait_text_window
        LDX     WORK_SPRITE
        LDAA    0,X
        INX
        STX     WORK_SPRITE
        STAA    WORK_SHAPE
        LDAA    #$08
        STAA    WORK_TEMP
        CLRA
        STAA    WORK_COL
game_draw_text_col = *
        LDAA    WORK_SHAPE
        ANDA    WORK_TEMP
        BEQ     game_draw_text_skip_pixel

        LDAA    WORK_WIDTH
        CMPA    #$02
        BNE     game_draw_text_x_one
        LDAA    WORK_COL
        ASLA
        ADDA    WORK_XBYTE
        BRA     game_draw_text_x_ready
game_draw_text_x_one = *
        LDAA    WORK_XBYTE
        ADDA    WORK_COL
game_draw_text_x_ready = *
        STAA    PLOT_X

        LDAA    WORK_WIDTH
        CMPA    #$02
        BNE     game_draw_text_y_one
        LDAA    WORK_ROW
        ASLA
        ADDA    WORK_Y
        BRA     game_draw_text_y_ready
game_draw_text_y_one = *
        LDAA    WORK_Y
        ADDA    WORK_ROW
game_draw_text_y_ready = *
        STAA    PLOT_Y
        LDAA    WORK_COLOR
        STAA    PLOT_COLOR
        JSR     game_draw_text_pixel

game_draw_text_skip_pixel = *
        LDAA    WORK_TEMP
        LSRA
        STAA    WORK_TEMP
        INC     WORK_COL
        LDAA    WORK_COL
        CMPA    #$04
        BCS     game_draw_text_col
        INC     WORK_ROW
        LDAA    WORK_ROW
        CMPA    #$05
        BCS     game_draw_text_row

        LDAA    WORK_WIDTH
        CMPA    #$02
        BNE     game_draw_text_advance_one
        LDAA    WORK_XBYTE
        ADDA    #$0A
        STAA    WORK_XBYTE
        BRA     game_draw_text_advance_done
game_draw_text_advance_one = *
        INC     WORK_XBYTE
        INC     WORK_XBYTE
        INC     WORK_XBYTE
        INC     WORK_XBYTE
        INC     WORK_XBYTE
game_draw_text_advance_done = *
        DEC     WORK_TEMP2
        BEQ     game_draw_text_done
        JMP     game_draw_text_char
game_draw_text_done = *
        RTS

; A doubled glyph row can plot 16 pixels. Reserve 3,000 E-clocks for it.
game_wait_text_window = *
        JSR     game_beam_poll
        TST     ROW_PASS
        BEQ     game_wait_lower_text
        SUBD    #BEAM_MIDDLE
        BCC     game_wait_text_ready
        ADDD    #BEAM_MIDDLE
        SUBD    #BEAM_VBLANK-3000
        BCC     game_wait_text_window
        BRA     game_wait_text_ready
game_wait_lower_text = *
        SUBD    #BEAM_MIDDLE-3000
        BCC     game_wait_text_window
game_wait_text_ready = *
        LDAA    ROW_PASS
        STAA    BEAM_ZONE
        RTS

game_draw_text_pixel = *
        LDAA    WORK_WIDTH
        CMPA    #$02
        BNE     game_draw_text_pixel_one
        JSR     game_plot_pixel
        LDAA    PLOT_X
        INCA
        STAA    PLOT_X
        JSR     game_plot_pixel
        LDAA    PLOT_X
        DECA
        STAA    PLOT_X
        LDAA    PLOT_Y
        INCA
        STAA    PLOT_Y
        JSR     game_plot_pixel
        LDAA    PLOT_X
        INCA
        STAA    PLOT_X
        JSR     game_plot_pixel
        RTS
game_draw_text_pixel_one = *
        JSR     game_plot_pixel
        RTS

game_rng_next = *
        LDAA    GAME_RNG
        LSRA
        BCC     game_rng_store
        EORA    #$B8
game_rng_store = *
        STAA    GAME_RNG
        RTS

; Bonus ship timer and horizontal flight.
game_bonus_update = *
        LDAA    GAME_BONUS_ACTIVE
        BEQ     game_bonus_wait
        INC     GAME_BONUS_TICK
        LDAA    GAME_BONUS_TICK
        BITA    #BONUS_STEP-1
        BNE     game_bonus_done
        LDAA    GAME_BONUS_DIR
        BEQ     game_bonus_left
        LDAA    GAME_BONUS_X
        CMPA    #SHIP_MAX_X
        BCC     game_bonus_remove
        INCA
        STAA    GAME_BONUS_X
        RTS
game_bonus_left = *
        LDAA    GAME_BONUS_X
        BEQ     game_bonus_remove
        DECA
        STAA    GAME_BONUS_X
        RTS
game_bonus_remove = *
        CLR     GAME_BONUS_TICK
        CLR     GAME_BONUS_ACTIVE
game_bonus_done = *
        RTS
game_bonus_wait = *
        INC     GAME_BONUS_TICK
        LDAA    GAME_BONUS_TICK
        CMPA    #$C0
        BCS     game_bonus_done
        JSR     game_rng_next
        LDAA    GAME_RNG
        BITA    #$01
        BEQ     game_bonus_start_right
        LDAA    #SHIP_MAX_X
        STAA    GAME_BONUS_X
        CLRA
        STAA    GAME_BONUS_DIR
        BRA     game_bonus_start
game_bonus_start_right = *
        CLRA
        STAA    GAME_BONUS_X
        LDAA    #$01
        STAA    GAME_BONUS_DIR
game_bonus_start = *
        CLRA
        STAA    GAME_BONUS_TICK
        LDAA    #$01
        STAA    GAME_BONUS_ACTIVE
        RTS

; An alien row's vertical offsets and live-array row pointers.
formation_row_offsets = *
        DB      $00,$07,$0E,$15,$1C
alien_column_offsets = *
        DB      0,10,20,30,40,50,60,70,80,90,100
alien_row_ptrs = *
        DW      ALIEN_LIVE,ALIEN_LIVE+11,ALIEN_LIVE+22
        DW      ALIEN_LIVE+33,ALIEN_LIVE+44

; First byte per line is an XOR mask relative to blue because the previous
; alien can share that byte. Bytes two and three are pre-colored over blue.
; Aligned sprites use two pre-colored bytes with no shared pixels.
; Each four-pointer group contains the X phases of one animation frame.
alien_sprite_ptrs = *
        DW      alien_top_0_p0,alien_top_0_p1,alien_top_0_p2,alien_top_0_p3
        DW      alien_top_1_p0,alien_top_1_p1,alien_top_1_p2,alien_top_1_p3
        DW      alien_mid_0_p0,alien_mid_0_p1,alien_mid_0_p2,alien_mid_0_p3
        DW      alien_mid_1_p0,alien_mid_1_p1,alien_mid_1_p2,alien_mid_1_p3
        DW      alien_bottom_0_p0,alien_bottom_0_p1,alien_bottom_0_p2,alien_bottom_0_p3
        DW      alien_bottom_1_p0,alien_bottom_1_p1,alien_bottom_1_p2,alien_bottom_1_p3
alien_hit_ptrs = *
        DW      alien_top_0_hit,alien_top_1_hit
        DW      alien_mid_0_hit,alien_mid_1_hit
        DW      alien_bottom_0_hit,alien_bottom_1_hit
sprite_hit_bits = *
        DB      $80,$40,$20,$10,$08,$04,$02,$01
player_sprite_ptrs = *
        DW      player_p0,player_p1,player_p2,player_p3
bullet_sprite_ptrs = *
        DW      player_bullet_p0,player_bullet_p1,player_bullet_p2,player_bullet_p3
bonus_sprite_ptrs = *
        DW      bonus_0_p0,bonus_0_p1,bonus_0_p2,bonus_0_p3
        DW      bonus_1_p0,bonus_1_p1,bonus_1_p2,bonus_1_p3
digit_ptrs = *
        DW      digit_0,digit_1,digit_2,digit_3,digit_4
        DW      digit_5,digit_6,digit_7,digit_8,digit_9
        INCLUDE sprites-8x8.inc

; Five-row, four-column font used only by the game-over overlay.
font_G = *
        DB      $0F,$08,$0B,$09,$0F
font_A = *
        DB      $06,$09,$0F,$09,$09
font_M = *
        DB      $09,$0F,$0F,$09,$09
font_E = *
        DB      $0F,$08,$0E,$08,$0F
font_SPACE = *
        DB      $00,$00,$00,$00,$00
font_O = *
        DB      $06,$09,$09,$09,$06
font_V = *
        DB      $09,$09,$09,$06,$06
font_R = *
        DB      $0E,$09,$0E,$0A,$09
font_P = *
        DB      $0E,$09,$0E,$08,$08
font_S = *
        DB      $0F,$08,$06,$01,$0F
font_C = *
        DB      $07,$08,$08,$08,$07
font_T = *
        DB      $0F,$06,$06,$06,$06
font_L = *
        DB      $08,$08,$08,$08,$0F

game_over_text = *
        DW      font_G,font_A,font_M,font_E,font_SPACE
        DW      font_O,font_V,font_E,font_R
game_over_instruction_text = *
        DW      font_P,font_R,font_E,font_S,font_S,font_SPACE
        DW      font_S,font_P,font_A,font_C,font_E,font_SPACE
        DW      font_T,font_O,font_SPACE
        DW      font_R,font_E,font_S,font_T,font_A,font_R,font_T

calibration_text = *
        DW      font_C,font_A,font_L

pixel_clear_masks = *
        DB      $3F,$CF,$F3,$FC
pixel_right_shifts = *
        DB      $06,$04,$02,$00



; Single-pixel encodings indexed by pixel position, then color.
pixel_color_table = *
        DB      $00,$40,$80,$C0
        DB      $00,$10,$20,$30
        DB      $00,$04,$08,$0C
        DB      $00,$01,$02,$03

; Each row is a 32-byte CG3 scanline. The table keeps address generation
; explicit and avoids relying on undocumented VDG page behavior.
screen_row_ptrs = *
        DW      $4000,$4020,$4040,$4060,$4080,$40A0,$40C0,$40E0
        DW      $4100,$4120,$4140,$4160,$4180,$41A0,$41C0,$41E0
        DW      $4200,$4220,$4240,$4260,$4280,$42A0,$42C0,$42E0
        DW      $4300,$4320,$4340,$4360,$4380,$43A0,$43C0,$43E0
        DW      $4400,$4420,$4440,$4460,$4480,$44A0,$44C0,$44E0
        DW      $4500,$4520,$4540,$4560,$4580,$45A0,$45C0,$45E0
        DW      $4600,$4620,$4640,$4660,$4680,$46A0,$46C0,$46E0
        DW      $4700,$4720,$4740,$4760,$4780,$47A0,$47C0,$47E0
        DW      $4800,$4820,$4840,$4860,$4880,$48A0,$48C0,$48E0
        DW      $4900,$4920,$4940,$4960,$4980,$49A0,$49C0,$49E0
        DW      $4A00,$4A20,$4A40,$4A60,$4A80,$4AA0,$4AC0,$4AE0
        DW      $4B00,$4B20,$4B40,$4B60,$4B80,$4BA0,$4BC0,$4BE0
