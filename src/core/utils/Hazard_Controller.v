`timescale 1ns / 1ps

module Hazard_Controller(
    input [4:0] rs1_ID,
    input [4:0] rs2_ID,
    input is_ebreak_ID,  // EBREAK in ID  (program-ending SYSTEM instruction)
    input is_ebreak_EX,  // EBREAK in EX  (still in flight)
    input is_ebreak_MEM, // EBREAK in MEM (still in flight)
    input [4:0] rd_EX,
    input [4:0] rd_MEM, // Needed for potential Load-Use check enhancements or debug
    input is_load_EX,
    input branch_taken_EX, // Combined Branch/Jump Taken signal from Branch Unit

    output reg stall_IF,
    output reg stall_ID,
    output reg flush_ID, // Kill IF/ID
    output reg flush_EX  // Kill ID/EX
);

    always @(*) begin
        // Default: Keep flowing
        stall_IF = 1'b0;
        stall_ID = 1'b0;
        flush_ID = 1'b0;
        flush_EX = 1'b0;
        
        // 1. Control Hazard (Branch/Jump Taken)
        // When a branch or jump is taken in the EX stage, the instructions 
        // currently in the ID (IF/ID) and IF (ID/EX) stages are on the wrong path. 
        // They must be killed by flushing the stage registers.
        if (branch_taken_EX) begin
            flush_ID = 1'b1;
            flush_EX = 1'b1;
        end
        
        // 2. Program-ending SYSTEM instruction (EBREAK) halt.
        // Once an EBREAK is fetched it must halt the pipeline: no younger
        // instruction may commit before the EBREAK retires from WB. We therefore
        // freeze fetch (stall_IF) and flush the ID slot for as long as the EBREAK
        // is in flight anywhere from ID through MEM.
        //
        // Keying on is_ebreak_ID ALONE is not enough: it is asserted for a single
        // cycle, so the moment the EBREAK moves ID->EX the freeze releases, the PC
        // (frozen for just that one cycle) re-presents EBREAK+4, and it enters the
        // pipeline. Holding stall_IF/flush_ID across ID..MEM keeps the PC pinned
        // until the EBREAK reaches WB (where program_finished fires), so the
        // shadow stays empty in real hardware, not just under the simulator's halt.
        //
        // We do NOT assert stall_ID here: the EBREAK itself must keep advancing to
        // WB. ECALL is deliberately excluded -- it retires as a plain NOP (no trap
        // environment), so the instruction after it runs normally.
        else if (is_ebreak_ID || is_ebreak_EX || is_ebreak_MEM) begin
             flush_ID = 1'b1;
             stall_IF = 1'b1;
        end
        
        // 3. Load-Use Hazard
        // Load in EX, Use in ID.
        // Cannot forward from Load-EX to ALU-ID (Data only available after MEM).
        // Must Stall ID, Stall IF, Flush EX (Insert Bubble).
        else if (is_load_EX && (rd_EX != 5'b0) && (rd_EX == rs1_ID || rd_EX == rs2_ID)) begin
            stall_IF = 1'b1;
            stall_ID = 1'b1;
            flush_EX = 1'b1; // Inject bubble into ID/EX
        end
    end

endmodule
