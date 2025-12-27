j _start
# Math Library Test: Multiplication
# Verified with signature-based testing

.include "../../lib/core.s"
.include "../../lib/math.s"

.text
.globl _start

_start:
    # Initialize stack pointer (safe distance from code/data)
    li sp, 0x2000

    # Test 1: 7 * 8 = 56
    muli s0, 7, 8
    li   t0, 56
    bne  s0, t0, fail

    # Test 2: 12 * 10 = 120
    muli s0, 12, 10
    li   t0, 120
    bne  s0, t0, fail

    # Test 3: Negative multiplication: (-5) * 4 = -20
    muli s0, -5, 4
    li   t0, -20
    bne  s0, t0, fail

    # Test 4: Reg-Reg multiplication: 15 * 15 = 225
    li   s1, 15
    li   s2, 15
    mul  s0, s1, s2
    li   t0, 225
    bne  s0, t0, fail

pass:
    addi x31, x0, 0xAA   # Signature: PASS
    ebreak

fail:
    addi x31, x0, 0xFF   # Signature: FAIL
    ebreak
