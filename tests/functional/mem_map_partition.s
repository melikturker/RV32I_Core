// Memory Map Partition Test
// The data address space is split at the video base (32768):
//   [0, 32768)      = D-RAM, read/write
//   [32768, ...)    = VRAM, WRITE-ONLY (reads return 0)
// A store above the split must reach video only and must NOT shadow-write into
// D-RAM, and a load from the video region must read back as 0.
//
// SCOPE: word accesses (SW/LW) only. Sub-word stores (SB/SH) across the same
// split are covered by subword_partition.s.
//
// NOTE: the video base address is built here with lui/addi rather than a hex
// literal. This test needs the headless simulator (the GUI simulator does not
// perform the signature check); runner.py now selects the simulator by
// location (GUI only for files under app/), so a test under tests/functional/
// always runs headless regardless of its constants.

.text
.globl _start

_start:
    lui  x5, 8                  // x5 = 8 << 12 = 32768 (video base)
    addi x6, x5, -4             // x6 = 32764 (top word of D-RAM)

    // === Test 1: D-RAM below the split is normal read/write ===
    li x7, 0x555
    sw x7, 0(x6)                // store to D-RAM
    lw x8, 0(x6)                // read back
    bne x8, x7, fail            // must match

    // === Test 2: video region is write-only -> reads return 0 ===
    li x9, 0x2AA
    sw x9, 0(x5)                // store into the video region
    lw x10, 0(x5)              // read back from the video region
    bne x10, x0, fail          // must be 0; a shadow-writing core returns 0x2AA

    // === Test 3: the video store must not corrupt D-RAM ===
    lw x11, 0(x6)              // D-RAM word is still intact
    bne x11, x7, fail          // still 0x555?
    li x12, 0x111
    sw x12, 0(x6)              // D-RAM still writable after a video store
    lw x13, 0(x6)
    bne x13, x12, fail

pass:
    li x31, 0xAA                // Signature: PASS
    ebreak

fail:
    li x31, 0xFF                // Signature: FAIL
    ebreak
