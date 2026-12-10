#!/usr/bin/env python3
"""The simulator's shared-memory framebuffer name must be overridable per run.

WHY. The framebuffer lives in a POSIX shared-memory object. Its name used to be
a fixed global constant, so every simulator on the machine -- across worktrees
and clones -- shared one object, and SharedMemory::create() zeroes it at start.
A second run therefore wiped the first one's framebuffer mid-test and produced
a VRAM failure that looked exactly like a real regression.

The fix is the RV32I_SHM_NAME environment variable (sim/common/VramDefines.h,
shm_name()). These tests pin that the headless simulator actually honours it,
and that it refuses a malformed name instead of silently falling back to the
shared default.

HOW IT DISCRIMINATES. A sentinel object is created under a unique name before
the run. The simulator, as the creator, unlinks its object when it exits. So:
  * sim used the name   -> the sentinel object is gone afterwards;
  * sim ignored it      -> the sentinel is still there, untouched.
Nothing here touches the default name, so this test cannot disturb another
simulator running on the machine.
"""

import os
import shutil
import subprocess
import sys
import tempfile
import unittest
import uuid

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
PROGRAM = os.path.join(REPO_ROOT, "tests", "functional", "signature_test.s")
ASSEMBLER = os.path.join(REPO_ROOT, "tools", "assembler.py")
SIM = os.path.join(REPO_ROOT, "build", "sim_headless")
SHM_DIR = "/dev/shm"


class ShmNameOverrideTest(unittest.TestCase):

    @classmethod
    def setUpClass(cls):
        if not os.path.isdir(SHM_DIR):
            raise unittest.SkipTest("no %s on this system - cannot observe POSIX shm objects" % SHM_DIR)
        if shutil.which("make") is None or shutil.which("verilator") is None:
            raise unittest.SkipTest("make/verilator not available - cannot build the simulator")
        build = subprocess.run(["make", "headless", "-s"], cwd=REPO_ROOT,
                               capture_output=True, text=True, timeout=900)
        if build.returncode != 0:
            raise AssertionError("failed to build the headless simulator:\n%s\n%s"
                                 % (build.stdout, build.stderr))
        cls.tmp = tempfile.mkdtemp()
        cls.hex_path = os.path.join(cls.tmp, "prog.hex")
        asm = subprocess.run([sys.executable, ASSEMBLER, PROGRAM, cls.hex_path],
                             cwd=REPO_ROOT, capture_output=True, text=True, timeout=120)
        if asm.returncode != 0:
            raise AssertionError("assembling %s failed:\n%s%s" % (PROGRAM, asm.stdout, asm.stderr))

    @classmethod
    def tearDownClass(cls):
        shutil.rmtree(cls.tmp, ignore_errors=True)

    def _run(self, shm_name):
        env = dict(os.environ, RV32I_SHM_NAME=shm_name)
        return subprocess.run([SIM, "+TESTFILE=" + self.hex_path], cwd=REPO_ROOT, env=env,
                              capture_output=True, text=True, timeout=120)

    def test_simulator_uses_the_name_it_is_given(self):
        name = "rv32i_test_%d_%s" % (os.getpid(), uuid.uuid4().hex[:8])
        path = os.path.join(SHM_DIR, name)
        with open(path, "wb") as f:
            f.write(b"\xAB" * 64)
        try:
            run = self._run("/" + name)
            output = run.stdout + run.stderr
            self.assertEqual(run.returncode, 0, "simulator exited %d:\n%s" % (run.returncode, output))
            self.assertFalse(
                os.path.exists(path),
                "the sentinel shm object /%s survived the run, so the simulator did "
                "not use RV32I_SHM_NAME -- it is still on the machine-wide default "
                "name.\n%s" % (name, output),
            )
        finally:
            if os.path.exists(path):
                os.unlink(path)

    def test_malformed_name_is_rejected(self):
        # POSIX shm names are "/" followed by a name with no further "/".
        for bad in ("no_leading_slash", "/two/slashes", "/"):
            with self.subTest(name=bad):
                run = self._run(bad)
                output = run.stdout + run.stderr
                self.assertNotEqual(run.returncode, 0,
                                    "simulator accepted malformed RV32I_SHM_NAME=%r:\n%s" % (bad, output))
                self.assertIn("RV32I_SHM_NAME", output)


if __name__ == "__main__":
    unittest.main()
