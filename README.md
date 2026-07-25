# RV32I Core

![CI](https://github.com/melikturker/RV32I_Core/actions/workflows/ci.yml/badge.svg)
![License](https://img.shields.io/badge/license-MIT-blue.svg)
![Verilog](https://img.shields.io/badge/verilog-2005-green.svg)
![Simulation](https://img.shields.io/badge/simulation-verilator-orange.svg)

## 📖 Overview

**RV32I Core** is a cycle-accurate, 5-stage pipelined RISC-V processor implementation written in Verilog. It implements the **RV32I integer instruction set**, including the sub-word memory operations (`LB/LH/LBU/LHU`, `SB/SH`), and is designed for education, simulation, and experimentation. Misaligned accesses are never trapped -- see the [alignment policy](docs/ARCHITECTURE.md#alignment-policy) for exactly what they do instead.

Key highlights:
*   **5-Stage Pipeline:** Classic Fetch, Decode, Execute, Memory, Writeback architecture.
*   **Hazard Management:** Full checking for RAW hazards (Forwarding/Stalling) and Control hazards (Branch Prediction/Flushing).
*   **Visual Simulation:** Includes a custom **SDL2-based GUI** for real-time visualization of the VRAM (320x240 32-bit Color).
*   **Optimized Math Library:** High-performance software implementations for `mul`, `div`, and `pow` with up to 184x speedup.
*   **Robust Verification:** Comprehensive suite of functional tests, random instruction labeling, and modular performance benchmarks with automated regression tracking.

This project serves as a clean reference implementation for understanding processor microarchitecture and pipeline controls.

<p align="center">
  <img src="docs/videos/audio_bars.gif" width="45%" />
  <img src="docs/videos/bouncing_square.gif" width="45%" />
</p>

## 📌 Navigation
*   [Features](#-features)
*   [Architecture](#-architecture)
*   [Directory Structure](#-directory-structure)
*   [Quick Start](#-quick-start-cli)
*   [Verification & Coverage](#-verification--coverage)
*   [Applications & Demos](#-applications--demos)
*   [Documentation](#-documentation)

---

## ✨ Features

### Processor Core
*   **Architecture**: RISC-V 32-bit Integer Base (RV32I).
*   **Microarchitecture**: Unified 5-Stage Pipeline (Fetch, Decode, Execute, Memory, Writeback).
*   **Hazard Management**: 
    *   **Forwarding Unit**: Resolves Data Hazards (RAW) via ALU-ALU and MEM-ALU paths.
    *   **Hazard Controller**: Resolves Load-Use hazards (Stall) and Control hazards (Flush).
*   **Performance Monitoring Unit (PMU)**: Hardware counters for IPC, CPI, and pipeline efficiency analysis.
*   **Memory**: Harvard Architecture (Separate Instruction and Data memory spaces), with byte-granular writes so `SB`/`SH` update a single lane of a word.

### System & Simulation
*   **Memory-Mapped Output**: Video Memory (VRAM) mapped at `0x8000`.
*   **Simulation**:
    *   **Headless**: High-performance C++ simulation via Verilator for regression testing.
    *   **GUI**: Real-time SDL2-based visualization (640x480 resolution) for graphical applications.
*   **Debugging**:
    *   **VCD Analysis**: Text-based trace generation from waveforms (execution, pipeline, events, final state).
*   **Verification**: 
    *   Regression suite including directed tests and random instruction generation.
    *   **Performance regression testing** with automated baseline comparison.
    *   Hardware Coverage analysis using Verilator.

## 🏗 Architecture

The core relies on a comprehensive Verilog implementation located in `src/`.

**Pipeline Stages (Logical flow in Core.v):**
1.  **IF (Fetch)**: PC update, Instruction Fetch.
2.  **ID (Decode)**: Decode, RF Read, Forwarding Logic, Stall Generation.
3.  **EX (Execute)**: ALU operations, Branch/Jump evaluation.
4.  **MEM (Memory)**: Memory/VRAM Access.
5.  **WB (Writeback)**: RF Write, Instruction Retirement.

## 📂 Directory Structure

| Directory | Description |
|-----------|-------------|
| `app/`    | RISC-V Assembly applications and demos (colors, audio, graphics). |
| `lib/`    | **Assembly libraries** with macros, math functions, and utilities. See [lib/README.md](lib/README.md). |
| `src/`    | Verilog source code for Core, Memory, and Peripherals. |
| `sim/`    | C++ Simulation wrappers (Headless, GUI, Coverage). |
| `tb/`     | GTKWave save-file templates (`tb/templates/`) for waveform viewing. |
| `tests/`  | Test suite: Functional tests and Performance benchmarks. |
| `docs/`   | Documentation (Architecture, Metrics, guides). |
| `tools/`  | [Python utilities](tools/README.md) (assembler, performance analysis, test generation). |
| `build/`* | Compilation artifacts (Auto-generated, not in repo). |
| `logs/`*  | Simulation logs, coverage reports, and annotated source (Auto-generated). |
| `runner.py`| Unified CLI tool for build, run, test, and coverage. |

*\*Auto-generated directories created during build/test runs.*

## 📚 Assembly Libraries

The `lib/` directory provides reusable assembly components to accelerate development:

### Core Features
- **Pseudo-Instructions**: Simplified syntax (`li`, `mv`, `not`, `neg`, `nop`, `j`, `ret`) plus zero/ordered branch forms (`beqz`, `bnez`, `bgt`, `ble`, `bgtu`, `bleu`)
- **Macros**: Stack operations (`push`/`pop`), function calls (`call`)
- **Math Functions**: Optimized software implementations of `__mul`, `__div`, `__mod`, `__power` with multiple modes (naive, fast, booth). See [lib/README.md](lib/README.md) for performance details.

### Quick Start Example
```assembly
.include "lib/core.s"
.include "lib/math.s"

main:
    li sp, 0x2000       # Initialize stack
    
    # Calculate 12 * 5
    li a0, 12
    li a1, 5
    push ra
    call __mul
    pop ra
    # Result in a0 = 60
    
    ret
```

**See [lib/README.md](lib/README.md) for complete documentation. The runnable examples of the libraries in action are the `lib_*` tests under [tests/functional/](tests/functional/) (e.g. `lib_math_mul.s`, `lib_stack_stress.s`).**

## 🚀 Quick Start (CLI)

The `runner.py` script manages the entire build and verification lifecycle.

### 1. Check Dependencies
Verify all system dependencies are installed:
```bash
./runner.py env
```

### 2. Run Applications
Run the provided demos to visualize processor activity. The simulator mode is chosen by location — files under `app/` default to the SDL/GUI simulator, everything else runs headless — and can be forced with `--gui` / `--headless`:
```bash
# Colors Demo (app/ file -> GUI by default)
./runner.py run app/colors.s

# Audio Bars Visualization
./runner.py run app/audio_bars.s

# Force headless, and save a PNG of the final VRAM framebuffer
./runner.py run app/xor_patterns.s --headless --screenshot
# -> logs/screenshots/xor_patterns_<timestamp>.png
```

Colored terminal output is stripped automatically when stdout is not a TTY or when `NO_COLOR` is set.

### 3. Debug with VCD Analysis
Generate text-based analysis from VCD waveforms for easier debugging (`--analyze` requires `--trace`, which only runs headless):
```bash
# Full analysis (all 4 trace types)
./runner.py run tests/functional/signature_test.s --trace --analyze=all

# Quick check (execution + pipeline only)
./runner.py run tests/functional/signature_test.s --trace --analyze=minimal

# Bug hunting (pipeline + events)
./runner.py run tests/functional/signature_test.s --trace --analyze=debug
```
Output: `logs/traces/<name>_<timestamp>/` (exec, pipeline, events, state)

See [tools/README.md](tools/README.md#vcd-analyzer) for details.

### 4. Run Tests

Execute the full test suite (Functional + Performance):
```bash
./runner.py test
```

Run only functional tests (hazards, corner cases, ISA coverage):
```bash
./runner.py test --functionality
```

Run only performance benchmarks:
```bash
./runner.py test --performance
```

### 5. Performance Benchmarking

Run performance benchmarks with detailed analysis:
```bash
# Run all benchmarks
./runner.py test --performance

# Show detailed per-benchmark reports
./runner.py test --performance --verbose
```

### 6. Regression Testing

Check for performance regressions against baseline:
```bash
# Save current performance as baseline (tests/performance/expected.json)
./runner.py test --performance --save-baseline

# Check for regressions
./runner.py test --performance --check-regression
```
Baselines track exactly the metrics in `tools/performance_summary.py`'s `BASELINE_METRIC_KEYS` (ipc, cycles, instructions, stall_rate, flush_rate, branch_rate, jump_rate). A detected regression is reported and also makes the command exit non-zero, so it can gate CI.

### 7. Coverage Analysis
Generate a code coverage report to see which Verilog lines are executed:
```bash
./runner.py coverage
```
*Reports are saved to `logs/annotated/`.*

## 🧪 Verification & Coverage
The project uses a multi-layer verification strategy:
1.  **Directed Tests**: Specific assembly files (`tests/functional/`) checking corner cases (Hazards, Zero Register, etc.). Each test self-reports pass/fail through the `x31` signature convention (`0xAA` = pass, `0xFF` = fail), enforced by the simulator's exit code.
2.  **Random Testing**: `tools/random_instruction_test_gen.py` generates random instruction streams to stress-test the pipeline logic.
3.  **Tool Unit Tests**: `tests/tools/` holds Python `unittest` suites (e.g. the assembler) run via `python3 -m unittest discover -s tests/tools`; they gate every push and CI run.

Use the `coverage` command to generate an annotated HTML-like report of the Verilog source, identifying untested logic paths.

## 🎮 Applications & Demos

| Application | Source | Description |
|-------------|--------|-------------|
| **Colors** | `app/colors.s` | Cycles through full-screen colors (R/G/B), verifying VRAM write performance. |
| **XOR Patterns** | `app/xor_patterns.s` | Generates fractal textures using bitwise XOR/OR logic on coordinates. |
| **Dream** | `app/dream.s` | Advanced plasma animation with independent RGB flow and alpha fluctuation. |
| **Audio Bars** | `app/audio_bars.s` | Spectrum analyzer simulation with pseudorandomly changing heights and colors. |
| **Bouncing Square** | `app/bouncing_square.s` | Configurable square (25px) that changes color on bounce and paints trails. |

### 🖼️ Visual Gallery

| Colors | XOR Patterns |
| :---: | :---: |
| ![Colors](docs/videos/colors.gif) | ![XOR](docs/videos/xor_patterns.gif) |

| Dream | Audio Bars |
| :---: | :---: |
| ![Dream](docs/videos/dream.gif) | ![Audio](docs/videos/audio_bars.gif) |

| Bouncing Square | |
| :---: | :---: |
| ![Square](docs/videos/bouncing_square.gif) | |

See [app/README.md](app/README.md) for more details.

## 📚 Documentation

*   **[Assembly Libraries](lib/README.md)** - Pseudo-instructions, macros, and math functions
*   **[Architecture Guide](docs/ARCHITECTURE.md)** - Pipeline stages, hazard handling, memory system
*   **[Metrics Reference](docs/METRICS.md)** - Explanation of all performance metrics
*   **[Performance Benchmarks](tests/performance/README.md)** - Benchmark suite and regression testing
*   **[Applications](app/README.md)** - Demo applications and visual examples


## 🔧 Development Setup

To keep `main` green, the repository ships a **pre-push test gate**. Enable it once per clone:

```bash
git config core.hooksPath tools/hooks
```

Once enabled, every `git push` first runs the Python tool unit tests (`python3 -m unittest discover -s tests/tools`) and then the seed-pinned functional suite (`./runner.py test --functionality --seed 42`). If either fails, the push is blocked so broken commits never reach the remote.

Need to push anyway? Two escape hatches are available:

*   `SKIP_TESTS=1 git push` — skip the test gate while still running the hook.
*   `git push --no-verify` — skip all Git hooks entirely.

As a portability safeguard, **GitHub Actions** runs the exact same tool unit tests and functional suite on a clean Ubuntu machine for pushes to `main` and the prefixed work branches (`chore/**`, `fix/**`, `feat/**`, `docs/**`, `refactor/**`, `perf/**`, `test/**`) and for every pull request to `main`, verifying the project builds and passes from scratch.

## 📜 License
This project is licensed under the **MIT License**. See [LICENSE](LICENSE) for details.

Maintained by **Ismail Melik**.
