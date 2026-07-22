`timescale 1ns / 1ps

module ALU(
    input [31:0] op1,
    input [31:0] op2,
    input [3:0] alu_sel, // Standardized 4-bit selector
    // Signed vs unsigned is encoded in alu_sel (SLT vs SLTU), so no separate flag is needed.

    output reg [31:0] alu_out,
    output zero_flag,
    output neg_flag
);

    // ALU Operations Encoding (Matching standard RISC-V funct3/opcode mapping roughly)
    // You can customize these codes, but keeping them simple is good.
    localparam ADD  = 4'b0000;
    localparam SUB  = 4'b1000;
    localparam SLL  = 4'b0001;
    localparam SLT  = 4'b0010;
    localparam SLTU = 4'b0011;
    localparam XOR  = 4'b0100;
    localparam SRL  = 4'b0101;
    localparam SRA  = 4'b1101;
    localparam OR   = 4'b0110;
    localparam AND  = 4'b0111;
    localparam LUI  = 4'b1001; // Pass op2 (Immediate)

    always @(*) begin
        case(alu_sel)
            ADD:  alu_out = op1 + op2;
            SUB:  alu_out = op1 - op2;
            SLL:  alu_out = op1 << op2[4:0];
            SLT:  alu_out = ($signed(op1) < $signed(op2)) ? 32'b1 : 32'b0;
            SLTU: alu_out = (op1 < op2) ? 32'b1 : 32'b0;
            XOR:  alu_out = op1 ^ op2;
            SRL:  alu_out = op1 >> op2[4:0];
            SRA:  alu_out = $signed(op1) >>> op2[4:0];
            OR:   alu_out = op1 | op2;
            AND:  alu_out = op1 & op2;
            LUI:  alu_out = op2; // Just pass immediate
            default: alu_out = 32'b0;
        endcase
    end

    assign zero_flag = (alu_out == 32'b0);
    assign neg_flag  = alu_out[31];

endmodule
