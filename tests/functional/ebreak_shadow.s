// Speculative EBREAK in a taken branch's shadow (verifier-written, Phase 2).
//
// Scenario 1: when `blt` resolves TAKEN in EX, the EBREAK directly after it is
// in ID -- the exact cycle where branch_taken_EX and is_ebreak_ID coexist in
// the Hazard Controller's else-if chain. Branch flush must win: the wrong-path
// EBREAK must be killed (flush_EX kills its ID/EX slot) and stall_IF must NOT
// be asserted that cycle, or the PC redirect would be lost (deadlock or wrong
// halt with x31 = 0 -> no signature -> FAIL).
//
// Scenario 2: EBREAK sits in the SECOND shadow slot (still in IF when the
// branch resolves) -- must be killed by flush_ID before ever reaching ID.

.text
.globl _start

_start:
    li  x1, 1
    li  x2, 2

    // === Scenario 1: EBREAK in ID when branch resolves in EX ===
    blt x1, x2, s1_target       // taken: 1 < 2
    ebreak                      // wrong-path EBREAK -- must NOT halt the core
s1_target:

    // === Scenario 2: EBREAK in IF when branch resolves in EX ===
    blt x1, x2, s2_target       // taken
    addi x3, x0, 1              // shadow slot 1 (in ID at resolve)
    ebreak                      // shadow slot 2 (in IF at resolve) -- must not halt
s2_target:

    // Prove execution continued past both shadows
    li  x4, 0x77
    li  x5, 0x77
    bne x4, x5, fail

    li x31, 0xAA                // Signature: PASS
    ebreak

fail:
    li x31, 0xFF                // Signature: FAIL
    ebreak
