"""Unit tests for tools/assembler.py.

Run from the repo root:  python3 -m unittest discover -s tests/tools

Covers three concerns:
  1. Golden encodings — known-good machine words for each instruction class.
  2. %hi/%lo correctness — the lui+addi pair must reconstruct the original
     value for every 32-bit constant (addi sign-extends its immediate, so
     %hi needs the (val + 0x800) >> 12 rounding).
  3. Strictness — every malformed input (unknown register, out-of-range
     immediate, unresolved label, bad memory operand) must raise, never
     silently encode a wrong-but-valid word.
"""

import os
import sys
import tempfile
import unittest

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(REPO_ROOT, "tools"))

import assembler


def assemble_lines(source):
    """Assemble a source string, return the list of 32-bit words."""
    with tempfile.TemporaryDirectory() as tmp:
        src = os.path.join(tmp, "t.s")
        out = os.path.join(tmp, "t.hex")
        with open(src, "w") as f:
            f.write(source)
        assembler.assemble(src, out)
        with open(out) as f:
            return [int(line, 16) for line in f if line.strip()]


def sext12(v):
    v &= 0xFFF
    return v - 0x1000 if v & 0x800 else v


class TestGoldenEncodings(unittest.TestCase):
    def test_addi(self):
        self.assertEqual(assemble_lines("addi x1, x0, 5")[0], 0x00500093)

    def test_addi_negative(self):
        self.assertEqual(assemble_lines("addi x1, x0, -1")[0], 0xFFF00093)

    def test_add(self):
        self.assertEqual(assemble_lines("add x3, x1, x2")[0], 0x002081B3)

    def test_sub(self):
        self.assertEqual(assemble_lines("sub x3, x1, x2")[0], 0x402081B3)

    def test_lui(self):
        self.assertEqual(assemble_lines("lui a0, 0x12345")[0], 0x12345537)

    def test_sw(self):
        self.assertEqual(assemble_lines("sw x2, 8(x1)")[0], 0x0020A423)

    def test_lw(self):
        self.assertEqual(assemble_lines("lw x2, 8(x1)")[0], 0x0080A103)

    def test_ecall_ebreak(self):
        words = assemble_lines("ecall\nebreak")
        self.assertEqual(words, [0x00000073, 0x00100073])

    def test_beq_forward(self):
        # beq at PC 0, target at PC 8 -> offset 8
        words = assemble_lines("beq x1, x2, done\nnop\ndone:\n    nop")
        # imm 8: imm4_1 = 4 -> bits [11:8] = 0100
        self.assertEqual(words[0], 0x00208463)

    def test_jal_forward(self):
        words = assemble_lines("jal ra, done\nnop\ndone:\n    nop")
        self.assertEqual(words[0], 0x008000EF)

    def test_abi_names(self):
        # sp = x2, t0 = x5
        self.assertEqual(assemble_lines("addi sp, t0, 1")[0],
                         assemble_lines("addi x2, x5, 1")[0])


class TestHiLo(unittest.TestCase):
    TRICKY = [0x12345FFF, 0x00000800, 0xFFFFF800, 0x7FFFFFFF,
              0x80000000, 0xDEADBEEF, 0x00001000, 0x00000FFF, -4096, -1]

    def test_li_reconstructs_value(self):
        """The li expansion (addi, or lui+addi) must reproduce the constant."""
        for val in self.TRICKY:
            with self.subTest(val=hex(val & 0xFFFFFFFF)):
                words = assemble_lines(f"li a0, {val}")
                if len(words) == 1:
                    self.assertTrue(-2048 <= val <= 2047,
                                    "single-instruction li only for 12-bit range")
                    got = sext12(words[0] >> 20) & 0xFFFFFFFF
                else:
                    self.assertEqual(len(words), 2)
                    lui_imm = words[0] >> 12
                    addi_imm = words[1] >> 20
                    got = ((lui_imm << 12) + sext12(addi_imm)) & 0xFFFFFFFF
                self.assertEqual(got, val & 0xFFFFFFFF)

    def test_hi_lo_pair_property(self):
        """(hi << 12) + sext(lo) == val for any 32-bit constant."""
        for val in self.TRICKY:
            with self.subTest(val=hex(val & 0xFFFFFFFF)):
                hi = assembler.parse_imm(f"%hi({val})")
                lo = assembler.parse_imm(f"%lo({val})")
                got = ((hi << 12) + sext12(lo)) & 0xFFFFFFFF
                self.assertEqual(got, val & 0xFFFFFFFF)


