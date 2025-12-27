j _start

.include "lib/core.s"
.include "lib/math.s"

.text
.globl _start

_start:
    li sp, 0x2000
    .math_mode naive
    li s0, 2
    li s1, 500
    pow a0, s0, s1
    
    li x31, 0xAA
    ebreak
