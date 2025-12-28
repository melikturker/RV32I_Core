`timescale 1ns / 1ps

module Hazard_Controller(
    input [4:0] rs1_ID,
    input [4:0] rs2_ID,
    input [6:0] opcode_ID,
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
        
        // 2. System Instruction (EBREAK / ECALL) in ID
        // Flush the fetch stage so no new instructions enter.
        // And flushing ID means the next instruction (which is already in IF/ID) becomes NOP.
        // Effectively stops execution flow from proceeding past EBREAK.
        else if (opcode_ID == 7'b1110011) begin
             flush_ID = 1'b1;
             // stall_IF = 1'b1; // Optional: Stop fetching? 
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
