# RV32I Assembly Library

This directory contains reusable assembly libraries and utilities for RV32I Core development.

## 📚 Available Libraries

### `core.s` - Core Pseudo-Instructions & Macros
Provides simplified assembly syntax and common patterns through macros.

**Macros:**
- `push rd` - Push register to stack
- `pop rd` - Pop register from stack

**Usage:**
```assembly
.include "lib/core.s"

# Stack operations
push a0
push a1
# ... do work ...
pop a1
pop a0
```

### `math.s` - Mathematical Functions
Software implementations of arithmetic operations not in RV32I base ISA.

**Functions:**
- `__mul(a0, a1) -> a0` - Multiply two integers (Modes: naive, fast, booth)
- `__div(a0, a1) -> a0` - Integer division (Modes: naive, fast)
- `__mod(a0, a1) -> a0` - Modulo operation (Modes: naive, fast)
- `__power(a0, a1) -> a0` - Exponentiation (a0^a1) (Modes: naive, fast)

**Mathematical Modes:**
The library supports different implementation strategies selectable via the `.math_mode` directive:
- **`naive`**: Standard implementations (fixed 32-iteration) used as performance baselines.
- **`fast`**: Optimized algorithms (Early-exit, Binary Exponentiation, Power-of-2 shifts). **Default mode.**
- **`booth`**: Booth's algorithm for signed multiplication.

**Calling Convention:**
- Arguments in `a0`, `a1`
- Result in `a0`
- Clobbers: `t0`-`t4` (temporaries; exact set varies by routine/mode)
- Preserves: `s0-s11`, `ra` (saved/restored internally)

**Usage:**
```assembly
.include "lib/core.s"    # provides the `call` macro
.include "lib/math.s"

main:
    # Calculate 7 * 8
    li a0, 7
    li a1, 8
    call __mul
    # Result in a0 = 56
    
    # Calculate 100 / 3
    li a0, 100
    li a1, 3
    call __div
    # Result in a0 = 33
    
    # Calculate 2^10
    li a0, 2
    li a1, 10
    call __power
    # Result in a0 = 1024
```

## 🎯 Pseudo-Instructions

The assembler (`tools/assembler.py`) supports the following pseudo-instructions that are expanded to standard RV32I instructions:

| Pseudo-Instruction | Expands To | Description |
|-------------------|------------|-------------|
| `li rd, imm` | `lui` + `addi` | Load 32-bit immediate |
| `mv rd, rs` | `addi rd, rs, 0` | Copy register |
| `not rd, rs` | `xori rd, rs, -1` | Bitwise NOT |
| `neg rd, rs` | `sub rd, x0, rs` | Two's complement negation |
| `nop` | `addi x0, x0, 0` | No operation |
| `j label` | `jal x0, label` | Unconditional jump |
| `ret` | `jalr x0, x1, 0` | Return from function |
| `beqz rs, label` | `beq rs, x0, label` | Branch if zero |
| `bnez rs, label` | `bne rs, x0, label` | Branch if not zero |
| `bgt rs, rt, label` | `blt rt, rs, label` | Branch if greater-than (signed) |
| `ble rs, rt, label` | `bge rt, rs, label` | Branch if less-or-equal (signed) |
| `bgtu rs, rt, label` | `bltu rt, rs, label` | Branch if greater-than (unsigned) |
| `bleu rs, rt, label` | `bgeu rt, rs, label` | Branch if less-or-equal (unsigned) |
| `.math_mode mode`| (Assembler control)| Sets expansion mode for math pseudo-ops (`naive`, `fast`, `booth`) |

> **Note:** the assembler is **strict** — an unknown mnemonic, unknown register,
> unresolved label, or out-of-range immediate aborts assembly with an error
> rather than silently emitting a zero. (`seqz`/`snez` are *not* provided.)

**Example:**
```assembly
# Simple function using pseudo-instructions
my_function:
    # Save registers
    push ra
    push s0
    
    # rd = NOT rs (bitwise invert)
    li a0, 0xAAAA5555
    not a1, a0        # a1 = 0x5555AAAA
    
    # Negate value
    li a0, 42
    neg a1, a0        # a1 = -42
    
    # Branch if a register is zero
    li a0, 0
    beqz a0, done     # taken -> a0 == 0
done:
    # Restore and return
    pop s0
    pop ra
    ret
```

## 📝 Examples

The libraries are exercised end-to-end by the functional tests under
[`tests/functional/`](../tests/functional/):
- `lib_math_mul.s`, `lib_math_div.s`, `lib_math_mod.s`, `lib_math_pow.s` — math routines
- `lib_stack_stress.s` — `push`/`pop`/`call` macros and recursive calls

## 🔧 How to Include Libraries

Use the `.include` directive in your assembly files:

```assembly
# Include one or more libraries
.include "lib/core.s"
.include "lib/math.s"

# Your code here
main:
    # Use library functions
    push a0
    call __mul
    pop a0
    ret
```

## ⚙️ Implementation Details

### Pseudo-Instructions vs Functions

**Pseudo-Instructions:**
- Expanded at **assembly time**
- Zero runtime overhead
- Used for simple 1-3 instruction patterns
- Examples: `mv`, `not`, `neg`

**Functions:**
- Called at **runtime**
- Small overhead (call/ret)
- Used for complex algorithms with loops
- Examples: `__mul`, `__div`, `__power`

### Memory Layout

Libraries use standard RISC-V calling conventions:
- Arguments: `a0-a7`
- Return value: `a0`
- Temporaries: `t0-t6` (caller-saved)
- Saved registers: `s0-s11` (callee-saved)
- Stack pointer: `sp` (grows downward)

## 🚀 Performance Notes

- **Multiplication**: 
    - `naive`: Fixed 32-iteration loop.
    - `fast`: Early-exit (2.2x speedup on large multipliers).
    - `booth`: Signed multiplication support.
- **Division**:
    - `naive`: Fixed iteration bit-by-bit.
    - `fast`: Early-exit and Power-of-2 shift optimization (11x speedup).
- **Power**:
    - `naive`: Linear O(n) multiplication loop.
    - `fast`: Binary Exponentiation O(log n) (**184x speedup** for $2^{500}$).

The `fast` mode is enabled by default. For multiplication/division-heavy code on future hardware, consider the RV32M extension when available.
