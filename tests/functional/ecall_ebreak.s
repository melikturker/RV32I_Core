// ECALL vs EBREAK Test
// Only EBREAK must end the program. ECALL has no environment to trap into on
// this core, so it retires as a plain NOP and execution continues.
//
// The program executes an ECALL and then keeps running: it performs a
// computation AFTER the ECALL and only then writes the PASS signature and
// halts on EBREAK. On a core that terminates on any SYSTEM opcode, the ECALL
// halts first with x31 still 0 -> no valid signature -> FAIL (the "red"
// evidence). A correct core runs past the ECALL and reaches the PASS path.

.text
.globl _start

_start:
    li x5, 0                    // running accumulator, proves execution continued

    ecall                       // must retire as a NOP, NOT terminate

    // --- everything below only runs if ECALL did not halt the program ---
    addi x5, x5, 7              // x5 = 7
    addi x5, x5, 8              // x5 = 15
    li x6, 15
    bne x5, x6, fail            // confirm the post-ECALL computation actually ran

    li x31, 0xAA                // Signature: PASS
    ebreak

fail:
    li x31, 0xFF                // Signature: FAIL
    ebreak
