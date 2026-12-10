// Illegal funct3 on LOAD / STORE: pin the documented degradation
//
// RV32I defines LOAD funct3 = 0,1,2,4,5 and STORE funct3 = 0,1,2. This core has
// no illegal-instruction trap, so the remaining encodings are not rejected:
//   * Load_Unit.v  -- funct3 = 3,6,7 degrade to a plain word load (LW): the
//                     whole word comes back, addr[1:0] is ignored, no extension.
//   * Store_Unit.v -- funct3 = 3..7 degrade to a plain word store (SW): all four
//                     byte enables set, data unshifted, addr[1:0] ignored.
// This test pins that behaviour so a refactor of either unit cannot quietly
// turn it into something else (a byte lane select, a partial byte-enable mask,
// a sign extension).
//
// The assembler refuses these encodings, so they are emitted with .word. The
// field layout is spelled out next to each one; check it against the RISC-V
// spec, not against the assembler.
//
// What discriminates:
//   * The loads use addr[1:0] = 0, 1 and 2 on a word whose four bytes all
//     differ and whose byte 0 and halfword 0 have their sign bits set. A
//     lane-select, a sub-word size or an extension changes the result.
//   * Each store targets a word pre-filled with 0xFFFFFFFF, at addr[1:0] =
//     3, 0, 1, 2, 3. A partial byte-enable mask leaves an 0xFF byte behind; a
//     lane shift moves the data. Only a full unshifted word store gives back
//     exactly 0x11223344.

.text
.globl _start

_start:
    li   x1, 0x200              // scratch area in D-RAM (words 0x200..0x217)
    li   x5, 0x80F1FE83         // bytes 80 F1 FE 83: every byte distinct
    sw   x5, 0(x1)

    // ================================================================
    // 1. Loads with funct3 = 3, 6, 7 return the whole word
    //    I-type: imm[11:0] | rs1 | funct3 | rd | 0000011
    // ================================================================
    .word 0x0000B103            // funct3=3: x2 <- 0(x1)
    bne  x2, x5, fail
    .word 0x0010E183            // funct3=6: x3 <- 1(x1), addr[1:0] = 1
    bne  x3, x5, fail
    .word 0x0020F203            // funct3=7: x4 <- 2(x1), addr[1:0] = 2
    bne  x4, x5, fail

    // ================================================================
    // 2. Stores with funct3 = 3..7 write the whole word, unshifted
    //    S-type: imm[11:5] | rs2 | rs1 | funct3 | imm[4:0] | 0100011
    // ================================================================
    li   x6, 0x11223344         // store data
    li   x7, -1                 // 0xFFFFFFFF fill
    sw   x7, 4(x1)
    sw   x7, 8(x1)
    sw   x7, 12(x1)
    sw   x7, 16(x1)
    sw   x7, 20(x1)

    .word 0x0060B3A3            // funct3=3: x6 -> 7(x1),  word 0x204, addr[1:0] = 3
    .word 0x0060C423            // funct3=4: x6 -> 8(x1),  word 0x208, addr[1:0] = 0
    .word 0x0060D6A3            // funct3=5: x6 -> 13(x1), word 0x20C, addr[1:0] = 1
    .word 0x0060E923            // funct3=6: x6 -> 18(x1), word 0x210, addr[1:0] = 2
    .word 0x0060FBA3            // funct3=7: x6 -> 23(x1), word 0x214, addr[1:0] = 3

    lw   x8, 4(x1)
    bne  x8, x6, fail
    lw   x8, 8(x1)
    bne  x8, x6, fail
    lw   x8, 12(x1)
    bne  x8, x6, fail
    lw   x8, 16(x1)
    bne  x8, x6, fail
    lw   x8, 20(x1)
    bne  x8, x6, fail

    // ================================================================
    // 3. The neighbouring word was not touched by any of the above
    // ================================================================
    lw   x9, 0(x1)
    bne  x9, x5, fail

pass:
    li x31, 0xAA                // Signature: PASS
    ebreak

fail:
    li x31, 0xFF                // Signature: FAIL
    ebreak
