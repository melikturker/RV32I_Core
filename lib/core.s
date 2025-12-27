# RV32I Core Library - Common Assembly Macros
# Provides simplified syntax for common patterns

# =============================================================================
# Stack Manipulation Macros
# =============================================================================

.macro push rd
    addi sp, sp, -4
    sw \rd, 0(sp)
.endm

.macro pop rd
    lw \rd, 0(sp)
    addi sp, sp, 4
.endm

# =============================================================================
# Function Call Macro (Enhanced)
# =============================================================================
# Note: The 'call' pseudo-instruction is already built into most assemblers
# This macro provides an explicit alternative if needed

.macro call label
    jal ra, \label
.endm
