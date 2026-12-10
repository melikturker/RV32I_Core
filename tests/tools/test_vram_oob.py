#!/usr/bin/env python3
"""Stores outside the VRAM pixel region must be dropped -- and be seen dropped.

dpi_vram_write() bounds framebuffer writes by VRAM_SIZE_BYTES. That bound once
was SHM_TOTAL_SIZE, which let a store to 0x53000 land on the refresh-flag word
right after the pixels. Nothing could see that from the PNG dump: the flag is
not a pixel. So the simulator now counts every store in the video region that
is neither a pixel nor a control register, and reports the count at the end of
the run; this test drives tests/debug/vram_oob.s and checks the count.

Mutating the bound back to SHM_TOTAL_SIZE turns 4 dropped stores into 2 (the
SW and SB at 0x53000 stop being dropped), so this test fails.
"""

import os
import re
import shutil
import subprocess
import sys
import tempfile
import unittest

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
PROGRAM = os.path.join(REPO_ROOT, "tests", "debug", "vram_oob.s")
ASSEMBLER = os.path.join(REPO_ROOT, "tools", "assembler.py")
SIM = os.path.join(REPO_ROOT, "build", "sim_headless")
EXPECTED_DROPPED = 4


class VramOutOfRangeTest(unittest.TestCase):

    @classmethod
    def setUpClass(cls):
        if not os.path.exists(PROGRAM):
            raise AssertionError("missing committed test program: %s" % PROGRAM)
        if shutil.which("make") is None or shutil.which("verilator") is None:
            raise unittest.SkipTest("make/verilator not available - cannot build the simulator")
        build = subprocess.run(["make", "headless", "-s"], cwd=REPO_ROOT,
                               capture_output=True, text=True, timeout=900)
        if build.returncode != 0:
            raise AssertionError("failed to build the headless simulator:\n%s\n%s"
                                 % (build.stdout, build.stderr))

    def test_out_of_range_stores_are_counted(self):
        with tempfile.TemporaryDirectory() as tmp:
            hex_path = os.path.join(tmp, "vram_oob.hex")
            asm = subprocess.run([sys.executable, ASSEMBLER, PROGRAM, hex_path],
                                 cwd=REPO_ROOT, capture_output=True, text=True, timeout=120)
            self.assertEqual(asm.returncode, 0, asm.stdout + asm.stderr)
            run = subprocess.run(
                [SIM, "+TESTFILE=" + hex_path], cwd=REPO_ROOT,
                capture_output=True, text=True, timeout=120,
                env=dict(os.environ, RV32I_SHM_NAME="/rv32i_vram_shm_oob_%d" % os.getpid()),
            )
            output = run.stdout + run.stderr
            if "Failed to create Shared Memory" in output:
                self.skipTest("no POSIX shared memory, so no framebuffer:\n" + output.strip())
            self.assertEqual(run.returncode, 0, output)
            self.assertIn("EBREAK detected", output, output)
            m = re.search(r"\[VRAM\] (\d+) out-of-range store\(s\) dropped", output)
            self.assertIsNotNone(m, "simulator printed no dropped-store report:\n" + output)
            self.assertEqual(
                int(m.group(1)), EXPECTED_DROPPED,
                "expected %d dropped VRAM stores, got %s. Fewer means a store past the "
                "pixel buffer was written somewhere (the refresh flag sits right after "
                "it).\n%s" % (EXPECTED_DROPPED, m.group(1), output),
            )


if __name__ == "__main__":
    unittest.main()
