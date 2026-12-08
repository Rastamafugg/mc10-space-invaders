; Standalone MC-10 CG3 one-bit audio experiment.
; A high-rate output-compare ISR emits a phase-accumulator square wave while
; foreground code runs with interrupts enabled. This is not the game engine.

        NAM     MC10-AUDIO-EXPERIMENT
        CPU     6803
        OUTPUT  HEX

VIDEO_MODE      EQU     $BFFF
CG3_GYBR        EQU     $24
SOUND_HIGH      EQU     $A4
SCREEN          EQU     $4000
SCREEN_END      EQU     $4C00
TIMER_CSR       EQU     $0008
TIMER_COUNTER   EQU     $0009
TIMER_COMPARE   EQU     $000B
PORT2_DDR       EQU     $0001
PORT2           EQU     $0003
OCF_VECTOR      EQU     $4206

; 0.895 MHz / 160 ~= 5,593 output samples/s on the NTSC timing model.
; The steps produce approximately 437 Hz and 524 Hz. PAL clock and physical
; audio rates must be measured rather than inferred from the NTSC model.
SAMPLE_PERIOD   EQU     $00A0
LOW_STEP        EQU     $14
HIGH_STEP       EQU     $18

; MC6803 internal direct-page RAM. The stack ends below these bytes.
AUDIO_PHASE     EQU     $00E0
AUDIO_STEP      EQU     $00E1
AUDIO_EVENTS_H  EQU     $00E2
AUDIO_EVENTS_L  EQU     $00E3
AUDIO_LAST      EQU     $00E4
AUDIO_FOREGROUND EQU    $00E5

        *       = $5000

start = *
        SEI
        LDS     #$00DF
        LDAA    #CG3_GYBR
        STAA    VIDEO_MODE

        ; Initialize all 3 KiB before installing the OCF vector, which lives
        ; inside the CG3 surface. The red top half and blue bottom half give
        ; a static witness that audio writes preserve the display mode.
        LDX     #SCREEN
audio_clear_loop = *
        LDAA    #$FF
        STAA    0,X
        INX
        CPX     #$4600
        BCS     audio_clear_loop
audio_blue_loop = *
        LDAA    #$AA
        STAA    0,X
        INX
        CPX     #SCREEN_END
        BCS     audio_blue_loop

        CLRA
        STAA    AUDIO_PHASE
        STAA    AUDIO_EVENTS_H
        STAA    AUDIO_EVENTS_L
        STAA    AUDIO_FOREGROUND
        LDAA    #CG3_GYBR
        STAA    AUDIO_LAST
        LDAA    #LOW_STEP
        STAA    AUDIO_STEP

        LDAA    #$7E                    ; JMP extended at ROM OCF vector
        STAA    OCF_VECTOR
        LDX     #audio_isr
        STX     OCF_VECTOR+1

        LDAA    #$01                    ; P2.0 marks ISR execution on a scope
        STAA    PORT2_DDR
        CLR     PORT2
        LDAA    TIMER_CSR               ; acknowledge any stale compare flag
        LDD     TIMER_COUNTER
        ADDD    #SAMPLE_PERIOD
        STD     TIMER_COMPARE
        LDAA    #$08                    ; output-compare interrupt enable
        STAA    TIMER_CSR
        CLI

audio_main_loop = *
        ; Event high bit 3 changes every 8 * 256 samples, about 0.37 s on
        ; the NTSC model. The step is one byte, so the ISR sees either pitch
        ; without a multi-byte state transition or a long SEI interval.
        LDAA    AUDIO_EVENTS_H
        BITA    #$08
        BEQ     audio_low_note
        LDAA    #HIGH_STEP
        BRA     audio_set_note
audio_low_note = *
        LDAA    #LOW_STEP
audio_set_note = *
        STAA    AUDIO_STEP
        INC     AUDIO_FOREGROUND         ; proof that foreground keeps running
        BRA     audio_main_loop

audio_isr = *
        LDAA    #$01
        STAA    PORT2
        LDAA    TIMER_CSR               ; read before compare register
        LDD     TIMER_COMPARE
        ADDD    #SAMPLE_PERIOD          ; preserve cadence across ISR latency
        STD     TIMER_COMPARE

        LDAA    AUDIO_PHASE
        ADDA    AUDIO_STEP
        STAA    AUDIO_PHASE
        ANDA    #$80
        ORAA    #CG3_GYBR               ; $24 or $A4, never change CG3 mode
        STAA    VIDEO_MODE
        STAA    AUDIO_LAST

        INC     AUDIO_EVENTS_L
        BNE     audio_isr_done
        INC     AUDIO_EVENTS_H
audio_isr_done = *
        CLR     PORT2
        RTI
