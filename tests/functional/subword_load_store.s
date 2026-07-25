// Sub-word Load/Store Semantics Test
//
// Covers the RV32I sub-word memory instructions: SB, SH, LB, LH, LBU, LHU.
// Every access here is naturally aligned, so this test asserts pure ISA
// semantics with no reliance on the core's misaligned-access policy (that is
// pinned separately by subword_align_policy.s).
//
// What it checks:
//   1. SB writes exactly one byte lane and leaves the other three untouched.
//   2. SH writes exactly one halfword lane and leaves the other one untouched.
//   3. SB/SH take only the low 8/16 bits of the source register.
//   4. LB/LBU read every byte lane, with LB sign-extending and LBU zero-extending.
//   5. LH/LHU read both halfword lanes, with the 0x8000 sign boundary covered.
//   6. LW still returns the whole word.
//
// Base address 256 is inside D-RAM ([0, 32768)) and word-aligned.

.text
.globl _start

_start:
    li x1, 256                  // base word address (D-RAM, word-aligned)

    // ================================================================
    // 1. SB writes exactly one byte lane
    // ================================================================
    li x2, 0xFFFFFFFF           // all-ones background
    li x3, 0x11                 // byte payload

    sw  x2, 0(x1)
    sb  x3, 0(x1)
    lw  x4, 0(x1)
    li  x5, 0xFFFFFF11
    bne x4, x5, fail

    sw  x2, 0(x1)
    sb  x3, 1(x1)
    lw  x4, 0(x1)
    li  x5, 0xFFFF11FF
    bne x4, x5, fail

    sw  x2, 0(x1)
    sb  x3, 2(x1)
    lw  x4, 0(x1)
    li  x5, 0xFF11FFFF
    bne x4, x5, fail

    sw  x2, 0(x1)
    sb  x3, 3(x1)
    lw  x4, 0(x1)
    li  x5, 0x11FFFFFF
    bne x4, x5, fail

    // A byte store must not spill into the neighbouring word either.
    li  x6, 0x5A5A5A5A
    sw  x6, 4(x1)
    sw  x2, 0(x1)
    sb  x3, 0(x1)
    lw  x7, 4(x1)
    bne x7, x6, fail

    // ================================================================
    // 2. SH writes exactly one halfword lane
    // ================================================================
    li  x8, 0x1234

    sw  x2, 0(x1)
    sh  x8, 0(x1)
    lw  x4, 0(x1)
    li  x5, 0xFFFF1234
    bne x4, x5, fail

    sw  x2, 0(x1)
    sh  x8, 2(x1)
    lw  x4, 0(x1)
    li  x5, 0x1234FFFF
    bne x4, x5, fail

    // ================================================================
    // 3. SB/SH ignore the upper bits of the source register
    // ================================================================
    li  x9, 0xABCD1234

    sw  x2, 0(x1)
    sh  x9, 0(x1)
    lw  x4, 0(x1)
    li  x5, 0xFFFF1234
    bne x4, x5, fail

    sw  x2, 0(x1)
    sb  x9, 0(x1)
    lw  x4, 0(x1)
    li  x5, 0xFFFFFF34
    bne x4, x5, fail

    // ================================================================
    // 4. LB / LBU on every byte lane
    //    word = 0x807FFF01 -> b0=0x01 b1=0xFF b2=0x7F b3=0x80
    //    0x80 and 0xFF are the sign-extension boundary cases.
    // ================================================================
    li  x10, 0x807FFF01
    sw  x10, 0(x1)

    lb  x11, 0(x1)              // 0x01 -> positive, same either way
    li  x12, 0x00000001
    bne x11, x12, fail
    lbu x11, 0(x1)
    bne x11, x12, fail

    lb  x11, 1(x1)              // 0xFF -> -1
    li  x12, 0xFFFFFFFF
    bne x11, x12, fail
    lbu x11, 1(x1)              // 0xFF -> 255
    li  x12, 0x000000FF
    bne x11, x12, fail

    lb  x11, 2(x1)              // 0x7F -> largest positive byte
    li  x12, 0x0000007F
    bne x11, x12, fail
    lbu x11, 2(x1)
    bne x11, x12, fail

    lb  x11, 3(x1)              // 0x80 -> -128
    li  x12, 0xFFFFFF80
    bne x11, x12, fail
    lbu x11, 3(x1)              // 0x80 -> 128
    li  x12, 0x00000080
    bne x11, x12, fail

    // ================================================================
    // 5. LH / LHU on both halfword lanes
    //    word = 0x80007FFF -> h0=0x7FFF (positive), h1=0x8000 (negative)
    // ================================================================
    li  x13, 0x80007FFF
    sw  x13, 0(x1)

    lh  x14, 0(x1)              // 0x7FFF -> largest positive halfword
    li  x15, 0x00007FFF
    bne x14, x15, fail
    lhu x14, 0(x1)
    bne x14, x15, fail

    lh  x14, 2(x1)              // 0x8000 -> -32768
    li  x15, 0xFFFF8000
    bne x14, x15, fail
    lhu x14, 2(x1)              // 0x8000 -> 32768
    li  x15, 0x00008000
    bne x14, x15, fail

    // ================================================================
    // 6. LW is untouched by the new decode
    // ================================================================
    lw  x16, 0(x1)
    bne x16, x13, fail

pass:
    li x31, 0xAA                // Signature: PASS
    ebreak

fail:
    li x31, 0xFF                // Signature: FAIL
    ebreak
