// UNDEFINED-row probe: halfword access at address[1:0] == 3.
//
// THIS IS DELIBERATELY NOT IN THE GATE, and must not be moved into
// tests/functional/. It uses the x31 signature convention and passes today, but
// what it pins is the one row of the docs/ARCHITECTURE.md alignment table this
// core explicitly declares UNDEFINED. Promoting it would mean that changing that
// policy -- a legitimate future decision, e.g. aligning down instead of
// truncating, or trapping once a trap environment exists -- would surface as a
// test failure rather than as the intended change it was. A gate encodes
// promises; this file only records a measurement.
//
// The DEFINED rows of that table are covered by the gate and are not repeated
// here:
//   Row 1  LW / SW ignore address[1:0]        -> subword_align_policy.s (1a, 1b),
//                                                all eight combinations
//   Row 2  LB / LBU / SB at every lane        -> subword_load_store.s
//   Row 3  LH / LHU / SH at [1:0] in {0,1,2}  -> subword_load_store.s and
//                                                subword_align_policy.s (2)
//
// What Row 4 is documented to do, and what this measures: a halfword at
// address[1:0] == 3 would straddle two words. The byte that falls in the next
// word is dropped on a store (its enable shifts out of `be`), and on a load a
// zero is shifted in for it. Either way no word boundary is crossed.
//
// Run it after touching Load_Unit.v, Store_Unit.v or D_mem.v:
//
//   ./runner.py run tests/debug/align_probe.s --headless --perf
//   (x31 = 0xAA means the UNDEFINED row still matches the documented text)
//
// A failure here is NOT automatically a bug. Decide whether the new behaviour is
// intended; if it is, update docs/ARCHITECTURE.md and this file together.

.text
.globl _start

_start:
    li x1, 1024

    // ---- Row 4a: SH at address[1:0] == 3 ----
    // Documented: the byte falling in the next word is dropped; only the low
    // source byte lands, in lane 3 of THIS word. The next word stays untouched.
    li  x6, 0xFFFFFFFF
    sw  x6, 0(x1)
    sw  x6, 4(x1)
    li  x7, 0x1234
    sh  x7, 3(x1)               // UNDEFINED row
    lw  x8, 0(x1)
    li  x9, 0x34FFFFFF          // 0x34 in lane 3, 0x12 dropped
    bne x8, x9, fail
    lw  x10, 4(x1)              // the next word must NOT have been touched
    bne x10, x6, fail

    // ---- Row 4b: LH / LHU at address[1:0] == 3 ----
    // Documented: the load shifts in a zero for the byte from the next word.
    li  x11, 0x80000000         // top byte 0x80, everything else 0
    sw  x11, 0(x1)
    li  x12, 0xFFFFFFFF
    sw  x12, 4(x1)              // next word all ones: must NOT leak in
    lh  x13, 3(x1)
    li  x14, 0x00000080         // {8'h00, 0x80} = 0x0080, so bit 15 = 0
    bne x13, x14, fail
    lhu x15, 3(x1)
    bne x15, x14, fail

pass:
    li x31, 0xAA                // Signature: PASS
    ebreak

fail:
    li x31, 0xFF                // Signature: FAIL
    ebreak
