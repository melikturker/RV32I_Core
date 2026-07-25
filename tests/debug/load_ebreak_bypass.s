// When IS the MEM->EX load bypass reachable?
//
// This is NOT a signature/functional test. It documents -- and lets you
// re-measure -- the one instruction sequence that drives Core.v's
//
//     (fwd_sel_X == 2'b01) ? (is_load_MEM ? load_data_MEM : alu_result_MEM) : ...
//
// down its `is_load_MEM` arm. The question matters because that arm is the
// stated reason sub-word load extension lives in MEM rather than WB, and the
// claim "a WB-stage extension would corrupt a forwarded sub-word load" turns
// out to be false for every ordinary consumer.
//
// THE ARGUMENT
//
// For the arm to be taken at cycle T, Forwarding_Unit must assert sel == 2'b01,
// which needs rs_EX != 0, we_reg_MEM, and rd_MEM == rs_EX -- with a load in MEM.
// At T-1 that same load was in EX and the consumer was in ID, so at T-1
// Hazard_Controller saw is_load_EX && rd_EX == rs1_ID/rs2_ID. Its load-use arm
// would insert a bubble and push the consumer to T+1, where the load is in WB.
// So the arm is reachable only if a HIGHER-PRIORITY arm suppressed that bubble.
// Hazard_Controller's if/else-if order is:
//
//   1. branch_taken_EX  -- impossible here: EX holds the load, and Branch_Unit
//                          only asserts for BRANCH/JAL/JALR opcodes.
//   2. is_ebreak_ID/EX/MEM -- is_ebreak_EX is out (EX holds the load).
//                          is_ebreak_MEM is out too: for a load to be in EX
//                          behind an in-flight EBREAK, it had to pass through ID
//                          while flush_ID was asserted, so it arrives as zeros
//                          (rs1 = rs2 = 0, which Forwarding_Unit ignores).
//                          That leaves is_ebreak_ID: an EBREAK directly behind
//                          the load. This arm asserts flush_ID and stall_IF but
//                          NOT flush_EX/stall_ID, so the EBREAK advances into EX
//                          with no bubble in front of it.
//   3. load-use -- also guarded by rd_EX != 0. With rd_EX == 0 there is no
//                  bubble, but then rd_MEM == 0 and Forwarding_Unit requires
//                  rs_EX != 0 && rd_MEM == rs_EX, so no forward either.
//
// EBREAK is encoded 0x00100073. Its rs2 FIELD is x1 (bits 24:20 = 1), even
// though EBREAK reads no register. So: a load writing x1, immediately followed
// by EBREAK, reaches the arm -- and nothing else does.
//
// WHY IT IS STILL ARCHITECTURALLY INVISIBLE
//
// Control_Unit gives the SYSTEM opcode we_reg = 0 and we_mem = 0. The forwarded
// value reaches only alu_op2 (whose result is discarded) and the EX/MEM
// store-data field (whose write is gated off). So the bypass value cannot
// affect any register, any memory word, or any VRAM pixel -- which is exactly
// why replacing that arm with a constant leaves the whole suite green.
//
// HOW TO RE-MEASURE
//
//   ./runner.py run tests/debug/load_ebreak_bypass.s --headless --trace
//
// then look in the VCD for a timestep where is_load_MEM = 1 and fwd_sel_B = 01.
// Observed on this branch: fwd_sel_B = 01, is_load_MEM = 1, rd_MEM = 1,
// rs2_addr_EX = 1, and fwd_data2 taking its value from load_data_MEM.

.text
.globl _start

_start:
    addi x2, x0, 64
    addi x3, x0, 0x55
    sw   x3, 0(x2)
    lw   x1, 0(x2)              // writes x1 -- EBREAK's rs2 field
    ebreak                      // no bubble in front of this
