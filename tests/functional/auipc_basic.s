// AUIPC Basic Test
// AUIPC computes rd = PC + (imm20 << 12). It is the only instruction that
// feeds the PC into the ALU's first operand, so this test checks both the
// PC-as-op1 path and the U-type immediate path.
//
// The destination registers are pre-loaded with sentinels: on a core where
// AUIPC is decoded as a silent NOP, rd is never written, so the sentinel
// survives and the comparison below fails (the intended "red" evidence).
//
// Instruction memory starts at address 0 and tests load at PC 0, so the
// expected AUIPC result is just the byte offset of the AUIPC instruction
// (resolved here through a label, which the assembler turns into that offset).

.text
.globl _start

_start:
    li t0, 0x111                // sentinel for AUIPC #1 result
    li t1, 0x222                // sentinel for AUIPC #2 result

    // === Test 1: AUIPC with imm 0 -> rd = PC ===
auipc_a:
    auipc t0, 0                 // t0 = PC(auipc_a) + (0 << 12) = auipc_a
    li t2, auipc_a              // t2 = expected address of auipc_a
    bne t0, t2, fail

    // === Test 2: AUIPC with imm 1 -> rd = PC + 0x1000 ===
auipc_b:
    auipc t1, 1                 // t1 = PC(auipc_b) + (1 << 12) = auipc_b + 0x1000
    li t3, auipc_b              // t3 = auipc_b
    lui t4, 1                   // t4 = 1 << 12 = 0x1000
    add t3, t3, t4              // t3 = auipc_b + 0x1000 (expected)
    bne t1, t3, fail

pass:
    li x31, 0xAA                // Signature: PASS
    ebreak

fail:
    li x31, 0xFF                // Signature: FAIL
    ebreak
