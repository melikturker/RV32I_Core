# RV32I Core Architecture

## 📌 Navigation
*   [Return to Main README](../README.md)
*   [Metrics Reference](METRICS.md)
*   [Pipeline Stages](#pipeline-stages)
*   [Hazard Management](#hazard-management)
*   [Memory System](#memory-system)
*   [Alignment Policy](#alignment-policy)

---

## Overview

The RV32I core utilizes a **classic 5-stage pipeline** microarchitecture (Fetch, Decode, Execute, Memory, Writeback). It is designed to execute the RISC-V 32-bit Integer Base (RV32I) instruction set with full hazard detection and forwarding capabilities.

---

## Pipeline Stages

### 1. IF (Instruction Fetch)
**Logic:** Defined in `Core.v`, utilizes `PC.v`

**Responsibilities:**
- Program Counter (PC) update
- Instruction Memory access
- Next PC calculation (PC+4 or branch/jump target)

**Components:**
- `PC.v`: Program Counter register

---

### 2. ID (Instruction Decode)
**Logic:** Defined in `Core.v`, utilizes `Decoder.v`, `Control_Unit.v`, `RF.v`, `Imm_Unit.v`

**Responsibilities:**
- Control signal generation
- Register File read (rs1, rs2)
- Immediate value extraction and sign-extension
- Hazard detection logic (Stall/Flush generation)

**Key Components:**
- `Decoder.v`: Instruction field extraction
- `Control_Unit.v`: Main opcode decoder
- `RF.v`: Register File (32 x 32-bit registers)
- `Imm_Unit.v`: Immediate generator

---

### 3. EX (Execute)
**Logic:** Defined in `Core.v`, utilizes `ALU.v`, `Branch_Unit.v`

**Responsibilities:**
- ALU operations
- Branch condition evaluation
- Branch/jump target address calculation
- Forwarding multiplexer selection

**Key Components:**
- `ALU.v`: Arithmetic Logic Unit
- `Branch_Unit.v`: Control-flow evaluation logic

**ALU operand-1 mux (`op1_sel`):** most instructions drive the ALU's first
operand with the (forwarded) `rs1` value. `AUIPC` sets `op1_sel = 1` so the
ALU's first operand is the instruction's own PC, computing `rd = PC + imm`
(`Control_Unit.v` sets the mux; `Core.v` selects `PC_EX` vs `fwd_data1`).

---

### 4. MEM (Memory Access)
**Logic:** Defined in `Core.v`

**Responsibilities:**
- Data Memory access (word, halfword and byte loads/stores)
- Sub-word load extension and sub-word store lane alignment
- Memory-mapped I/O (VRAM writes at `0x8000` via SoC.v)

**Key Components:**
- `src/core/modules/Load_Unit.v`: sub-word load extension (LB/LH/LBU/LHU)
- `src/core/modules/Store_Unit.v`: sub-word store lane shift + byte enables (SB/SH)
- `src/memory/D_mem.v`: Data RAM (word-addressed, byte-enabled writes)
- `src/peripherals/Video_Mem.v`: Dedicated VRAM (write-only from the core)

**Why the sub-word units live in MEM, not WB:** `Load_Unit`'s output is what the
EX-stage forwarding muxes bypass (`Core.v`, `fwd_data1`/`fwd_data2`), not just
what the MEM/WB register captures. Extending in WB would mean the MEM→EX bypass
carried the raw, unextended word.

> **Naming convention.** A bypass is named after the stage the value is
> sitting in when it is forwarded: *MEM→EX* is `fwd_sel == 2'b01` (from the
> EX/MEM register, one instruction back), *WB→EX* is `fwd_sel == 2'b10` (from
> the MEM/WB register, two instructions back). `Core.v`, the hazard tests and
> `tests/README.md` all use this convention. When it matters, cite the selector
> value as well.

Be precise about how much that argument is worth, because it is less than it
looks. **No ordinary consumer reaches the MEM→EX bypass (`fwd_sel == 2'b01`)
with a load in MEM.**
`Hazard_Controller`'s load-use interlock inserts a bubble in front of any
instruction that depends on a load, so the consumer arrives in EX when the load
is already in WB. What *does* reach the `is_load_MEM` arm is a **SYSTEM
instruction directly behind a load**: the interlock's ebreak arm outranks its
load-use arm, so no bubble is inserted. Two shapes qualify, and
`is_ebreak_ID = (opcode == SYSTEM) && instr[20]` is why:

| Sequence | Which mux | Why |
|---|---|---|
| load writing `x1`, then `EBREAK` | `fwd_sel_B` | `EBREAK` = `0x00100073` carries `x1` in its `rs2` *field* despite reading no register |
| load, then `csrrw`/`csrrs` with an **odd CSR address** reading that register | `fwd_sel_A` **and** `fwd_sel_B` | `instr[20]` is `csr[0]`, so any odd CSR sets the ebreak flag; unlike `EBREAK`, a CSR instruction names a real `rs1` |

Measured: `lw x5, 0(x2)` then `csrrs x0, 0x005, x5` drives both muxes down this
arm (`fwd_sel_A = fwd_sel_B = 2'b01`, `is_load_MEM = 1`, `rs1_addr_EX = x5`).

Nothing observable depends on it in either shape: SYSTEM gets
`we_reg = we_mem = 0` from `Control_Unit` and `Branch_Unit`'s default leaves
control flow untouched, so the forwarded value is discarded. Replacing that arm
with a constant leaves the entire functional suite green.

So MEM placement is **defence in depth, not a bug fix**: it makes the bypass
correct by construction rather than by trusting the interlock, and it keeps
`funct3` out of the MEM/WB register, since the value stored there is already
final. `tests/debug/load_ebreak_bypass.s` carries the full priority-ordering
argument and a VCD recipe for re-measuring it.

*(Instruction memory `src/memory/I_mem.v` is accessed in the IF stage.)*

---

### 5. WB (Writeback)
**Logic:** Defined in `Core.v`

**Responsibilities:**
- Result selection (ALU result vs Load data vs PC+4)
- Register File write
- Instruction retirement monitoring (PMU interaction)

---

## Hazard Management

### Data Hazards (Read-After-Write)

**Problem:** Instruction needs data from previous instruction before it's written back.

**Solutions:**

#### 1. Data Forwarding
**Module:** `Forwarding_Unit.v`

Forwards data directly from EX/MEM or MEM/WB stages to EX stage inputs, bypassing the register file.

**Forwarding Paths:**
- MEM → EX, `fwd_sel == 2'b01`: from the EX/MEM register, to the next
  instruction (distance 1)
- WB → EX, `fwd_sel == 2'b10`: from the MEM/WB register, ALU or load result
  (distance 2)

**Coverage:** Resolves most RAW hazards without stalling.

#### 2. Pipeline Stalls
**Module:** `Hazard_Controller.v`

Stalls the pipeline when forwarding cannot resolve the hazard (load-use case).

**Load-Use Hazard:**
- Load instruction in EX stage
- Next instruction in ID needs loaded data
- `Hazard_Controller` stalls IF and ID for 1 cycle and flushes EX (injects NOP)

---

### Control Hazards (Branches/Jumps)

**Problem:** Branch/jump target not known until EX stage, but IF has already fetched next instruction.

**Solution:** Pipeline Flush

**Strategy:**
- Static "not taken" prediction (assume branches not taken)
- If branch actually taken → flush IF and ID stages
- Jump instructions (JAL/JALR) always flush

**Performance Impact:**
- 2-cycle penalty for taken branches
- Backward branches (loops) always taken → always flushed

**Branch condition resolution:** rather than a bespoke comparator, the branch
condition reuses the ALU. `Control_Unit.v` picks the ALU op by `funct3`:

| Branch | ALU op | Flag read by `Branch_Unit.v` |
|--------|--------|------------------------------|
| `BEQ` / `BNE` | `SUB` | `zero_flag` (result == 0) |
| `BLT` / `BGE` | `SLT` | `lt_flag` = `alu_out[0]` (signed less-than) |
| `BLTU` / `BGEU` | `SLTU` | `lt_flag` = `alu_out[0]` (unsigned less-than) |

`Branch_Unit.v` then reads `zero_flag`/`lt_flag` in EX and asserts
`branch_taken`. This is the Phase-1 fix that made `BLTU`/`BGEU` (and signed
overflow cases for `BLT`/`BGE`) correct — the previous design misused a raw
subtraction sign bit.

---

## System Instructions & Program Termination

`EBREAK` and `ECALL` share the `SYSTEM` opcode (`7'b1110011`) and differ only in
`instr[20]` (`imm[0]`): `EBREAK` sets it, `ECALL` clears it. This core has no
trap environment, so:

- **`ECALL`** retires as a plain `NOP` (no effect).
- **`EBREAK`** ends the program. It is detected in ID (`is_ebreak_ID`) and the
  1-bit flag is piped to WB, where `program_finished = valid_WB && is_ebreak_WB`
  fires exactly when the `EBREAK` retires — so termination is precise (an earlier
  design terminated on *any* `SYSTEM` opcode, which also killed the instruction
  after an `ECALL`).

**In-flight halt (Phase 2):** while an `EBREAK` is anywhere in ID..MEM, the
Hazard Controller asserts `stall_IF`, freezing fetch so no younger instruction is
speculatively fetched behind a halting `EBREAK`. (In real hardware the halt
releases after retirement; a sticky halted flag would be needed for a permanent
board-level halt.)

---

## Memory System

### Harvard Architecture
Separate instruction and data memory spaces for parallel access.

**Instruction Memory (`src/memory/I_mem.v`):**
- Read-only ROM during execution
- Loaded from the assembled `.hex` file at simulation start

**Data Memory (`src/memory/D_mem.v`):**
- Read/write during execution, **word-addressed** (`address[31:2]`)
- Depth derived from the VRAM base: `DEPTH_WORDS = ADDR_TOP >> 2` = **8192 words**
  covering exactly `[0x0000, 0x8000)`
- Writes are **byte-granular**: a 4-bit `be` input enables each byte lane
  independently, so `SB`/`SH` leave the rest of the word alone. Reads always
  return the whole word; the core's `Load_Unit` picks the lane out of it.

### Sub-word Loads and Stores

`funct3` is piped from EX into MEM (`funct3_MEM`) and drives two combinational
units in the MEM stage:

| Unit | Job |
|------|-----|
| `Store_Unit.v` | Shifts `rs2` into the lane `address[1:0]` points at and produces the byte enables (`SB` → one lane, `SH` → two, `SW` → all four). |
| `Load_Unit.v` | Shifts the addressed lane down out of the returned word and sign-extends (`LB`, `LH`) or zero-extends (`LBU`, `LHU`) it. `LW` passes the word through. |

The same lane-shifted data and byte enables feed **both** D-RAM and the VRAM
path, so sub-word stores work against the framebuffer too (the DPI bridge in
`sim/sim_vram_dpi.cpp` does the read-modify-write). That path is covered by
`tests/tools/test_vram_subword.py`, which runs the simulator and asserts the
dumped framebuffer, since the core itself cannot read VRAM back.

`funct3` values that are not legal load/store sizes (`3`, `6`, `7` for loads,
`3`–`7` for stores) degrade to a word access. This core has no illegal
instruction trap.

### Alignment policy

This core has **no trap environment**, so a misaligned data access is never
reported. It is defined away instead:

| Access | `address[1:0]` | Behavior |
|--------|----------------|----------|
| `LW` / `SW` | any | Bits `[1:0]` are **ignored**. The access is silently redirected to the word containing the address. |
| `LB` / `LBU` / `SB` | any | Bits `[1:0]` select the byte lane. Always exact. |
| `LH` / `LHU` / `SH` | `0`, `1`, `2` | Bits `[1:0]` select the first byte lane. The halfword lies wholly inside one word, so this matches the RISC-V definition — including the misaligned case `[1:0] == 1`. |
| `LH` / `LHU` / `SH` | `3` | The halfword would straddle two words. **UNDEFINED**: the byte that falls in the next word is dropped (the enable shifts out of `be`, and the load shifts in a zero). No trap, no stall, no second memory cycle. |

Programs that need spec-exact misaligned halfword access at `address[1:0] == 3`
must split it into two byte accesses themselves.

### Memory Map (hard partition at the VRAM base)

The data address space is partitioned at the VRAM base `0x8000`. Within the RTL
there is a single source of truth — `Core.v`'s `VRAM_BASE`, passed into `D_mem`
as `ADDR_TOP`, so the address decode and the array depth cannot drift apart:

| Range | Region | Access |
|-------|--------|--------|
| `[0x0000, 0x8000)` | D-RAM (`D_mem.v`) | Read / write |
| `[0x8000, ...)` | VRAM (`Video_Mem.v`) | **Write-only; reads return 0** |

**Store Operations:**
- Addresses `< 0x8000` → D-RAM only
- Addresses `≥ 0x8000` → VRAM only (the D-RAM write is gated off, so the two
  regions never alias)

**Loads** from the VRAM region read back as `0` (VRAM is write-only from the
core's perspective), keeping the partition clean.

> **`VRAM_BASE` is not a tunable knob.** The single-source-of-truth property is
> about the RTL only. The value is pinned outside the RTL as well: Verilator
> names the generated class after the parameter, so changing `VRAM_BASE` renames
> `VSoC_D_mem` to e.g. `VSoC_D_mem__A10000`, and `sim/sim_headless.cpp:9,14`
> hard-codes `#include "VSoC_D_mem.h"` — the build then fails outright
> (`fatal error: VSoC_D_mem.h: No such file or directory`; a partial rebuild
> instead reports `invalid use of incomplete type`). The DPI bridge in
> `sim/sim_vram_dpi.cpp` also hard-codes `0x8000` when converting an address to
> a framebuffer offset. Retuning the map means editing the simulator wrappers
> too; it is not a one-line parameter change.

**VRAM (Video Memory):**
- Base address: `0x8000`
- Resolution: 320×240 pixels
- Format: 32-bit ARGB (4 bytes per pixel)
- Interface: SDL2 rendering (scaled 2x to 640×480 window)
- Sub-word stores are supported: the core sends `video_be` alongside the
  lane-shifted `video_data`, and `dpi_vram_write(addr, data, be)` in
  `sim/sim_vram_dpi.cpp` read-modify-writes the pixel word. So `sb` can change
  one colour channel of a pixel without touching the other three.
- The refresh register (`0x54000`) and the debug print register (`0x60000`) are
  side-effect triggers rather than storage, and they are **word-only**. They
  ignore the byte enables *and* the access size, and they are matched on the
  exact address:

  | Store | Effect |
  |---|---|
  | `sw` at the register address | fires, full 32-bit value |
  | `sb` / `sh` at the register address | fires, and still delivers the **full 32-bit** register value, not the byte or halfword — `Store_Unit` only lane-*shifts* the data, and the C++ side never masks it |
  | any store at address+1..+3 | **silently dropped** — the address does not match, and it is below neither `VRAM_SIZE_BYTES` nor any other case |

  Measured: `sw`, then `sb`, then `sh` of `0x11223344` at `0x60000` each print
  `287454020` (= `0x11223344`); `sb` at `0x60001`, `0x60002`, `0x60003` print
  nothing at all. Treat these addresses as word-wide registers; sub-word access
  to them is not meaningful.

---

## Register File

**Specification:**
- 32 general-purpose registers (x0-x31)
- 32-bit width per register
- x0 hardwired to zero
- 2 read ports, 1 write port

**Special Registers:**
- x0: Always zero (writes ignored)
- x1 (ra): Return address (convention)
- x2 (sp): Stack pointer (convention)

---

## Performance Monitoring

`Perf_Unit.v` accumulates the following 64-bit counters while `test_enable` is
high, and writes them to `logs/perf_counters.txt` in its `final` block. These are
the exact keys emitted (no derived rates — those are computed by the Python
tooling):

**Cycle / retirement:**
- `CYCLES` — total cycles
- `INSTRUCTIONS` — instructions retired
- `STALLS` — stall cycles
- `FLUSHES` — flush cycles (**includes the EBREAK drain cycles** added in Phase 2)

**Hazard / forwarding:**
- `FORWARDS` — operand forwards, counted **per operand** (rs1 and rs2 tallied
  independently in a single summed assignment — the Phase-1 fix; a cycle that
  forwards both operands adds 2)

**Control flow:**
- `COND_BRANCHES` — taken conditional branches
- `UNCOND_BRANCHES` — taken unconditional jumps (JAL/JALR)

**Instruction mix (by retired opcode):**
- `ALU_R`, `ALU_I`, `LOAD`, `STORE`, `BRANCH`, `JUMP`, `SYSTEM`

There is no "bubble" counter and no separate "RAW hazards detected" counter;
forwarding activity is captured by `FORWARDS` and stalls by `STALLS`.

See [METRICS.md](METRICS.md) for the derived rates and their interpretation.

---

## Pipeline Control Signals

**Key Control Signals:**

| Signal | Purpose |
|--------|---------|
| `RegWrite` | Enable register file write |
| `MemRead` | Enable data memory read |
| `MemWrite` | Enable data memory write |
| `ALUSrc` | ALU operand source (register/immediate) |
| `MemtoReg` | Writeback source (ALU/memory) |
| `Branch` | Conditional branch instruction |
| `Jump` | Unconditional jump instruction |
| `ALUOp` | ALU operation code |

**Pipeline Registers:**
- IF/ID: Instruction, PC
- ID/EX: Control signals, operands, PC
- EX/MEM: ALU result, control signals, operands
- MEM/WB: Result, control signals

---

## Simulation Modes

### Headless Mode
**Build target:** `headless`

- Fast cycle-accurate simulation
- No graphical output
- Used for regression testing
- Verilator C++ compilation

### GUI Mode
**Build target:** `gui`

- Real-time SDL2 visualization
- VRAM (320x240) scaled to 640×480 window
- ~60 FPS target
- Selected for files under `app/` by default, or forced with `runner.py run --gui`

### Coverage Mode
**Build target:** `coverage`

- Verilator coverage instrumentation
- Generates coverage.dat
- Annotated source reports
- Line and toggle coverage

---

## Testing & Verification

**Test Categories:**
1. **Functionality Tests** - Correctness validation
2. **Performance Benchmarks** - Performance characterization
3. **Random Tests** - Stress testing with random instruction streams

See [Performance Benchmarks](../tests/performance/README.md) for details.

---

## Related Documentation

- **[Metrics Reference](METRICS.md)** - Performance metric definitions
- **[Performance Benchmarks](../tests/performance/README.md)** - Benchmark suite guide
- **[Main README](../README.md)** - Project overview

---

## Implementation Files

**Top-Level:**
- `src/SoC.v`: Top-level SoC (Core + memories + Video Memory)
- `src/core/Core.v`: Unified pipeline core

**Execution Modules (src/core/modules/):**
- `src/core/modules/ALU.v`
- `src/core/modules/Branch_Unit.v`
- `src/core/modules/Control_Unit.v`
- `src/core/modules/Decoder.v`
- `src/core/modules/Imm_Unit.v`
- `src/core/modules/Load_Unit.v`
- `src/core/modules/PC.v`
- `src/core/modules/RF.v`
- `src/core/modules/Store_Unit.v`

**Pipeline Utilities (src/core/utils/):**
- `src/core/utils/Forwarding_Unit.v`
- `src/core/utils/Hazard_Controller.v`
- `src/core/utils/Perf_Unit.v`
- `src/core/utils/Pipeline_Reg.v`

**System & Memory:**
- `src/memory/I_mem.v` — instruction ROM
- `src/memory/D_mem.v` — data RAM
- `src/peripherals/Video_Mem.v` — VRAM
