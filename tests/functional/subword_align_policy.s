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
    // 1a. LW ignores address[1:0] -- all four offsets read the same word
    // ================================================================
    li  x2, 0xA1B2C3D4
    sw  x2, 0(x1)

    lw  x3, 0(x1)
    bne x3, x2, fail
    lw  x3, 1(x1)
    bne x3, x2, fail
    lw  x3, 2(x1)
    bne x3, x2, fail
    lw  x3, 3(x1)
    bne x3, x2, fail

    // ================================================================
    // 1b. SW ignores address[1:0] -- all four offsets write the same word,
    //     and none of them may disturb the neighbouring word.
    // ================================================================
    li  x4, 0x0BADF00D
    sw  x4, 4(x1)               // guard word: must never move

    li  x5, 0x11111111
    sw  x5, 0(x1)
    lw  x3, 0(x1)
    bne x3, x5, fail

    li  x5, 0x22222222
    sw  x5, 1(x1)
    lw  x3, 0(x1)
    bne x3, x5, fail

    li  x5, 0x33333333
    sw  x5, 2(x1)
    lw  x3, 0(x1)
    bne x3, x5, fail

    li  x5, 0x44444444
    sw  x5, 3(x1)
    lw  x3, 0(x1)
    bne x3, x5, fail

    lw  x3, 4(x1)               // guard word untouched by all four stores
    bne x3, x4, fail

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
