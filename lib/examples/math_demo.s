# Math Library Demonstration Program
# Tests all mathematical functions: __mul, __div, __mod, __power

.include "../core.s"
.include "../math.s"

# =============================================================================
# Main Program
# =============================================================================

main:
    # Initialize stack pointer
    li sp, 0x2000
    
    # -------------------------------------------------------------------------
    # Test 1: Multiplication (Using 3-operand pseudo-ops)
    # -------------------------------------------------------------------------
    
    # Test 1a: 7 * 8 = 56
    mul s0, 7, 8       # s0 = 7 * 8
    
    # Test 1b: 12 * 15 = 180
    li t0, 12
    muli s1, t0, 15    # s1 = t0 * 15
    
    # Test 1c: Negative number: (-5) * 3 = -15
    muli s2, -5, 3
    
    # -------------------------------------------------------------------------
    # Test 2: Division
    # -------------------------------------------------------------------------
    
    # Test 2a: 100 / 3 = 33
    divi s3, 100, 3
    
    # Test 2b: 256 / 16 = 16
    li t0, 256
    divi s4, t0, 16
    
    # Test 2c: 7 / 8 = 0
    muli t0, 7, 1      # Get 7 in reg
    divi s5, t0, 8
    
    # Test 2d: Division by zero protection
    divi s6, 100, 0
    
    # -------------------------------------------------------------------------
    # Test 3: Modulo
    # -------------------------------------------------------------------------
    
    # Test 3a: 100 % 3 = 1
    modi s7, 100, 3
    
    # Test 3b: 17 % 5 = 2
    modi s8, 17, 5
    
    # Test 3c: 256 % 16 = 0
    modi s9, 256, 16
    
    # -------------------------------------------------------------------------
    # Test 4: Exponentiation
    # -------------------------------------------------------------------------
    
    # Test 4a: 2^10 = 1024
    powi s10, 2, 10
    
    # Test 4b: 3^4 = 81
    powi s11, 3, 4
    
    # Test 4c: 5^0 = 1
    powi t0, 5, 0
    
    # Test 4d: 10^3 = 1000
    powi t1, 10, 3
    
    # -------------------------------------------------------------------------
    # Test 5: Complex calculation using multiple pseudo-ops
    # -------------------------------------------------------------------------
    # Calculate: ((12 * 5) / 4) % 7
    
    muli t2, 12, 5     # t2 = 60
    divi t2, t2, 4     # t2 = 15
    modi t2, t2, 7     # t2 = 1
    
    # -------------------------------------------------------------------------
    # Test 6: Fibonacci-like calculation
    # -------------------------------------------------------------------------
    # Calculate F(6) where F(n) = F(n-1) + F(n-2), F(0)=1, F(1)=1
    # F(6) = 13
    
    li s0, 1           # F(0) = 1
    li s1, 1           # F(1) = 1
    li t3, 6           # Target index
    li t4, 2           # Current index
    
fib_loop:
    bge t4, t3, fib_done
    
    # F(n) = F(n-1) + F(n-2)
    add t5, s0, s1
    mv s0, s1
    mv s1, t5
    
    addi t4, t4, 1
    j fib_loop
    
fib_done:
    # s1 should contain F(6) = 13
    mv t3, s1
    
    # -------------------------------------------------------------------------
    # End of tests - Store results in memory for inspection
    # -------------------------------------------------------------------------
    
    # Set up memory base address
    li t6, 0x1000
    
    # Store all test results
    sw s0, 0(t6)       # Test 1a: 7 * 8
    sw s1, 4(t6)       # Test 1b: 12 * 15
    sw s2, 8(t6)       # Test 1c: -5 * 3
    sw s3, 12(t6)      # Test 2a: 100 / 3
    sw s4, 16(t6)      # Test 2b: 256 / 16
    sw s5, 20(t6)      # Test 2c: 7 / 8
    sw s6, 24(t6)      # Test 2d: div by zero
    sw s7, 28(t6)      # Test 3a: 100 % 3
    sw s8, 32(t6)      # Test 3b: 17 % 5
    sw s9, 36(t6)      # Test 3c: 256 % 16
    sw s10, 40(t6)     # Test 4a: 2^10
    sw s11, 44(t6)     # Test 4b: 3^4
    sw t0, 48(t6)      # Test 4c: 5^0
    sw t1, 52(t6)      # Test 4d: 10^3
    sw t2, 56(t6)      # Test 5: Complex calc
    sw t3, 60(t6)      # Test 6: Fibonacci
    
    # Success indicator
    li a0, 0xC0FFEE
    ebreak
