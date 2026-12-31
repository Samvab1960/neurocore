.section .text.init
.global _start

_start:
    la sp, _stack_top

    la t0, __bss_start
    la t1, __bss_end
bss_clear:
    bge t0, t1, bss_done
    sw zero, 0(t0)
    addi t0, t0, 4
    j bss_clear
bss_done:

    jal ra, main

    lui t0, 0xFFFF0
    sw a0, 0x030(t0)

    ecall

halt_loop:
    j halt_loop
