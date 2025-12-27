j _start

.include "lib/core.s"
.include "lib/math.s"

.text
.globl _start

_start:
    li sp, 0x2000
    .math_mode fast
    
    # Test 1: Regular division (Power of two optimization)
    li s0, 0x12345678
    li s1, 16
    div a0, s0, s1
    
    # Test 2: Early exit case (dividend < divisor)
    li s0, 10
    li s1, 100
    div a1, s0, s1
    
    li x31, 0xAA
    ebreak
