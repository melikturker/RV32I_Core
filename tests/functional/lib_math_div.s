j _start
# Math Library Test: Division
# Verified with signature-based testing

.include "../../lib/core.s"
.include "../../lib/math.s"

.text
.globl _start

_start:
    # Initialize stack pointer
    li sp, 0x2000

    # Test 1: 100 / 3 = 33
    divi s0, 100, 3
    li   t0, 33
    bne  s0, t0, fail

    # Test 2: 256 / 16 = 16
    divi s0, 256, 16
    li   t0, 16
    bne  s0, t0, fail

    # Test 3: Small / Large = 0
    muli s1, 7, 1    # Get 7 in reg
    divi s0, s1, 8
    li   t0, 0
    bne  s0, t0, fail

    # Test 4: Division by zero safety (returns 0)
    divi s0, 100, 0
    li   t0, 0
    bne  s0, t0, fail

pass:
    addi x31, x0, 0xAA   # Signature: PASS
    ebreak

fail:
    addi x31, x0, 0xFF   # Signature: FAIL
    ebreak
