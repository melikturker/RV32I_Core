j _start
# Core Library Test: Stack Macros (Recursive)
# Verified with signature-based testing

.include "../../lib/core.s"

.text
.globl _start

_start:
    # Initialize stack pointer - far from signature and code
    li sp, 0x3000

    # Calculate factorial(5) recursively
    # This will stress both 'push', 'pop', 'call' and 'ret'
    li   a0, 5
    call factorial
    
    # Result should be 120
    li   t0, 120
    bne  a0, t0, fail

    # Verify sp is back to original position (0x3000)
    li   t1, 0x3000
    bne  sp, t1, fail

    j pass

# --- Recursive Factorial ---
factorial:
    # Save ra and current value
    push ra
    push a0
    
    # Base case: if a0 <= 1 return 1
    li   t0, 1
    ble  a0, t0, fact_base
    
    # Recursive case: n * fact(n-1)
    addi a0, a0, -1
    call factorial
    
    # Now a0 = fact(n-1), restore original n (was in a0) from stack
    # But wait, original n is a0's original value. 
    # We pushed original a0. Let's pop it into t1.
    pop  t1          # t1 = n
    
    # Multiply n * fact(n-1)
    # Since we have the new mul instruction:
    mul  a0, a0, t1   # a0 = fact(n-1) * n
    
    j fact_done

fact_base:
    li   a0, 1
    # We still need to pop the values we pushed to keep stack balanced
    pop  t1          # ignore original n
    # No, we don't pop ra here, we do it in done

fact_done:
    pop  ra
    ret

# --- Results ---
pass:
    addi x31, x0, 0xAA   # Signature: PASS
    ebreak

fail:
    addi x31, x0, 0xFF   # Signature: FAIL
    ebreak

# Since this test uses 'mul' pseudo-op, it also tests the math library indirectly
# But wait, the math library functions (__mul) are needed!
# I need to include math.s if I use 'mul'.
.include "../../lib/math.s"
