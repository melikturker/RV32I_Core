j _start
# Math Library Test: Modulo
# Verified with signature-based testing

.include "../../lib/core.s"
.include "../../lib/math.s"

.text
.globl _start

_start:
    # Initialize stack pointer
    li sp, 0x2000

    # Test 1: 100 % 3 = 1
    modi s0, 100, 3
    li   t0, 1
    bne  s0, t0, fail

    # Test 2: 17 % 5 = 2
    modi s0, 17, 5
    li   t0, 2
    bne  s0, t0, fail

    # Test 3: 256 % 16 = 0
    modi s0, 256, 16
    li   t0, 0
    bne  s0, t0, fail

    # Test 4: Modulo by zero safety (returns dividend)
    modi s0, 123, 0
    li   t0, 123
    bne  s0, t0, fail

pass:
    addi x31, x0, 0xAA   # Signature: PASS
    ebreak

fail:
    addi x31, x0, 0xFF   # Signature: FAIL
    ebreak
