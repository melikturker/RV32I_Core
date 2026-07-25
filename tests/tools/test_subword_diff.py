"""Pinned-seed differential gate for RV32I sub-word memory operations.

Run from the repo root:  python3 -m unittest discover -s tests/tools

Generates programs with tools/subword_diff_gen.py, assembles them, and runs them
on the headless simulator. Each program checks every load result and the final
state of its scratch region against an independent little-endian byte-array
model, so a disagreement means the RTL and the model differ about lane
selection, shift direction, endianness, sign vs zero extension, or which bytes a
store is allowed to touch.

WHY BOTH THIS AND tests/functional/subword_*.s. The directed tests pin the cases
someone thought to write down; this one catches a CLASS of errors nobody
enumerated, which is what makes it worth its runtime. It is not a replacement:
a differential failure says "something disagrees", while the directed tests say
which rule broke.

SEEDS ARE PINNED, deliberately. The rest of the suite runs its random test at a
fixed seed for the same reason (`./runner.py test --functionality --seed 42`,
used by CI and the pre-push hook): a gate that generates fresh randomness every
run is a gate that fails for someone else and not for you. To sweep more widely
by hand, which is the right way to hunt for new failures:

    for s in $(seq 1 200); do
        python3 tools/subword_diff_gen.py --seed $s --out build/d.s
        python3 tools/assembler.py build/d.s build/d.hex
        build/sim_headless +TESTFILE=build/d.hex +TEST_ENABLE | grep -c "Signature VALID"
    done

If a new seed ever fails, add it to SEEDS below so it stays covered.

ONE SIMULATOR AT A TIME -- see the note in tests/README.md. The framebuffer's
shared-memory object is named by a fixed global, so concurrent simulator runs
interfere machine-wide.
"""

import os
import shutil
import subprocess
import sys
import tempfile
import unittest

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(REPO_ROOT, "tools"))

import subword_diff_gen

ASSEMBLER = os.path.join(REPO_ROOT, "tools", "assembler.py")
SIM = os.path.join(REPO_ROOT, "build", "sim_headless")

# Pinned seed set. 42 matches the seed the functional suite pins in CI. Widening
# this is cheap -- the whole set runs in well under a second -- and is preferred
# over making any single program longer, which risks the image-size limit below.
SEEDS = (1, 2, 3, 7, 13, 42, 99, 1234, 31337, 65535)

# sim_headless.cpp stops loading the hex image after this many words, so a
# larger program would be silently truncated and "pass" without running to the
# end. Asserted per seed rather than assumed.
MAX_IMAGE_WORDS = 1024


class SubwordDifferentialTest(unittest.TestCase):
    """Random sub-word traffic, checked against an independent model."""

    @classmethod
    def setUpClass(cls):
        if shutil.which("make") is None or shutil.which("verilator") is None:
            raise unittest.SkipTest("make/verilator not available - cannot build the simulator")

        # Tool tests run before the functional suite in both the pre-push hook
        # and CI, so the simulator may not be built yet. This is a no-op when
        # the tree is unchanged.
        build = subprocess.run(
            ["make", "headless", "-s"],
            cwd=REPO_ROOT, capture_output=True, text=True, timeout=900,
        )
        if build.returncode != 0:
            raise AssertionError(
                "failed to build the headless simulator:\n%s\n%s" % (build.stdout, build.stderr)
            )
        if not os.path.exists(SIM):
            raise AssertionError("make headless succeeded but %s is missing" % SIM)

    def _run_seed(self, seed, tmp):
        src = os.path.join(tmp, "diff_%d.s" % seed)
        hexf = os.path.join(tmp, "diff_%d.hex" % seed)

        with open(src, "w") as f:
            f.write(subword_diff_gen.generate(seed))

        asm = subprocess.run(
            [sys.executable, ASSEMBLER, src, hexf],
            cwd=REPO_ROOT, capture_output=True, text=True, timeout=120,
        )
        self.assertEqual(
            asm.returncode, 0,
            "seed %d failed to assemble:\n%s\n%s" % (seed, asm.stdout, asm.stderr),
        )

        with open(hexf) as f:
            words = sum(1 for line in f if line.strip())
        self.assertLess(
            words, MAX_IMAGE_WORDS,
            "seed %d produced %d words; the simulator only loads %d, so the "
            "program would be truncated and could pass without finishing"
            % (seed, words, MAX_IMAGE_WORDS),
        )

        run = subprocess.run(
            [SIM, "+TESTFILE=" + hexf, "+TEST_ENABLE"],
            cwd=REPO_ROOT, capture_output=True, text=True, timeout=120,
        )
        output = run.stdout + run.stderr
        self.assertEqual(
            run.returncode, 0,
            "seed %d disagreed with the reference model (exit %d).\n"
            "Reproduce with:\n"
            "  python3 tools/subword_diff_gen.py --seed %d --out /tmp/d.s\n"
            "  python3 tools/assembler.py /tmp/d.s /tmp/d.hex\n"
            "  build/sim_headless +TESTFILE=/tmp/d.hex +TEST_ENABLE\n"
            "Simulator output:\n%s" % (seed, run.returncode, seed, output),
        )
        self.assertIn(
            "Signature VALID", output,
            "seed %d exited 0 without a valid x31 signature:\n%s" % (seed, output),
        )

    def test_pinned_seeds_agree_with_reference_model(self):
        with tempfile.TemporaryDirectory() as tmp:
            for seed in SEEDS:
                with self.subTest(seed=seed):
                    self._run_seed(seed, tmp)

    def test_generator_emits_only_defined_accesses(self):
        """The model is only a valid oracle for accesses RISC-V defines.

        A halfword at addr[1:0] == 3 is UNDEFINED in this core, so if the
        generator ever emitted one the model's expectation would be fiction and
        this gate would fail for a reason that is not a bug.
        """
        for seed in SEEDS:
            text = subword_diff_gen.generate(seed)
            for line in text.splitlines():
                body = line.split("//", 1)[0].strip()
                parts = body.replace(",", " ").split()
                if len(parts) < 3 or parts[0] not in ("sh", "lh", "lhu", "sw", "lw"):
                    continue
                operand = parts[2]
                if "(" not in operand:
                    continue
                off = int(operand.split("(", 1)[0])
                if parts[0] in ("sh", "lh", "lhu"):
                    self.assertNotEqual(
                        off & 3, 3,
                        "seed %d emitted %s at addr[1:0] == 3, which this core "
                        "declares UNDEFINED -- the byte-array model cannot be an "
                        "oracle for it" % (seed, parts[0]),
                    )
                else:
                    self.assertEqual(
                        off & 3, 0,
                        "seed %d emitted a misaligned %s; word accesses ignore "
                        "addr[1:0] in this core, so the model would disagree by "
                        "design" % (seed, parts[0]),
                    )


if __name__ == "__main__":
    unittest.main()
