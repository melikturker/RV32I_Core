# ============================================================
# JAL/JALR Chain Test - Micro Benchmark
# ============================================================
# Purpose: Test return address (x1) forwarding
# Pattern: Chain of 6 JAL/JALR calls
# Validates: Link register dependency handling
# ============================================================

.text
.globl _start

_start:
    addi x10, x0, 0     # x10 = accumulator
    
    # Call chain: func1 -> func2 -> func3 -> func4 -> func5 -> func6
    # Each uses a different link register to avoid clobbering
    jal  x1, func1      # Returns with x1
    
    # Verify accumulator = 6
    addi x2, x0, 6
    bne  x10, x2, fail
    j pass

func1:
    addi x10, x10, 1
    jal  x2, func2      # Returns with x2
    jalr x0, x1, 0      # Return to _start

func2:
    addi x10, x10, 1
    jal  x3, func3      # Returns with x3
    jalr x0, x2, 0      # Return to func1

func3:
    addi x10, x10, 1
    jal  x4, func4      # Returns with x4
    jalr x0, x3, 0      # Return to func2

func4:
    addi x10, x10, 1
    jal  x5, func5      # Returns with x5
    jalr x0, x4, 0      # Return to func3

func5:
    addi x10, x10, 1
    jal  x6, func6      # Returns with x6
    jalr x0, x5, 0      # Return to func4

func6:
    addi x10, x10, 1
    jalr x0, x6, 0      # Return to func5

pass:
    addi x31, x0, 0xAA   # PASS
    ebreak

fail:
    addi x31, x0, 0xFF   # FAIL
    ebreak
