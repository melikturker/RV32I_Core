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
// So the reachable shape is: any instruction the ebreak arm covers, sitting
// directly behind a load. There are TWO, because is_ebreak_ID is not "the
// EBREAK instruction" -- it is (opcode == SYSTEM) && instr[20]:
//
//   (a) EBREAK itself, 0x00100073. Its rs2 FIELD is x1 (bits 24:20 = 1) even
//       though it reads no register, so a load writing x1 in front of it drives
//       fwd_sel_B down the arm. Its rs1 field is x0, so fwd_sel_A cannot match.
//
//   (b) csrrw / csrrs with an ODD CSR ADDRESS. The assembler encodes those as
//       (csr << 20) | (rs1 << 15) | (funct3 << 12) | (rd << 7) | 0x73, so
//       instr[20] is csr[0] and any odd CSR sets the ebreak flag. Unlike
//       EBREAK, a CSR instruction names a REAL rs1 -- so this shape reaches
//       fwd_sel_A as well, which (a) alone cannot. Its rs2 field is csr[4:0].
//
// Shape (b) is the more interesting one: the register is one the programmer
// actually wrote, not an artefact of a fixed encoding.
//
// WHY IT IS STILL ARCHITECTURALLY INVISIBLE
//
// Control_Unit gives the SYSTEM opcode we_reg = 0 and we_mem = 0, and
// Branch_Unit's default leaves branch_taken/jump_taken deasserted. The forwarded
// value reaches only alu_op2 (whose result is discarded) and the EX/MEM
// store-data field (whose write is gated off). So the bypass value cannot
// affect any register, any memory word, any VRAM pixel, or control flow -- which
// is exactly why replacing that arm with a constant leaves the whole suite green.
// That holds for BOTH shapes above; the CSR one widens which mux is reached, not
// what is observable.
//
// HOW TO RE-MEASURE
//
//   ./runner.py run tests/debug/load_ebreak_bypass.s --headless --trace
//
// then look in the VCD for a timestep where is_load_MEM = 1 and fwd_sel_A or
// fwd_sel_B = 01. Note the $var lines are indented, so anchor any scanner regex
// with re.search, not re.match -- an anchored pattern silently resolves zero
// signals and reports zero hits, which looks like a negative result.
//
// Measured on this branch:
//   shape (a), lw x1 + ebreak      -> fwd_sel_B = 01, rd_MEM = x1, rs2_addr_EX = x1
//   shape (b), lw x5 + csrrs 0x005 -> fwd_sel_A = 01 AND fwd_sel_B = 01,
//                                     rd_MEM = x5, rs1_addr_EX = x5

.text
.globl _start

_start:
    addi x2, x0, 64
    addi x3, x0, 0x55
    sw   x3, 0(x2)

    // Shape (a): EBREAK's rs2 field is x1, so a load writing x1 feeds fwd_sel_B.
    lw   x1, 0(x2)              // writes x1 -- EBREAK's rs2 field
    ebreak                      // no bubble in front of this

// Shape (b) is not reached here, because the EBREAK above ends the program.
// To measure it, comment out the ebreak and use these two instead: csrrs with
// the odd CSR 0x005 sets instr[20], so it halts the program the same way while
// naming a real rs1.
//
//  lw    x5, 0(x2)
//  csrrs x0, 0x005, x5
