// Sub-word Stores Across the Memory-Map Partition
//
// tests/functional/mem_map_partition.s covers the D-RAM / VRAM split, but only
// ever with SW, so byte enables never reach it. This drives SB/SH at and around
// the split at 0x8000.
//
// HONEST CAVEAT -- read before treating this as a closed hole. It passes, but
// it does NOT raise the mutation score, because the partition is gated TWICE
// and independently:
//   * Core.v gates the D-RAM write with `alu_result_MEM < VRAM_BASE`, and
//   * D_mem.v gates it again with its own `is_ram = (address < ADDR_TOP)`.
// Breaking either gate alone leaves the other one enforcing the split, so a
// single-gate mutation is unobservable here BY CONSTRUCTION. That redundancy is
// deliberate defence in depth, not an accident. This test is therefore a cheap
// regression guard against someone removing BOTH, and a check that sub-word
// stores do not smuggle data across a boundary that word stores respect -- it
// is not evidence that either gate is individually tested.
//
// The UNDEFINED alignment row (halfword at addr[1:0] == 3) is exercised here but
// deliberately NOT asserted on; see the comment in section 4. Its measured
// behaviour is pinned only in tests/debug/align_probe.s, outside the gate.

.text
.globl _start

_start:
    lui  x5, 8                  // x5 = 0x8000 = VRAM base
    addi x6, x5, -4             // x6 = 0x7FFC = top word of D-RAM

    // Fill the top D-RAM word with a known pattern.
    li  x7, 0xA5A5A5A5
    sw  x7, 0(x6)

    // ================================================================
    // 1. Sub-word stores into VRAM must not land in D-RAM at all
    // ================================================================
    li  x8, 0x77
    sb  x8, 0(x5)               // 0x8000 -> VRAM only
    sb  x8, 3(x5)
    sh  x8, 0(x5)
    lw  x9, 0(x6)               // top D-RAM word untouched?
    bne x9, x7, fail

    // ================================================================
    // 2. VRAM reads return 0 for every access size, not just LW
    // ================================================================
    lw  x10, 0(x5)
    bne x10, x0, fail
    lb  x10, 0(x5)
    bne x10, x0, fail
    lbu x10, 1(x5)
    bne x10, x0, fail
    lh  x10, 2(x5)
    bne x10, x0, fail
    lhu x10, 0(x5)
    bne x10, x0, fail

    // ================================================================
    // 3. Sub-word stores to the LAST D-RAM word still work
    //    0x7FFF is the very last byte below the split.
    // ================================================================
    li  x11, 0xFFFFFFFF
    sw  x11, 0(x6)
    li  x12, 0x11
    sb  x12, 3(x6)
    lw  x13, 0(x6)
    li  x14, 0x11FFFFFF
    bne x13, x14, fail

    // ================================================================
    // 4. A halfword store that straddles the split
    //
    //    SH at 0x7FFF has addr[1:0] == 3, the row this core declares UNDEFINED.
    //    What the resulting D-RAM word contains is therefore POLICY, not spec,
    //    and asserting it here would turn a legitimate future change to that
    //    policy into a fake regression in the gate. So this section performs the
    //    store and then checks only things that are defined regardless of policy:
    //    that it corrupts no unrelated memory and smuggles nothing into VRAM.
    // ================================================================
    li  x20, 0x5EED5EED
    sw  x20, -4(x6)             // 0x7FF8, an unrelated word below the target

    li  x15, 0xFFFFFFFF
    sw  x15, 0(x6)
    li  x16, 0x2233
    sh  x16, 3(x6)              // UNDEFINED row: performed, not asserted on

    lw  x21, -4(x6)             // the word below must be untouched
    bne x21, x20, fail
    lw  x19, 0(x5)              // VRAM still reads 0 (write-only)
    bne x19, x0, fail

    // The store must also not have escaped upward into D-RAM's mirror of the
    // VRAM region: a load from the split must still be 0, and the last D-RAM
    // word must still be readable and writable afterwards.
    li  x22, 0x1234ABCD
    sw  x22, 0(x6)
    lw  x23, 0(x6)
    bne x23, x22, fail

pass:
    li x31, 0xAA                // Signature: PASS
    ebreak

fail:
    li x31, 0xFF                // Signature: FAIL
    ebreak
