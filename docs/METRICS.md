# Performance Metrics Reference

This document explains all performance metrics reported by the RV32I core.

For benchmark-specific information, see [tests/performance/README.md](../tests/performance/README.md).

---

## Core Execution Metrics

### IPC (Instructions Per Cycle)

**Definition:** Number of instructions retired per clock cycle. **Primary efficiency metric.**

**Formula:** `instructions / cycles`

**Range:** 0.0 to 1.0 (theoretical max for single-issue pipeline)

**Interpretation:**
- Higher is better
- Close to 1.0: Efficient pipeline with minimal stalls/flushes
- 0.6-0.8: Typical for loop-heavy code with branches
- Below 0.5: Significant performance issues (many stalls/flushes)

**Why IPC?** Direct measurement of instruction throughput without overlap issues. Industry standard metric.

**Affected by:** Pipeline stalls and flushes

---

### CPI (Cycles Per Instruction)

**Definition:** Average clock cycles needed per instruction.

**Formula:** `cycles / instructions` (inverse of IPC)

**Interpretation:**
- Lower is better
- Minimum value: 1.0 (ideal pipeline)
- Values >2.0 indicate poor performance

---



## Stall & Hazard Metrics

### Stall Rate

**Definition:** Percentage of cycles the CPU is stalled.

**Causes:** Load-use hazards that cannot be resolved by forwarding

**Formula:** `stalls / cycles × 100%`

**Interpretation:**
- Lower is better
- 0%: No load-use hazards or perfect instruction scheduling
- Above 5%: Memory-heavy code with poor scheduling

---

### Forwards Used

**Definition:** Total number of operand forwards performed by the forwarding unit (`FORWARDS` in `perf_counters.txt`).

**Interpretation:**
- Counts each individual operand forward (rs1 and rs2 **independently** — a cycle that forwards both operands adds 2; this per-operand summing is the Phase-1 counter fix)
- High count indicates effective hazard mitigation
- Shows forwarding unit activity

**Note:** This is a raw counter, not a rate. Compare with instructions to assess forwarding density.

---

## Control Flow Metrics

### Branch Rate

**Definition:** Percentage of instructions that are conditional branches.

**Formula:** `conditional_branches / instructions × 100%`

**Interpretation:**
- Algorithm characteristic (not inherently good or bad)
- Above 20%: Control-flow intensive (many loops/conditions)
- Below 5%: Straight-line or memory-bound code

---

### Jump Rate

**Definition:** Percentage of instructions that are jumps (JAL/JALR).

**Formula:** `jumps / instructions × 100%`

**Interpretation:**
- High (above 10%): Function-call heavy code
- Low (below 1%): Long basic blocks, minimal function calls

---

### Flush Rate

**Definition:** Percentage of cycles wasted due to pipeline flushes.

**Causes:** Branch mispredictions (core uses static "not taken" predictor)

**Formula:** `flushes / cycles × 100%`

**Interpretation:**
- Lower is better
- Backward branches (loops) always mispredict when taken
- Above 10%: Branch-heavy code with many mispredictions

**Note:** Cannot be optimized (static predictor limitation). The `FLUSHES`
counter also includes the pipeline **drain cycles when an `EBREAK` halts** the
program (Phase-2 in-flight halt), so a short program shows a few flush cycles
even with no mispredicted branches.

---

### Flush Count

**Definition:** Total number of pipeline flush cycles (`FLUSHES`).

**Interpretation:**
- Caused by branch/jump taken (static not-taken predictor)
- Also includes the EBREAK halt drain cycles (see Flush Rate note above)
- High flush count indicates control-intensive code

---

## Instruction Mix

Breakdown of retired instructions by type. Shows workload characteristics.

### ALU R-type
Register-register operations: `add`, `sub`, `and`, `or`, `xor`, `sll`, `srl`, `sra`, `slt`, `sltu`

### ALU I-type
Immediate operations: `addi`, `andi`, `ori`, `xori`, `slli`, `srli`, `srai`, `slti`, `sltiu`

### Load
Memory read operations: `lw`, plus the sub-word variants `lh`, `lb`, `lhu`,
`lbu`, which select a byte/halfword lane in the MEM stage and sign- or
zero-extend it.

### Store
Memory write operations: `sw`, plus `sh`/`sb`, which write only their own byte
lanes via the data memory's byte enables.

Sub-word accesses cost exactly the same as word accesses -- one MEM cycle, no
extra stall -- so they do not change CPI. See the
[alignment policy](ARCHITECTURE.md#alignment-policy) for how misaligned
addresses behave.

### Branch
Conditional branches: `beq`, `bne`, `blt`, `bge`, `bltu`, `bgeu`

### Jump
Unconditional jumps: `jal`, `jalr`

### System
`SYSTEM` opcode (`0x73`): `ebreak` (ends the program) and `ecall` (retires as a
NOP — no trap environment).

### Other
Less common instructions: `lui`, `auipc`

**Usage:** Understand workload balance and identify bottlenecks.

---

## Interpreting Metrics for Optimization

### High Stall Rate?

**Possible Causes:**
- Many load-use dependencies
- Poor instruction scheduling

**Optimization:**
- Reorder instructions to avoid load-use patterns
- Insert independent instructions between load and use
- Reduce memory access frequency

---

### High Flush Rate?

**Possible Causes:**
- Many backward branches (loops)
- Branch-heavy algorithms

**Notes:**
- Often unavoidable (static predictor)
- Backward branches (loops) always taken → always mispredicted
- Algorithm characteristic, not necessarily a problem

---

### Low IPC with Low Stalls?

**Likely Cause:** High flush rate (branch mispredictions)

**Analysis:**
- Check flush rate and branch rate
- May be algorithm characteristic (loop-heavy code)

---

### High Jump Rate?

**Cause:** Function call overhead

**Optimization:**
- Consider function inlining for hot paths
- Reduce call depth if possible

**Note:** Some algorithms inherently require many calls (recursion).

---

### Low IPC?

**Causes:** Combination of stalls and flushes

**Analysis:**
- Check stall rate and flush rate
- High flush rate → branch-heavy code (control hazards)
- High stall rate → memory dependencies (data hazards)
- Identify dominant bottleneck and apply targeted optimizations

---

## Baseline Comparison

Baseline metrics are stored in `tests/performance/expected.json`.

Use regression testing to compare current performance (exits non-zero if a regression is detected, so it can gate CI):
```bash
./runner.py test --performance --check-regression
```

The tracked keys are defined once in `tools/performance_summary.py` as
`BASELINE_METRIC_KEYS` (`ipc`, `cycles`, `instructions`, `stall_rate`,
`flush_rate`, `branch_rate`, `jump_rate`) — `regression_checker.py` and the
baseline consume exactly that set.

**Tolerance Thresholds:**
- IPC: ±2%
- Stall Rate: ±1 percentage point
- Flush Rate: ±1 percentage point
- Cycles: ±5%
- Instructions: ±1% (should be very stable)

See `expected.json` file for complete tolerance configuration.

---

## Related Documentation

- **Benchmarks:** [tests/performance/README.md](../tests/performance/README.md)
- **Architecture:** [ARCHITECTURE.md](ARCHITECTURE.md)
- **Main README:** [../README.md](../README.md)
