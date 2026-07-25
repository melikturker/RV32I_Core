"""End-to-end check that sub-word stores reach VRAM correctly.

Run from the repo root:  python3 -m unittest discover -s tests/tools

WHY THIS LIVES HERE. VRAM is write-only from the core's point of view (loads at
or above 0x8000 read back as 0), so the framebuffer cannot be checked by the
x31-signature convention the way tests/functional/*.s are -- a RISC-V program
cannot observe its own VRAM writes. The only observation point is outside the
core, in the PNG the simulator dumps with +DUMP_VRAM. That makes this a host-side
test, and tests/tools/ is the one suite both the pre-push hook and CI already run.

WHAT IT COVERS. The whole sub-word store path end to end:

    sb/sh -> Store_Unit (lane shift + byte enables) -> Core.video_be/video_data
          -> SoC -> Video_Mem -> dpi_vram_write(addr, data, be)
          -> read-modify-write of the framebuffer word -> dump_vram_png()

Nothing else in the suite exercises the `be` argument of the DPI bridge, so
without this a regression in the read-modify-write is invisible to every gate.

WHAT DISCRIMINATES. Pixels 0 and 3 sit on a WHITE (0xFFFFFFFF) background and
have one byte cleared, so if the read-modify-write degraded into a plain
full-word overwrite they would come out black instead of cyan/magenta. Pixels 1
and 2 sit on a black background, where an overwrite and a correct RMW produce
the same word -- they test the lane shift only, not the RMW. Keep the white
background on 0 and 3 if you ever edit tests/debug/vram_subword.s.

PNG decoding is stdlib-only on purpose. Pillow is not installed on the CI
runner, and gating this test on PIL would mean it silently never ran in the one
place it matters most.

ONE SIMULATOR AT A TIME. The framebuffer lives in a POSIX shared-memory object
named by a fixed global constant (SHM_NAME in sim/common/VramDefines.h), so every
simulator on the machine shares it -- across worktrees and clones too. If another
run is in flight this test can see a stamped-on framebuffer and report pixel
mismatches that look exactly like a byte-enable regression. It is a false
negative, never a false pass, but check for a second simulator before believing
a failure here. See tests/README.md.
"""

import os
import shutil
import struct
import subprocess
import sys
import tempfile
import unittest
import zlib

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
PROGRAM = os.path.join(REPO_ROOT, "tests", "debug", "vram_subword.s")
ASSEMBLER = os.path.join(REPO_ROOT, "tools", "assembler.py")
SIM = os.path.join(REPO_ROOT, "build", "sim_headless")

# (x, y) -> expected RGB, mirroring the header of tests/debug/vram_subword.s.
# Pixel format is 0xAARRGGBB; the dumper drops alpha and writes RGB.
EXPECTED = {
    (0, 0): (0x00, 0xFF, 0xFF),  # sw 0xFFFFFFFF then sb x0 -> lane 2 (R): cyan
    (1, 0): (0x00, 0x12, 0x34),  # sw 0 then sh 0x1234 -> lanes 0..1
    (2, 0): (0x78, 0x00, 0x00),  # sw 0 then sh 0x5678 -> lanes 2..3
    (3, 0): (0xFF, 0x00, 0xFF),  # sw 0xFFFFFFFF then sb x0 -> lane 1 (G): magenta
}

# Pixels whose expected value differs between a correct read-modify-write and a
# full-word overwrite. If this set is ever empty the test has lost its teeth.
RMW_DISCRIMINATING = {(0, 0), (3, 0)}


