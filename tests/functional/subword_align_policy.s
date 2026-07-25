// Misaligned Access Policy Test
//
// This core has no trap environment, so misaligned data accesses are never
// reported -- they are defined away instead. This test pins that documented
// policy (see docs/ARCHITECTURE.md, "Alignment policy"):
//
//   * Word accesses (LW/SW) ignore address bits [1:0] entirely. The access is
//     silently redirected to the word that contains the address.
//   * Byte and halfword accesses use address bits [1:0] to select the lane
//     directly, so a halfword at addr[1:0] == 1 lies wholly inside one word and
//     behaves exactly as RISC-V specifies.
//   * A halfword at addr[1:0] == 3 would straddle two words. That case is
//     UNDEFINED in this core and is deliberately NOT exercised here.
//
// Base address 1024 is inside D-RAM ([0, 32768)) and word-aligned.

.text
.globl _start

_start:
    li x1, 1024

    // ================================================================
    // 1. Word accesses are silently aligned down
    // ================================================================
    li  x2, 0xA5A5A5A5
    sw  x2, 0(x1)
    lw  x3, 2(x1)               // reads the word at base
    bne x3, x2, fail

    li  x4, 0x5A5A5A5A
    sw  x4, 1(x1)               // writes the word at base
    lw  x5, 0(x1)
    bne x5, x4, fail

    // The neighbouring word must not have been dragged along.
    li  x6, 0x0BADF00D
    sw  x6, 4(x1)
    sw  x4, 3(x1)               // still the word at base
    lw  x7, 4(x1)
    bne x7, x6, fail

    // ================================================================
    // 2. A halfword at addr[1:0] == 1 lives inside one word: fully supported
    // ================================================================
    li  x8, 0xFFFFFFFF
    sw  x8, 0(x1)
    li  x9, 0x1234
    sh  x9, 1(x1)               // byte lanes 1..2
    lw  x10, 0(x1)
    li  x11, 0xFF1234FF
    bne x10, x11, fail

    lhu x12, 1(x1)
    li  x13, 0x00001234
    bne x12, x13, fail

    lh  x14, 1(x1)              // 0x1234 is positive, so LH matches LHU
    bne x14, x13, fail

    // A negative halfword in the same straddling-but-contained lane
    li  x15, 0x8001
    sw  x8, 0(x1)
    sh  x15, 1(x1)
    lh  x16, 1(x1)
    li  x17, 0xFFFF8001
    bne x16, x17, fail
    lhu x18, 1(x1)
    li  x19, 0x00008001
    bne x18, x19, fail

pass:
    li x31, 0xAA                // Signature: PASS
    ebreak

fail:
    li x31, 0xFF                // Signature: FAIL
    ebreak
