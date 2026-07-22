// Perf micro-test: double operand forwarding in a single cycle.
//
// This is NOT a signature/functional test -- it exists to exercise the
// Perf_Unit FORWARDS counter. The `add x3, x1, x2` below needs BOTH source
// operands forwarded in the same EX cycle:
//   - x1 was written two instructions earlier -> forwarded from the WB stage
//   - x2 was written one instruction earlier  -> forwarded from the MEM stage
// So this single instruction must contribute exactly 2 to FORWARDS. No other
// instruction here reads a recently-written register (all others read x0), so
// the whole program's FORWARDS count should be exactly 2.
//
// Run with: ./runner.py run tests/debug/perf_double_forward.s --perf
// then read FORWARDS in logs/perf_counters.txt.

.text
.globl _start

_start:
    addi x1, x0, 10             // write x1 (reads x0 -> no forward)
    addi x2, x0, 20             // write x2 (reads x0 -> no forward)
    add  x3, x1, x2             // reads x1 (WB) + x2 (MEM) -> 2 forwards
    li   x31, 0xAA             // clean exit signature (reads x0 -> no forward)
    ebreak
