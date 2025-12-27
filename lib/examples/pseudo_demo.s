# Pseudo-Instruction Demonstration Program
# Tests all pseudo-instructions supported by the RV32I assembler

.include "../core.s"

# =============================================================================
# Main Program
# =============================================================================

main:
    # Initialize stack pointer
    li sp, 0x2000
    
    # -------------------------------------------------------------------------
    # Test 1: li (load immediate) - Various sizes
    # -------------------------------------------------------------------------
    li a0, 42          # Small positive immediate (fits in 12 bits)
    li a1, -100        # Small negative immediate
    li a2, 0x12345678  # Large immediate (requires lui + addi)
    li a3, 0xAAAA5555  # Another large immediate
    
    # -------------------------------------------------------------------------
    # Test 2: mv (move register)
    # -------------------------------------------------------------------------
    li t0, 0xDEADBEEF
    mv t1, t0          # Copy t0 to t1 (t1 should be 0xDEADBEEF)
    mv t2, t1          # Copy t1 to t2 (chain copy)
    
    # -------------------------------------------------------------------------
    # Test 3: not (bitwise NOT)
    # -------------------------------------------------------------------------
    li a0, 0xAAAA5555
    not a1, a0         # a1 should be 0x5555AAAA
    
    li a2, 0x0F0F0F0F
    not a3, a2         # a3 should be 0xF0F0F0F0
    
    # -------------------------------------------------------------------------
    # Test 4: neg (two's complement negation)
    # -------------------------------------------------------------------------
    li a0, 42
    neg a1, a0         # a1 should be -42
    
    li a2, -100
    neg a3, a2         # a3 should be 100
    
    # -------------------------------------------------------------------------
    # Test 5: seqz (set if equal to zero)
    # -------------------------------------------------------------------------
    li a0, 0
    seqz a1, a0        # a1 should be 1 (true)
    
    li a2, 42
    seqz a3, a2        # a3 should be 0 (false)
    
    # -------------------------------------------------------------------------
    # Test 6: snez (set if not equal to zero)
    # -------------------------------------------------------------------------
    li a0, 0
    snez a1, a0        # a1 should be 0 (false)
    
    li a2, 42
    snez a3, a2        # a3 should be 1 (true)
    
    # -------------------------------------------------------------------------
    # Test 7: Stack operations with macros
    # -------------------------------------------------------------------------
    li a0, 0x1111
    li a1, 0x2222
    li a2, 0x3333
    
    push a0            # Save registers
    push a1
    push a2
    
    li a0, 0           # Clobber registers
    li a1, 0
    li a2, 0
    
    pop a2             # Restore in reverse order
    pop a1
    pop a0
    # Now a0=0x1111, a1=0x2222, a2=0x3333
    
    # -------------------------------------------------------------------------
    # Test 8: Function call and return
    # -------------------------------------------------------------------------
    call test_function
    
    # -------------------------------------------------------------------------
    # Test 9: j (unconditional jump)
    # -------------------------------------------------------------------------
    j skip_section
    
    # This code should be skipped
    li a0, 0xBADBAD
    li a1, 0xBADBAD
    
skip_section:
    li a0, 0xC0FFEE    # This should execute
    
    # -------------------------------------------------------------------------
    # End of tests
    # -------------------------------------------------------------------------
    j end_program

# =============================================================================
# Test Function
# =============================================================================

test_function:
    push ra            # Save return address
    
    # Do some work
    li t0, 100
    li t1, 200
    add t2, t0, t1     # t2 = 300
    
    pop ra             # Restore return address
    ret                # Return to caller

# =============================================================================
# Program End
# =============================================================================

end_program:
    # Final result indicator
    li a0, 0xDEADBEEF
    ebreak             # Signal successful completion
