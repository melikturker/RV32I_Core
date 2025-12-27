j _start

.include "lib/core.s"
.include "lib/math.s"

.text
.globl _start

_start:
    li sp, 0x2000
    .math_mode booth
    li s0, 0x12345678
    li s1, 0x7FFF
    mul a0, s0, s1
    
    li x31, 0xAA
    ebreak
