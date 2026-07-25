# Helper Tools

This directory contains Python scripts used by `runner.py` for build, test, and analysis tasks.

Most users should interact with these via `runner.py`, but they can be used standalone for debugging.

---

## Core Tools

### assembler.py
**Usage:** `python3 assembler.py input.s output.hex`
- Converts RISC-V assembly (`.s`) to machine code (`.hex`).
- **Multi-pass Architecture**: 
  - **Pre-expansion**: Fully expands all pseudo-instructions (including math ops) before Pass 1 for accurate PC calculation.
  - **Pass 1**: Accurate label resolution across code and data sections.
  - **Pass 2**: Final binary generation.
- **Features**: Handles the implemented RV32I instructions, data directives (`.word`, `.fill`, `.align`, etc.), and `.math_mode`.
- **Strict by design**: errors raise `AsmError` and abort assembly with a
  message and non-zero exit — it never silently emits a zero word. This catches
  unknown mnemonics/registers, unresolved labels, misaligned branch/jump targets,
  and **out-of-range immediates** (range-checked per instruction format).
- Generates hex format compatible with Verilog `$readmemh`.

### random_instruction_test_gen.py
**Usage:** `python3 random_instruction_test_gen.py --out test.hex --count 100`
- Generates valid random RISC-V instruction streams.
- Avoids infinite loops (backward branches limited).
- Ensures register usage validity (e.g., x0 always 0).
- Used for stress testing the pipeline.

---

## Performance Analysis Tools

### performance_summary.py
**Usage:** (Internal, called by runner.py)
- Parses `logs/perf_counters.txt`.
- Generates categorized summary tables (Memory, Algorithm, **Math Library**).
- Handles metrics calculation (IPC, stall rates, etc.) with high-precision (K and .2fK) formatting.

### regression_checker.py
**Usage:** (Internal)
- Compares current performance metrics against `tests/performance/expected.json`.
- Calculates deltas (absolute and relative).
- Determines PASS/FAIL status based on tolerances.

### performance_report.py
**Usage:** (Internal)
- Generates detailed per-benchmark reports (used with `--verbose`).
- Prints instruction mix and hazard details.

---

## Verification Tools

### isa_full_coverage_gen.py
**Usage:** `python3 isa_full_coverage_gen.py [--output PATH]`
- Generates a single test exercising all 38 RV32I base instructions.
- **Default output:** `tests/functional/isa_full_coverage.s` (override with `--output`/`-o`).
- The generated test uses the **`x31` signature convention** (`0xAA` = pass via
  fall-through, `0xFF` = fail via the `test_fail` path) so it self-checks under
  the simulator like every other functional test.
- Run manually only when the ISA/decode changes; regenerating is byte-stable.

### subword_diff_gen.py
**Usage:** `python3 subword_diff_gen.py --seed N [--out PATH]`
- Generates a self-checking random **differential** test for the sub-word memory
  operations (`LB/LH/LBU/LHU/SB/SH`, plus `LW/SW`).
- Every expected value comes from an independent little-endian **byte-array**
  reference model. The model is structured nothing like the DUT (which is
  word-wide with lane shifts and byte enables), so a lane, endianness or
  extension error shows up as a disagreement instead of cancelling out.
- Only spec-defined accesses are emitted: no halfword at `addr[1:0] == 3` and no
  misaligned word, so each check is the RISC-V answer rather than a restatement
  of this core's own [alignment policy](../docs/ARCHITECTURE.md#alignment-policy).
- Writes to stdout unless `--out` is given. Output is not committed.
- A **pinned** seed set runs in CI and the pre-push hook via
  `tests/tools/test_subword_diff.py`. Sweep wider seeds by hand when hunting for
  new failures, and add any seed that fails to that pinned set.

---

## Simulation Screenshots (VRAM → PNG)

Both simulators can dump the 320×240 VRAM framebuffer as a PNG, using the
vendored single-header encoder `sim/common/stb_image_write.h`.

**Via runner.py** (recommended):
```bash
# Save the final framebuffer at program finish (headless or GUI)
./runner.py run app/xor_patterns.s --headless --screenshot
# -> logs/screenshots/<app>_<timestamp>.png   (path printed on completion)

# Choose an explicit path
./runner.py run app/colors.s --screenshot my_shot.png
```

**Under the hood:** `--screenshot` passes `+DUMP_VRAM=<path>` to the simulator.
- Headless (`sim_headless`): dumps once at program finish (`EBREAK`).
- GUI (`sim_gui`): dumps at program finish, and the **`S`** key saves a
  timestamped PNG to `logs/screenshots/` at any time.

