j _start
# Math Library Test: Power (Exponentiation)
# Verified with signature-based testing

.include "../../lib/core.s"
.include "../../lib/math.s"

.text
.globl _start

_start:
    # Initialize stack pointer
    li sp, 0x2000

    # Test 1: 2 ^ 10 = 1024
    powi s0, 2, 10
    li   t0, 1024
    bne  s0, t0, fail

    # Test 2: 3 ^ 4 = 81
    powi s0, 3, 4
    li   t0, 81
    bne  s0, t0, fail

    # Test 3: 5 ^ 0 = 1
    powi s0, 5, 0
    li   t0, 1
    bne  s0, t0, fail

    # Test 4: 1 ^ 100 = 1
    powi s0, 1, 100
    li   t0, 1
    bne  s0, t0, fail

pass:
    addi x31, x0, 0xAA   # Signature: PASS
    ebreak

fail:
    addi x31, x0, 0xFF   # Signature: FAIL
    ebreak
