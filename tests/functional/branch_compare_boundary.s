// Branch Comparison Boundary Test
// Exercises the signed/unsigned branch comparisons at the values where a
// plain SUB-and-check-sign implementation gives the wrong answer:
//   - BLTU / BGEU must use an UNSIGNED comparison (sign of SUB is meaningless).
//   - BLT / BGE must stay correct even when the subtraction OVERFLOWS
//     (e.g. INT_MIN vs a small positive number).
// Each comparison below is arranged so that a wrong branch direction lands on
// the fail path.

.text
.globl _start

_start:
    // === Test 1: BLTU taken (1 < 0xFFFFFFFF, unsigned) ===
    li  x1, 1
    li  x2, -1                  // 0xFFFFFFFF
    bltu x1, x2, t1_ok          // unsigned: 1 < 4294967295 -> TAKEN
    j fail                      // fall-through means BLTU was wrong
t1_ok:

    // === Test 2: BLTU NOT taken (0xFFFFFFFF < 1 is false, unsigned) ===
    bltu x2, x1, fail           // unsigned: 4294967295 < 1 -> NOT taken

    // === Test 3: BGEU taken (0xFFFFFFFF >= 1, unsigned) ===
    bgeu x2, x1, t3_ok          // unsigned: 4294967295 >= 1 -> TAKEN
    j fail
t3_ok:

    // === Test 4: BGEU NOT taken (1 >= 0xFFFFFFFF is false, unsigned) ===
    bgeu x1, x2, fail           // unsigned: 1 >= 4294967295 -> NOT taken

    // === Test 5: BLT taken under overflow (INT_MIN < 1, signed) ===
    li  x3, 1
    slli x3, x3, 31             // INT_MIN = -2147483648
    li  x4, 1
    blt x3, x4, t5_ok           // signed: -2147483648 < 1 -> TAKEN (SUB overflows)
    j fail
t5_ok:

    // === Test 6: BLT NOT taken (1 < INT_MIN is false, signed) ===
    blt x4, x3, fail            // signed: 1 < -2147483648 -> NOT taken

    // === Test 7: BGE taken under overflow (1 >= INT_MIN, signed) ===
    bge x4, x3, t7_ok           // signed: 1 >= -2147483648 -> TAKEN (SUB overflows)
    j fail
t7_ok:

    // === Test 8: BGE NOT taken (INT_MIN >= 1 is false, signed) ===
    bge x3, x4, fail            // signed: -2147483648 >= 1 -> NOT taken

    // === Test 9: BEQ / BNE sanity ===
    li  x5, 5
    li  x6, 5
    beq x5, x6, t9_ok           // 5 == 5 -> TAKEN
    j fail
t9_ok:
    bne x5, x6, fail            // 5 != 5 is false -> NOT taken
    li  x7, 7
    bne x5, x7, pass            // 5 != 7 -> TAKEN
    j fail

fail:
    li x31, 0xFF                // Signature: FAIL
    ebreak

pass:
    li x31, 0xAA                // Signature: PASS
    ebreak
