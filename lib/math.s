# RV32I Math Library - Software Arithmetic Functions
# Implements multiplication, division, modulo, and exponentiation

# =============================================================================
# =============================================================================
# Multiplication Entry Point: __mul
# =============================================================================
# Defaults to __mul_fast
__mul:
    j __mul_fast

# =============================================================================
# Optimized Multiplication: __mul_fast
# =============================================================================
# Args: a0 = multiplicand, a1 = multiplier
# Returns: a0 = product
# Algorithm: Shift-and-add with early exit
__mul_fast:
    addi sp, sp, -4
    sw ra, 0(sp)
    mv t0, a0
    mv t1, a1
    li a0, 0
__mul_fast_loop:
    beq t1, zero, __mul_fast_done
    andi t2, t1, 1
    beq t2, zero, __mul_fast_skip
    add a0, a0, t0
__mul_fast_skip:
    slli t0, t0, 1
    srli t1, t1, 1
    j __mul_fast_loop
__mul_fast_done:
    lw ra, 0(sp)
    addi sp, sp, 4
    ret

# =============================================================================
# Signed Multiplication: __mul_booth
# =============================================================================
# Args: a0 = multiplicand (M), a1 = multiplier (Q)
# Returns: a0 = product (lower 32 bits)
# Algorithm: Booth's Algorithm (Standard)
__mul_booth:
    addi sp, sp, -8
    sw ra, 4(sp)
    sw s0, 0(sp)
    
    mv s0, a0        # s0 = M
    mv t0, a1        # t0 = Q
    li a0, 0         # a0 = AC (Accumulator)
    li t1, 0         # t1 = Q_-1 (Previous bit)
    li t2, 32        # t2 = Count
    
__booth_loop:
    beq t2, zero, __booth_done
    andi t3, t0, 1   # t3 = Q_0 (Current LSB)
    
    # Check Q_0 and Q_-1
    # 0,0 or 1,1 -> No op
    # 0,1 -> AC = AC + M
    # 1,0 -> AC = AC - M
    beq t3, t1, __booth_shift
    beq t1, zero, __booth_sub  # Q0=1, Q-1=0
    # Q0=0, Q-1=1
    add a0, a0, s0
    j __booth_shift
__booth_sub:
    sub a0, a0, s0
    
__booth_shift:
    # Arithmetic right shift of {AC, Q, Q_-1}
    andi t1, t0, 1   # New Q_-1 is current Q_0
    andi t3, a0, 1   # LSB of AC
    srai a0, a0, 1   # Shift AC right (arithmetic)
    srli t0, t0, 1   # Shift Q right (logical)
    slli t3, t3, 31  # Move AC LSB to Q MSB
    or t0, t0, t3    # Combine
    
    addi t2, t2, -1
    j __booth_loop
    
__booth_done:
    mv a0, t0        # Lower 32 bits of result are in Q
    lw ra, 4(sp)
    lw s0, 0(sp)
    addi sp, sp, 8
    ret

# Naive version for benchmarking
# Traditional shift-and-add (always 32 iterations)
__mul_naive:
    addi sp, sp, -4
    sw ra, 0(sp)
    mv t0, a0
    mv t1, a1
    li a0, 0
    li t2, 32
__mul_leg_loop:
    beq t2, zero, __mul_leg_done
    andi t3, t1, 1
    beq t3, zero, __mul_leg_skip
    add a0, a0, t0
__mul_leg_skip:
    slli t0, t0, 1
    srli t1, t1, 1
    addi t2, t2, -1
    j __mul_leg_loop
__mul_leg_done:
    lw ra, 0(sp)
    addi sp, sp, 4
    ret

# Division Entry Point: __div
# Defaults to __div_fast
__div:
    j __div_fast

# =============================================================================
# Optimized Division: __div_fast
# =============================================================================
# Args: a0 = dividend, a1 = divisor
# Returns: a0 = quotient (a0 / a1)
__div_fast:
    addi sp, sp, -4
    sw ra, 0(sp)
    
    # 1. Division by zero?
    beq a1, zero, __div_fast_zero
    
    # 2. Dividend < Divisor? (Early Exit)
    bltu a0, a1, __div_fast_zero
    
    # 3. Power of two optimization?
    # Simple check for powers of 2 (only one bit set)
    # n & (n-1) == 0
    addi t0, a1, -1
    and t0, t0, a1
    bne t0, zero, __div_fast_start
    
    # It is a power of 2. Find which power.
    # Use bit search (CLZ equivalent in software)
    mv t0, a1
    li t1, 0
__div_pow2_loop:
    srli t0, t0, 1
    beq t0, zero, __div_pow2_done
    addi t1, t1, 1
    j __div_pow2_loop
__div_pow2_done:
    srl a0, a0, t1
    j __div_fast_done

__div_fast_zero:
    li a0, 0
    j __div_fast_done

__div_fast_start:
    # Restoring division (Standard)
    # Optimization: Find leading zero of dividend to skip iterations
    mv t0, a0        # t0 = current dividend/remainder
    mv t1, a1        # t1 = divisor
    li a0, 0         # a0 = quotient
    li t2, 0         # t2 = remainder (P)
    li t3, 32        # t3 = Count
    