def _decode_png_rgb(path):
    """Decode an 8-bit non-interlaced truecolour PNG into (width, height, rows).

    `rows` is a list of bytearrays, three bytes per pixel. Only the subset of
    PNG that stb_image_write emits is supported; anything else raises, because a
    silently-misread image would be worse than a failure.
    """
    with open(path, "rb") as f:
        data = f.read()

    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError("not a PNG file")

    pos = 8
    header = None
    idat = bytearray()
    while pos < len(data):
        (length,) = struct.unpack(">I", data[pos:pos + 4])
        ctype = data[pos + 4:pos + 8]
        body = data[pos + 8:pos + 8 + length]
        pos += 12 + length  # length + type + body + CRC

        if ctype == b"IHDR":
            width, height, depth, color, comp, filt, interlace = struct.unpack(">IIBBBBB", body)
            if (depth, color, comp, filt, interlace) != (8, 2, 0, 0, 0):
                raise ValueError(
                    "unsupported PNG variant: depth=%d color=%d comp=%d filter=%d interlace=%d"
                    % (depth, color, comp, filt, interlace)
                )
            header = (width, height)
        elif ctype == b"IDAT":
            idat += body
        elif ctype == b"IEND":
            break

    if header is None:
        raise ValueError("PNG has no IHDR chunk")
    width, height = header

    raw = zlib.decompress(bytes(idat))
    bpp = 3
    stride = width * bpp
    expected_len = (stride + 1) * height
    if len(raw) != expected_len:
        raise ValueError("PNG payload is %d bytes, expected %d" % (len(raw), expected_len))

    rows = []
    prev = bytearray(stride)
    pos = 0
    for _ in range(height):
        ftype = raw[pos]
        line = bytearray(raw[pos + 1:pos + 1 + stride])
        pos += 1 + stride

        # PNG scanline filters, per the spec. stb picks per-row heuristically,
        # so all five have to be handled.
        for i in range(stride):
            a = line[i - bpp] if i >= bpp else 0   # left
            b = prev[i]                            # up
            c = prev[i - bpp] if i >= bpp else 0   # upper-left
            if ftype == 0:
                pass
            elif ftype == 1:
                line[i] = (line[i] + a) & 0xFF
            elif ftype == 2:
                line[i] = (line[i] + b) & 0xFF
            elif ftype == 3:
                line[i] = (line[i] + ((a + b) >> 1)) & 0xFF
            elif ftype == 4:
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                pred = a if (pa <= pb and pa <= pc) else (b if pb <= pc else c)
                line[i] = (line[i] + pred) & 0xFF
            else:
                raise ValueError("unknown PNG filter type %d" % ftype)
        rows.append(line)
        prev = line

    return width, height, rows


