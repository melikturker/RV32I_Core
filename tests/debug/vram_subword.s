// VRAM sub-word store check.
//
// This is NOT a signature/functional test. VRAM is write-only from the core's
// point of view (loads above the split return 0), so a self-checking .s file
// cannot read a pixel back. Instead this program paints four known pixels using
// SB/SH on top of a full-word background, and the framebuffer is inspected
// afterwards from the PNG dump:
//
//   ./runner.py run tests/debug/vram_subword.s --headless \
//       --screenshot logs/screenshots/vram_subword.png
//
// Pixel format is 0xAARRGGBB, so byte lane 0 = B, 1 = G, 2 = R, 3 = A.
// Expected top-left pixels of the PNG (RGB, alpha is dropped by the dumper):
//
//   (0,0) sw 0xFFFFFFFF then sb 0x00 -> lane 2 (R)  => 0x00 0xFF 0xFF  cyan
//   (1,0) sw 0x00000000 then sh 0x1234 -> lanes 0..1 => 0x00 0x12 0x34
//   (2,0) sw 0x00000000 then sh 0x5678 -> lanes 2..3 => 0x78 0x00 0x00
//   (3,0) sw 0xFFFFFFFF then sb 0x00 -> lane 1 (G)  => 0xFF 0x00 0xFF  magenta
//
// Every pixel is fully initialised with SW first, so the result does not depend
// on whatever the shared-memory framebuffer held before the run.

.text
.globl _start

_start:
    li x1, 0x8000               // VRAM base (pixel 0,0)
    li x2, 0xFFFFFFFF           // opaque white background

    // (0,0): knock the red byte out of white -> cyan
    sw x2, 0(x1)
    sb x0, 2(x1)

    // (1,0): halfword into the low lane of a black pixel
    sw x0, 4(x1)
    li x3, 0x1234
    sh x3, 4(x1)

    // (2,0): halfword into the high lane of a black pixel
    sw x0, 8(x1)
    li x4, 0x5678
    sh x4, 10(x1)

    // (3,0): knock the green byte out of white -> magenta
    sw x2, 12(x1)
    sb x0, 13(x1)

    ebreak
