# RV32I Math Library - Software Arithmetic Functions
# Implements multiplication, division, modulo, and exponentiation

# =============================================================================
# Multiplication: __mul
# =============================================================================
# Args: a0 = multiplicand, a1 = multiplier
# Returns: a0 = product (a0 * a1)
# Clobbers: t0, t1, t2
# Algorithm: Shift-and-add (iterative)

__mul:
    # Save return address and callee-saved registers
    addi sp, sp, -4
    sw ra, 0(sp)
    
    # Initialize result
    mv t0, a0        # t0 = multiplicand
    mv t1, a1        # t1 = multiplier
    li a0, 0         # a0 = result (accumulator)
    
__mul_loop:
    # Check if multiplier is zero
    beq t1, zero, __mul_done
    
    # Check if LSB of multiplier is set
    andi t2, t1, 1
    beq t2, zero, __mul_skip_add
    
    # Add multiplicand to result
    add a0, a0, t0
    
__mul_skip_add:
    # Shift multiplicand left, multiplier right
    slli t0, t0, 1
    srli t1, t1, 1
    j __mul_loop
    
__mul_done:
    # Restore and return
    lw ra, 0(sp)
    addi sp, sp, 4
    ret

# =============================================================================
# Division: __div
# =============================================================================
# Args: a0 = dividend, a1 = divisor
# Returns: a0 = quotient (a0 / a1)
# Clobbers: t0, t1, t2, t3, t4
# Algorithm: Restoring division (32-bit)
# Note: Division by zero returns 0

__div:
    # Save return address
    addi sp, sp, -4
    sw ra, 0(sp)
    
    # Check for division by zero
    bne a1, zero, __div_start
    li a0, 0
    j __div_done
    
__div_start:
    # Initialize
    mv t0, a0        # t0 = dividend
    mv t1, a1        # t1 = divisor
    li a0, 0         # a0 = quotient
    li t2, 0         # t2 = remainder
    li t3, 32        # t3 = bit counter
    
__div_loop:
    # Check if done
    beq t3, zero, __div_done
    
    # Shift remainder left, bring in next bit of dividend
    slli t2, t2, 1
    srli t4, t0, 31  # Get MSB of dividend
    or t2, t2, t4
    slli t0, t0, 1   # Shift dividend left
    
    # Try subtraction
    sub t4, t2, t1
    blt t4, zero, __div_skip_subtract
    
    # Subtraction successful
    mv t2, t4
    slli a0, a0, 1
    ori a0, a0, 1    # Set LSB of quotient
    j __div_continue
    
__div_skip_subtract:
    # Subtraction failed, just shift quotient
    slli a0, a0, 1
    
__div_continue:
    addi t3, t3, -1
    j __div_loop
    
__div_done:
    # Restore and return
    lw ra, 0(sp)
    addi sp, sp, 4
    ret

# =============================================================================
# Modulo: __mod
# =============================================================================
# Args: a0 = dividend, a1 = modulus
# Returns: a0 = remainder (a0 % a1)
# Clobbers: t0, t1, t2, t3, t4, t5
# Algorithm: Division-based (dividend - (quotient * divisor))
# Note: Modulo by zero returns the dividend

__mod:
    # Save arguments and return address
    addi sp, sp, -12
    sw ra, 8(sp)
    sw a0, 4(sp)     # Save original dividend
    sw a1, 0(sp)     # Save divisor
    
    # Check for modulo by zero
    bne a1, zero, __mod_compute
    lw a0, 4(sp)     # Return original dividend
    j __mod_done
    
__mod_compute:
    # Call division to get quotient
    # a0, a1 already set
    jal ra, __div    # a0 = quotient
    
    # Multiply quotient by divisor
    lw a1, 0(sp)     # a1 = divisor
    mv t0, a0        # t0 = quotient
    mv a0, t0
    jal ra, __mul    # a0 = quotient * divisor
    
    # Subtract from original dividend
    lw t1, 4(sp)     # t1 = original dividend
    sub a0, t1, a0   # a0 = dividend - (quotient * divisor)
    
__mod_done:
    # Restore and return
    lw ra, 8(sp)
    addi sp, sp, 12
    ret

# =============================================================================
# Exponentiation: __power
# =============================================================================
# Args: a0 = base, a1 = exponent
# Returns: a0 = result (a0 ^ a1)
# Clobbers: t0, t1, t2
# Algorithm: Repeated multiplication
# Note: 0^0 returns 1, negative exponents not supported

__power:
    # Save return address and callee-saved registers
    addi sp, sp, -16
    sw ra, 12(sp)
    sw s0, 8(sp)
    sw s1, 4(sp)
    sw s2, 0(sp)
    
    mv s0, a0        # s0 = base
    mv s1, a1        # s1 = exponent counter
    li a0, 1         # a0 = result (initial)
    
    # Check for exponent = 0
    bne s1, zero, __power_loop
    # a0 is already 1
    j __power_done
    
__power_loop:
    # Check if done
    beq s1, zero, __power_done
    
    # Multiply result (a0) by base (s0)
    mv a1, s0        # a0 is already result
    jal ra, __mul    # a0 = result * base
    
    # Decrement counter
    addi s1, s1, -1
    j __power_loop
    
__power_done:
    # Restore and return
    lw ra, 12(sp)
    lw s0, 8(sp)
    lw s1, 4(sp)
    lw s2, 0(sp)
    addi sp, sp, 16
    ret