class VramSubwordStoreTest(unittest.TestCase):
    """Drive the real simulator and read the framebuffer it dumps."""

    @classmethod
    def setUpClass(cls):
        # A missing committed file is a broken repository, not an unavailable
        # toolchain. Skipping here would let `git rm tests/debug/vram_subword.s`
        # delete the whole VRAM gate and still exit green.
        if not os.path.exists(PROGRAM):
            raise AssertionError(
                "missing committed test program: %s -- the VRAM gate cannot run "
                "without it, and silently skipping would hide its removal" % PROGRAM
            )

        # tests/tools/ runs BEFORE the functional suite in both the pre-push
        # hook and CI, so build/sim_headless may not exist yet. Build it here.
        # The Makefile's simulator targets are real files, so this is a no-op
        # when the tree is unchanged.
        if shutil.which("make") is None or shutil.which("verilator") is None:
            raise unittest.SkipTest("make/verilator not available - cannot build the simulator")

        build = subprocess.run(
            ["make", "headless", "-s"],
            cwd=REPO_ROOT, capture_output=True, text=True, timeout=900,
        )
        if build.returncode != 0:
            # A broken build is a real failure, not a reason to skip.
            raise AssertionError(
                "failed to build the headless simulator:\n%s\n%s" % (build.stdout, build.stderr)
            )
        if not os.path.exists(SIM):
            raise AssertionError("make headless succeeded but %s is missing" % SIM)

    def test_subword_stores_reach_vram(self):
        with tempfile.TemporaryDirectory() as tmp:
            hex_path = os.path.join(tmp, "vram_subword.hex")
            png_path = os.path.join(tmp, "vram_subword.png")

            asm = subprocess.run(
                [sys.executable, ASSEMBLER, PROGRAM, hex_path],
                cwd=REPO_ROOT, capture_output=True, text=True, timeout=120,
            )
            self.assertEqual(
                asm.returncode, 0,
                "assembling %s failed:\n%s\n%s" % (PROGRAM, asm.stdout, asm.stderr),
            )

            run = subprocess.run(
                [SIM, "+TESTFILE=" + hex_path, "+DUMP_VRAM=" + png_path],
                cwd=REPO_ROOT, capture_output=True, text=True, timeout=120,
            )
            output = run.stdout + run.stderr

            # The framebuffer lives in POSIX shared memory. If the environment
            # will not give us any (locked-down container, no /dev/shm), the
            # simulator says so and runs without a framebuffer -- there is
            # nothing to assert, so skip loudly rather than fail or pass.
            if "Failed to create Shared Memory" in output:
                self.skipTest(
                    "simulator could not create POSIX shared memory, so no "
                    "framebuffer was captured:\n" + output.strip()
                )

            self.assertEqual(run.returncode, 0, "simulator exited %d:\n%s" % (run.returncode, output))
            self.assertIn("EBREAK detected", output, "program never reached EBREAK:\n" + output)
            self.assertTrue(
                os.path.exists(png_path) and os.path.getsize(png_path) > 0,
                "simulator produced no VRAM dump at %s:\n%s" % (png_path, output),
            )

            width, height, rows = _decode_png_rgb(png_path)
            self.assertGreaterEqual(width, 4)
            self.assertGreaterEqual(height, 1)

            actual = {}
            for (x, y) in EXPECTED:
                off = x * 3
                actual[(x, y)] = (rows[y][off], rows[y][off + 1], rows[y][off + 2])

            for pos in sorted(EXPECTED):
                self.assertEqual(
                    actual[pos], EXPECTED[pos],
                    "pixel %s is %s, expected %s. A full-word overwrite instead of a "
                    "read-modify-write in dpi_vram_write() turns the white-background "
                    "pixels black; a wrong lane shift moves the colour between channels."
                    % (pos, actual[pos], EXPECTED[pos]),
                )

    def test_check_still_discriminates_read_modify_write(self):
        """Guard the guard: the pixels checked above must still be able to tell a
        correct read-modify-write from a full-word overwrite.

        THE INVARIANT. A broken DPI bridge that overwrote the whole word would
        write `aligned_data` -- the store data after Store_Unit's lane shift. For
        `sb x0`, aligned_data is 0 shifted by anything, i.e. exactly 0x00000000,
        so the pixel would come out BLACK no matter which lane was addressed.
        Therefore a pixel whose sub-word write is `sb x0` discriminates if and
        only if its expected value is not black.

        That gives two things to hold, and they are checked from different
        sources so they cannot drift together:
          1. EXPECTED[p] != black for the discriminating pixels. EXPECTED is not
             a guess -- the main test above validates it against the hardware --
             so this catches the realistic maintenance scenario: someone repaints
             the background and updates EXPECTED consistently. The main test
             would go on passing; this does not.
          2. The program still loads an all-ones background and still clears a
             lane with `sb x0`. Checked against the INSTRUCTIONS, not the file
             text: "0xFFFFFFFF" also appears in the header comments, so the
             original substring search over the whole file passed on the comments
             alone. Register names are not pinned (`\\w+`), so renumbering
             registers does not silently defeat it either.

        Check 2 is deliberately CONSERVATIVE and can fire on an edit that did not
        actually weaken anything -- changing the background from 0xFFFFFFFF to
        0x00FFFFFF, say, leaves EXPECTED identical (the dumper drops alpha) and
        leaves discrimination intact, but trips the literal check anyway. Failing
        safe is the right direction here; adjust the pattern deliberately if you
        make such a change.

        WHAT THIS CANNOT CATCH, stated plainly rather than implied. These are
        structural checks: they confirm the ingredients are present, not that
        they are combined into the specific pixels the main test reads. Someone
        could keep both ingredients but apply them to different pixels than
        (0,0) and (3,0); EXPECTED would then change to match the hardware and, if
        the new values happened to be non-black, both checks here would still
        pass while the discrimination was weaker than it looks. Closing that
        would mean interpreting the program's stores in Python -- a parser that
        can itself mis-read -- for a 14-instruction file. Not worth it; know the
        limit instead.
        """
        for pos in RMW_DISCRIMINATING:
            self.assertIn(pos, EXPECTED)
            self.assertNotEqual(
                EXPECTED[pos], (0x00, 0x00, 0x00),
                "pixel %s is expected to be black, so it can no longer tell a "
                "read-modify-write from a full-word overwrite: a broken bridge "
                "writing `sb x0`'s lane-shifted data produces exactly black. "
                "Repaint that pixel over a non-black background." % (pos,),
            )

        with open(PROGRAM) as f:
            code = "\n".join(line.split("//", 1)[0] for line in f)
        self.assertRegex(
            code, r"(?m)^\s*li\s+\w+\s*,\s*0xFFFFFFFF\b",
            "tests/debug/vram_subword.s no longer loads an all-ones background "
            "into a register, so its sub-word stores are no longer checked "
            "against a full-word overwrite (comments do not count)",
        )
        self.assertRegex(
            code, r"(?m)^\s*sb\s+x0\s*,",
            "tests/debug/vram_subword.s no longer clears a byte lane with `sb x0` "
            "over that background. The whole discrimination argument rests on "
            "that store: with a non-zero source register a full-word overwrite "
            "would not necessarily produce black, and the check above would no "
            "longer be sufficient.",
        )


if __name__ == "__main__":
    unittest.main()
