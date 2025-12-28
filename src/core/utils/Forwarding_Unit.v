`timescale 1ns / 1ps

module Forwarding_Unit(
    input [4:0] rs1_EX,
    input [4:0] rs2_EX,
    input [4:0] rd_MEM,
    input [4:0] rd_WB,
    input we_reg_MEM,
    input we_reg_WB,
    
    output reg [1:0] sel_A, // Forward to RS1
    output reg [1:0] sel_B  // Forward to RS2
);

    // Forwarding MUX Selectors:
    // 00: No forwarding (Use Register File Read)
    // 01: Forward from MEM Stage (ALU Result)
    // 10: Forward from WB Stage (Register Write Data)

    always @(*) begin
        // Default: No forwarding
        sel_A = 2'b00;
        sel_B = 2'b00;
        
        // RS1 Forwarding
        if (rs1_EX != 5'b0) begin
            // MEM Priority
            if (we_reg_MEM && (rd_MEM == rs1_EX)) begin
                sel_A = 2'b01;
            end
            // WB Priority (only if MEM didn't match)
            else if (we_reg_WB && (rd_WB == rs1_EX)) begin
                sel_A = 2'b10;
            end
        end
        
        // RS2 Forwarding
        if (rs2_EX != 5'b0) begin
            // MEM Priority
            if (we_reg_MEM && (rd_MEM == rs2_EX)) begin
                sel_B = 2'b01;
            end
            // WB Priority
            else if (we_reg_WB && (rd_WB == rs2_EX)) begin
                sel_B = 2'b10;
            end
        end
    end

endmodule
