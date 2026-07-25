// Sub-word Load Forwarding Test
//
// A sub-word load's result is sign/zero-extended in the MEM stage, BEFORE the
// value is handed to the EX-stage bypass muxes. This test exists to prove that:
// every case below consumes a sub-word load through a forwarding path rather
// than through a plain register read, so a core that extended the value in WB
// instead would bypass the raw 32-bit word and produce a wrong result.
//
// Paths covered:
//   A/B/C  load-use hazard (one stall, then MEM->EX bypass) for LB/LBU/LH/LHU
//   D      distance-2 dependency (WB->EX bypass, no stall)
//   E      a sub-word load feeding an address computation
//   F      a sub-word load feeding a store's data operand (the rs2 bypass)
//
// The backing word 0xDEADBE80 is chosen so the raw word and every extended
// sub-word value differ in the bits the checks compare.

.text
.globl _start

_start:
    li  x1, 512                 // base word address (D-RAM, word-aligned)
    li  x2, 0xDEADBE80
    sw  x2, 0(x1)

    // ================================================================
    // A. LB consumed by the very next instruction (load-use stall,
    //    then MEM->EX forward). Raw-word forwarding gives 0xDEADBE81.
    // ================================================================
    lb   x3, 0(x1)              // 0x80 -> 0xFFFFFF80
    addi x4, x3, 1              // 0xFFFFFF81
    li   x5, 0xFFFFFF81
    bne  x4, x5, fail

    // The architectural value written back through WB must match too.
    li   x6, 0xFFFFFF80
    bne  x3, x6, fail

    // ================================================================
    // B. LBU through the same bypass (zero extension)
    // ================================================================
    lbu  x7, 0(x1)              // 0x80 -> 0x00000080
    addi x8, x7, 1              // 0x00000081
    li   x9, 0x00000081
    bne  x8, x9, fail

    // ================================================================
    // C. LH / LHU through the same bypass
    // ================================================================
    lh   x10, 0(x1)             // 0xBE80 -> 0xFFFFBE80
    addi x11, x10, 0
    li   x12, 0xFFFFBE80
    bne  x11, x12, fail

    lhu  x13, 0(x1)             // 0xBE80 -> 0x0000BE80
    addi x14, x13, 0
    li   x15, 0x0000BE80
    bne  x14, x15, fail

    // ================================================================
    // D. Distance-2 dependency: no stall, WB->EX bypass instead
    // ================================================================
    lb   x16, 3(x1)             // 0xDE -> 0xFFFFFFDE
    nop
    addi x17, x16, 0
    li   x18, 0xFFFFFFDE
    bne  x17, x18, fail

    // ================================================================
    // E. A sub-word load feeding an address computation
    // ================================================================
    li   x19, 4
    sb   x19, 8(x1)             // byte lane 0 of the word at base+8
    li   x22, 0x11223344
    sw   x22, 4(x1)
    lbu  x20, 8(x1)             // 4, delivered over the bypass below
    add  x21, x1, x20           // base+4
    lw   x23, 0(x21)
    bne  x23, x22, fail

    // ================================================================
    // F. A sub-word load feeding a store's data operand (rs2 bypass)
    // ================================================================
    li   x24, 0xFFFFFFFF
    sw   x24, 12(x1)
    lb   x25, 3(x1)             // 0xFFFFFFDE
    sb   x25, 12(x1)            // only 0xDE lands, in byte lane 0
    lw   x26, 12(x1)
    li   x27, 0xFFFFFFDE
    bne  x26, x27, fail

pass:
    li x31, 0xAA                // Signature: PASS
    ebreak

fail:
    li x31, 0xFF                // Signature: FAIL
    ebreak
