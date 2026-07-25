// Alignment-policy probe: checks every row of the docs/ARCHITECTURE.md
// alignment table against the hardware, INCLUDING the row declared UNDEFINED.
//
// THIS IS DELIBERATELY NOT IN THE GATE, and must not be moved into
// tests/functional/. It uses the x31 signature convention and passes today, but
// Row 4 pins behaviour this core explicitly declares UNDEFINED (a halfword at
// addr[1:0] == 3). Promoting it would mean that changing that policy -- a
// legitimate future decision, e.g. aligning down instead of truncating, or
// trapping once a trap environment exists -- would show up as a test failure
// rather than as the intended change it was. A gate should encode promises;
// this file only records a measurement.
//
// What it is good for: re-checking the doc table after touching Load_Unit.v,
// Store_Unit.v or D_mem.v, and telling you exactly which row moved.
//
//   ./runner.py run tests/debug/align_probe.s --headless --perf
//   (x31 = 0xAA means every row still matches the documented table)
//
// Rows 1-3 are spec-defined and ARE covered by the gate, in
// tests/functional/subword_load_store.s and subword_align_policy.s.
//
// Row 1: LW / SW at addr[1:0] = 0,1,2,3 -> bits [1:0] ignored
// Row 2: LB / LBU / SB at addr[1:0] = 0..3 -> exact (covered elsewhere)
// Row 3: LH / LHU / SH at addr[1:0] = 0,1,2 -> spec-exact (covered elsewhere)
// Row 4: LH / LHU / SH at addr[1:0] = 3 -> UNDEFINED. The doc says the byte that
//        falls in the next word is dropped on a store, and the load shifts in a
//        zero. This probe pins EXACTLY that, so the doc row can be checked.

.text
.globl _start

_start:
    li x1, 1024

    // ---- Row 1a: LW ignores addr[1:0] at every offset ----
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

    // ---- Row 1b: SW ignores addr[1:0] at every offset ----
    li  x4, 0x0BADF00D
    sw  x4, 4(x1)               // guard word, must never move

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

    lw  x3, 4(x1)               // guard word untouched by any of the above
    bne x3, x4, fail

    // ---- Row 4a: SH at addr[1:0] == 3 ----
    // Doc: the byte falling in the next word is dropped; only the low source
    // byte lands, in lane 3 of THIS word. The next word must be untouched.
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

    // ---- Row 4b: LH at addr[1:0] == 3 ----
    // Doc: the load shifts in a zero for the byte from the next word.
    li  x11, 0x80000000         // top byte 0x80, everything else 0
    sw  x11, 0(x1)
    li  x12, 0xFFFFFFFF
    sw  x12, 4(x1)              // next word all ones: must NOT leak in
    lh  x13, 3(x1)
    li  x14, 0x00000080         // {8'h00, 0x80} = 0x0080, sign bit 15 = 0
    bne x13, x14, fail
    lhu x15, 3(x1)
    bne x15, x14, fail

pass:
    li x31, 0xAA
    ebreak

fail:
    li x31, 0xFF
    ebreak
