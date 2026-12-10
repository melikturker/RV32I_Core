// VRAM out-of-range store check.
//
// Not a signature test: checked by tests/tools/test_vram_oob.py, which runs
// this under the headless simulator and reads the simulator's end-of-run
// report of dropped VRAM stores.
//
// The pixel region is [0x8000, 0x53000): 320 x 240 x 4 bytes. The refresh
// register (0x54000) and the debug-print register (0x60000) are the only other
// addresses dpi_vram_write() acts on. Every other store in the video region is
// dropped, and the simulator counts it.
//
// Expected: exactly 4 dropped stores.
//   0x53000  SW, then SB at 0x53001 (2 drops). The first bytes past the
//            pixels, and the ones that matter most: this is the shared-memory
//            word right after the pixel buffer, i.e. the refresh flag, so an
//            off-by-one bound (SHM_TOTAL_SIZE instead of VRAM_SIZE_BYTES)
//            would write the flag instead of dropping them.
//   0x53FFC  last word before the refresh register
//   0x54004  just past the refresh register
// NOT dropped: the last pixel word 0x52FFC, the first pixel 0x8000, and the
// refresh register itself.

.text
.globl _start

_start:
    li   x1, 0x00FF00FF
    li   x2, 0x8000
    sw   x1, 0(x2)              // first pixel: kept
    li   x2, 0x52FFC
    sw   x1, 0(x2)              // last pixel: kept
    li   x2, 0x53000
    sw   x1, 0(x2)              // dropped (1)
    sb   x1, 1(x2)              // same word, sub-word: dropped (2)
    li   x2, 0x53FFC
    sw   x1, 0(x2)              // dropped (3)
    li   x2, 0x54000
    sw   x1, 0(x2)              // refresh register: not a drop
    sw   x1, 4(x2)              // 0x54004: dropped (4)
    ebreak
