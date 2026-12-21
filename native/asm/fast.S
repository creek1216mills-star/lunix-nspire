@ Lunix 4.0 "Steel Tux" - ARM assembly helpers (ARMv5TE / ARM926EJ-S, TI-Nspire CX
@ and compatible with the ARMv7 core of the CX II in ARM state).
@ Preprocessed by nspire-as (.S), plain ARM state, no Thumb.

        .text
        .arm

@ void lx_memcpy(void *dst, const void *src, size_t n)
@ r0 = dst, r1 = src, r2 = n.  Copies words with ldm/stm (8 words per loop).
        .global lx_memcpy
        .type lx_memcpy, %function
lx_memcpy:
        cmp     r2, #32
        blo     lx_memcpy_bytes
        stmfd   sp!, {r4-r10, lr}
        mov     r3, r2, lsr #5          @ number of 32 byte blocks
lx_mc_blk:
        ldmia   r1!, {r4-r10, r12}
        stmia   r0!, {r4-r10, r12}
        subs    r3, r3, #1
        bne     lx_mc_blk
        and     r2, r2, #31
        ldmfd   sp!, {r4-r10, lr}
lx_memcpy_bytes:
        cmp     r2, #0
        bxeq    lr
lx_mc_tail:
        ldrb    r3, [r1], #1
        strb    r3, [r0], #1
        subs    r2, r2, #1
        bne     lx_mc_tail
        bx      lr

@ void lx_memset16(void *dst, uint16_t v, size_t count)
@ r0 = dst, r1 = 16-bit value, r2 = count of 16-bit cells (pixel fill).
        .global lx_memset16
        .type lx_memset16, %function
lx_memset16:
        orr     r1, r1, r1, lsl #16     @ duplicate to a 32-bit word
        cmp     r2, #16
        blo     lx_ms_half
        stmfd   sp!, {r4-r6}
        mov     r4, r1
        mov     r5, r1
        mov     r6, r1
lx_ms_loop:
        stmia   r0!, {r1, r4, r5, r6}   @ 16 bytes = 8 pixels per store
        stmia   r0!, {r1, r4, r5, r6}
        subs    r2, r2, #16
        cmp     r2, #16
        bhs     lx_ms_loop
        ldmfd   sp!, {r4-r6}
lx_ms_half:
        cmp     r2, #0
        bxeq    lr
lx_ms_tail:
        strh    r1, [r0], #2
        subs    r2, r2, #1
        bne     lx_ms_tail
        bx      lr

@ size_t lx_strlen(const char *s)
        .global lx_strlen
        .type lx_strlen, %function
lx_strlen:
        mov     r1, r0
lx_sl_loop:
        ldrb    r2, [r1], #1
        cmp     r2, #0
        bne     lx_sl_loop
        sub     r0, r1, r0
        sub     r0, r0, #1
        bx      lr

        .end