Screenshots land in `logs/screenshots/` (auto-created by `runner.py`).

---

## VCD Analyzer

### vcd_analyzer.py
**Purpose:** Generate text-based analysis from VCD waveform files

**Usage via runner.py** (recommended):
```bash
./runner.py run test.s --trace --analyze=MODE
```

**Standalone usage**:
```bash
python3 vcd_analyzer.py input.vcd output_dir/
```

**Output:** `logs/traces/<name>_<timestamp>/`. The analyzer supports **4 trace
types** (`exec`, `pipeline`, `events`, `state`); when run via `runner.py` each is
written as `<type>.txt`.

---

### Analysis Modes

#### `--analyze=all` (Full Analysis)
Generates all 4 trace files:
- **exec.txt**: Execution trace (PC + instruction flow)
- **pipeline.txt**: Pipeline stage visualization (IF/ID/EX/MEM/WB)
- **events.txt**: Branch/hazard/system events
- **state.txt**: Final signal states

**Use case:** Comprehensive debugging session

#### `--analyze=minimal` (Quick Check)
Generates:
- **exec.txt**: PC + instruction disassembly
- **pipeline.txt**: 5-stage PC propagation

**Use case:** Quick execution flow check

#### `--analyze=debug` (Bug Hunting)
Generates:
- **pipeline.txt**: Stage-by-stage visualization
- **events.txt**: Critical events (branches, flushes)

**Use case:** Debugging pipeline bugs, flush timing issues

#### `--analyze=exec,pipeline,events` (Custom)
Comma-separated list of desired trace types (`exec`, `pipeline`, `events`, `state`).

**Use case:** Pick exactly what you need

---

### Trace Type Details

#### 1. Execution Trace (`exec.txt`)
PC-level instruction flow with disassembly:
```
Cycle    | PC         | Hex        | Disassembly
---------|------------|------------|---------------------------
6        | 0x00000014 | 0x00100073 | ebreak
7        | 0x00000008 | 0x00000013 | addi x0, x0, 0
```
**Usage:** Track program flow, verify instruction sequence

#### 2. Pipeline Trace (`pipeline.txt`)
Hybrid format showing all 5 stages + control signals:
```
Cycle  | IF_PC    ID_PC    EX_PC    MEM_PC   WB_PC    | EX_op  Flush Stall
-------|----------------------------------------------|---------------------
6      | 00000014 00000010 0000000c 00000008 00000004 | 0x63   1     0
```
**Usage:** Visualize pipeline propagation, spot flush/stall issues

#### 3. Events Trace (`events.txt`)
Categorized events (branch/hazard/system):
```
=== BRANCH EVENTS ===
Cycle  | PC         | Taken | Flush
-------|------------|-------|-------
6      | 0x0000000c | YES   | 1

=== SYSTEM EVENTS ===
Cycle  | Event           | PC
-------|-----------------|----------
9      | EBREAK/ECALL    | 0x00000000
```
**Usage:** Branch prediction analysis, event tracking

#### 4. Final State (`state.txt`)
All signal values at last cycle:
```
=== AVAILABLE SIGNALS (Final Cycle) ===
PC_IF                = 0x00000010 (16)
opcode_WB            = 0x00000073 (115)
flush                = 0x00000000 (0)
```
**Usage:** Final state verification, signal inspection

---

### Example Workflows

**Scenario 1: Loop not working**
```bash
./runner.py run loop.s --trace --analyze=debug
# Check: events.txt (branch taken/not-taken)
# Check: pipeline.txt (flush/stall timing)
```

**Scenario 2: Quick execution check**
```bash
./runner.py run test.s --trace --analyze=minimal
# Check: exec.txt (instruction flow)
```

**Scenario 3: Pipeline hazard analysis**
```bash
./runner.py run hazard_test.s --trace --analyze=pipeline,events
# Check: pipeline.txt (stalls/forwards)
# Check: events.txt (hazard events)
```

---

### Output Location

All traces go to: `logs/traces/TEST_TIMESTAMP/`

**Example:**
```
logs/
├── waveforms/
│   └── counter_loop_20251225_160237.vcd
└── traces/
    └── counter_loop_20251225_160237/  ← Matches VCD timestamp!
        ├── exec.txt
        ├── pipeline.txt
        ├── events.txt
        └── state.txt
```

**Cleanup:** `rm -rf logs/traces/*` to remove old traces