class TestStrictness(unittest.TestCase):
    def assert_raises_asm(self, source):
        with self.assertRaises(Exception):
            assemble_lines(source)

    def test_unknown_register_name(self):
        self.assert_raises_asm("addi t9, x0, 1")     # t9 does not exist

    def test_register_number_out_of_range(self):
        self.assert_raises_asm("addi x32, x0, 1")

    def test_immediate_out_of_range_positive(self):
        self.assert_raises_asm("addi x1, x0, 4096")  # 12-bit signed max is 2047

    def test_immediate_out_of_range_marker(self):
        self.assert_raises_asm("addi x1, x0, 0xC0DE")

    def test_shamt_out_of_range(self):
        self.assert_raises_asm("slli x1, x1, 32")

    def test_lui_out_of_range(self):
        self.assert_raises_asm("lui x1, 0x100000")   # 20-bit max is 0xFFFFF

    def test_unresolved_label_beq(self):
        self.assert_raises_asm("beq x1, x2, nowhere")

    def test_unresolved_label_bltu(self):
        # bltu's silent-zero path was the worst offender: no message at all
        self.assert_raises_asm("bltu x1, x2, nowhere")

    def test_unresolved_label_jal(self):
        self.assert_raises_asm("jal ra, nowhere")

    def test_uneval_immediate(self):
        self.assert_raises_asm("addi x1, x0, garbage_expr")

    def test_malformed_memory_operand(self):
        self.assert_raises_asm("lw x1, some_label")  # missing imm(reg) form

    def test_unknown_mnemonic(self):
        self.assert_raises_asm("frobnicate x1, x2")

    def test_byte_directive_rejected(self):
        # .byte emitted 2-hex-digit lines into a word-addressed hex file
        self.assert_raises_asm(".byte 1, 2, 3")

    def test_fill_non_word_rejected(self):
        # .fill with size != 4 advanced the PC in pass 1 but emitted nothing
        self.assert_raises_asm(".fill 4, 1, 0")

    def test_unknown_directive_rejected(self):
        # A typo'd directive silently dropped its data before this check
        self.assert_raises_asm(".wrod 5")


class TestEqv(unittest.TestCase):
    def test_eqv_substitution(self):
        words = assemble_lines(".eqv LIMIT 42\naddi x1, x0, LIMIT")
        self.assertEqual(words[0], assemble_lines("addi x1, x0, 42")[0])

    def test_eqv_token_boundary(self):
        """A constant must not corrupt tokens that merely CONTAIN its name.

        Fixture chosen to genuinely trigger the old naive str.replace bug:
        constant 'A' used to be substituted inside the hex literal 0xAB,
        turning the immediate 0xAB into 0x1B (word 0x01b00113)."""
        words = assemble_lines(".eqv A 1\naddi x2, x0, 0xAB")
        self.assertEqual(words[0], 0x0AB00113)


class TestDirectives(unittest.TestCase):
    def test_word_values(self):
        words = assemble_lines(".word 0xDEADBEEF, 42")
        self.assertEqual(words, [0xDEADBEEF, 42])

    def test_fill_words(self):
        words = assemble_lines(".fill 3, 4, 7")
        self.assertEqual(words, [7, 7, 7])

    def test_word_label_reference(self):
        # A label used in .word must resolve to its byte address
        words = assemble_lines("nop\ntarget:\n    nop\n.word target")
        self.assertEqual(words[2], 4)


if __name__ == "__main__":
    unittest.main()