__div_fast_loop:
    beq t3, zero, __div_fast_done
    slli t2, t2, 1
    srli t4, t0, 31
    or t2, t2, t4
    slli t0, t0, 1
    
    sub t4, t2, t1
    blt t4, zero, __div_fast_skip
    mv t2, t4
    slli a0, a0, 1
    ori a0, a0, 1
    j __div_fast_cont
__div_fast_skip:
    slli a0, a0, 1
__div_fast_cont:
    addi t3, t3, -1
    j __div_fast_loop

__div_fast_done:
    lw ra, 0(sp)
    addi sp, sp, 4
    ret

# Naive version for benchmarking
# Traditional restoring division (always 32 iterations)
__div_naive:
    addi sp, sp, -4
    sw ra, 0(sp)
    bne a1, zero, __div_naive_start
    li a0, 0
    j __div_naive_done
__div_naive_start:
    mv t0, a0
    mv t1, a1
    li a0, 0
    li t2, 0
    li t3, 32
__div_naive_loop:
    beq t3, zero, __div_naive_done
    slli t2, t2, 1
    srli t4, t0, 31
    or t2, t2, t4
    slli t0, t0, 1
    sub t4, t2, t1
    blt t4, zero, __div_naive_skip
    mv t2, t4
    slli a0, a0, 1
    ori a0, a0, 1
    j __div_naive_cont
__div_naive_skip:
    slli a0, a0, 1
__div_naive_cont:
    addi t3, t3, -1
    j __div_naive_loop
__div_naive_done:
    lw ra, 0(sp)
    addi sp, sp, 4
    ret

# =============================================================================
# Modulo: __mod
# =============================================================================
# Defaults to __mod_fast
__mod:
    j __mod_fast

__mod_fast:
    addi sp, sp, -12
    sw ra, 8(sp)
    sw a0, 4(sp)     # original dividend
    sw a1, 0(sp)     # original divisor
    jal ra, __div_fast
    # a0 = quotient
    lw a1, 0(sp)     # reload divisor
    # a0 = quotient, a1 = divisor, ready to multiply
    jal ra, __mul
    # a0 = (quotient * divisor)
    lw t1, 4(sp)     # reload original dividend FROM STACK
    sub a0, t1, a0   # remainder = dividend - (quotient * divisor)
    lw ra, 8(sp)
    addi sp, sp, 12
    ret

__mod_naive:
    addi sp, sp, -12
    sw ra, 8(sp)
    sw a0, 4(sp)
    sw a1, 0(sp)
    jal ra, __div_naive
    # a0 = quotient
    lw a1, 0(sp)
    jal ra, __mul_naive
    # a0 = (quotient * divisor)
    lw t1, 4(sp)     # reload original dividend FROM STACK
    sub a0, t1, a0
    lw ra, 8(sp)
    addi sp, sp, 12
    ret

# =============================================================================
# Exponentiation Entry Point: __power
# =============================================================================
# Defaults to __pow_fast
__power:
    j __pow_fast

# =============================================================================
# Optimized Exponentiation: __pow_fast
# =============================================================================
# Args: a0 = base (x), a1 = exponent (n)
# Returns: a0 = result (x^n)
# Algorithm: Binary Exponentiation (Exponentiation by Squaring) - O(log n)
__pow_fast:
    addi sp, sp, -16
    sw ra, 12(sp)
    sw s0, 8(sp)
    sw s1, 4(sp)
    sw s2, 0(sp)
    
    mv s0, a0        # s0 = base
    mv s1, a1        # s1 = exponent
    li s2, 1         # s2 = result
    
__pow_fast_loop:
    beq s1, zero, __pow_fast_done
    
    # If exponent is odd, result = result * base
    andi t0, s1, 1
    beq t0, zero, __pow_fast_square
    
    mv a0, s2
    mv a1, s0
    jal ra, __mul
    mv s2, a0
    
__pow_fast_square:
    # base = base * base
    mv a0, s0
    mv a1, s0
    jal ra, __mul
    mv s0, a0
    
    # exponent = exponent / 2
    srli s1, s1, 1
    j __pow_fast_loop
    
__pow_fast_done:
    mv a0, s2
    lw ra, 12(sp)
    lw s0, 8(sp)
    lw s1, 4(sp)
    lw s2, 0(sp)
    addi sp, sp, 16
    ret

# Naive version for benchmarking
__pow_naive:
    addi sp, sp, -16
    sw ra, 12(sp)
    sw s0, 8(sp)
    sw s1, 4(sp)
    sw s2, 0(sp)
    mv s0, a0
    mv s1, a1
    li a0, 1
    bne s1, zero, __pow_naive_loop
    j __pow_naive_done
__pow_naive_loop:
    mv a1, s0
    jal ra, __mul_naive
    addi s1, s1, -1
    bne s1, zero, __pow_naive_loop
__pow_naive_done:
    lw ra, 12(sp)
    lw s0, 8(sp)
    lw s1, 4(sp)
    lw s2, 0(sp)
    addi sp, sp, 16
    ret
