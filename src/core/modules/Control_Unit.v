`timescale 1ns / 1ps

module Control_Unit(
    input [6:0] opcode,
    input [2:0] funct3,
    input [6:0] funct7,
    
    output reg we_reg,
    output reg we_mem,
    output reg [3:0] alu_sel,
    output reg op1_sel, // 0: rs1, 1: PC (AUIPC)
    output reg op2_sel, // 0: Reg, 1: Imm
    output reg is_load,
    output reg is_store,
    output reg is_branch,
    output reg is_jump,
    output reg is_jalr,
    output reg [1:0] wb_sel // 0: ALU, 1: Mem, 2: PC+4
);

    // Standard RISC-V Encoding
    localparam R_TYPE = 7'b0110011;
    localparam I_TYPE = 7'b0010011;
    localparam STORE  = 7'b0100011;
    localparam LOAD   = 7'b0000011;
    localparam BRANCH = 7'b1100011;
    localparam JAL    = 7'b1101111;
    localparam JALR   = 7'b1100111;
    localparam LUI    = 7'b0110111;
    localparam AUIPC  = 7'b0010111;
    
    // ALU Standard Mapping (matches ALU.v)
    localparam ALU_ADD  = 4'b0000;
    localparam ALU_SUB  = 4'b1000;
    localparam ALU_SLL  = 4'b0001;
    localparam ALU_SLT  = 4'b0010;
    localparam ALU_SLTU = 4'b0011;
    localparam ALU_XOR  = 4'b0100;
    localparam ALU_SRL  = 4'b0101;
    localparam ALU_SRA  = 4'b1101;
    localparam ALU_OR   = 4'b0110;
    localparam ALU_AND  = 4'b0111;
    localparam ALU_LUI  = 4'b1001; 

    always @(*) begin
        // Defaults
        we_reg = 0;
        we_mem = 0;
        alu_sel = ALU_ADD;
        op1_sel = 0; // rs1
        op2_sel = 0;
        is_load = 0;
        is_store = 0;
        is_branch = 0;
        is_jump = 0;
        is_jalr = 0;
        wb_sel = 0; // ALU
        
        case(opcode)
            R_TYPE: begin
                we_reg = 1;
                op2_sel = 0; // Reg
                case(funct3)
                    3'b000: alu_sel = (funct7[5]) ? ALU_SUB : ALU_ADD;
                    3'b001: alu_sel = ALU_SLL;
                    3'b010: alu_sel = ALU_SLT;
                    3'b011: alu_sel = ALU_SLTU;
                    3'b100: alu_sel = ALU_XOR;
                    3'b101: alu_sel = (funct7[5]) ? ALU_SRA : ALU_SRL;
                    3'b110: alu_sel = ALU_OR;
                    3'b111: alu_sel = ALU_AND;
                endcase
            end
            
            I_TYPE: begin
                we_reg = 1;
                op2_sel = 1; // Imm
                case(funct3)
                    3'b000: alu_sel = ALU_ADD;
                    3'b001: alu_sel = ALU_SLL;
                    3'b010: alu_sel = ALU_SLT;
                    3'b011: alu_sel = ALU_SLTU;
                    3'b100: alu_sel = ALU_XOR;
                    3'b101: alu_sel = (funct7[5]) ? ALU_SRA : ALU_SRL;
                    3'b110: alu_sel = ALU_OR;
                    3'b111: alu_sel = ALU_AND;
                endcase
            end
            
            LOAD: begin
                we_reg = 1;
                op2_sel = 1; // Imm
                alu_sel = ALU_ADD;
                is_load = 1;
                wb_sel = 1; // Mem
            end
            
            STORE: begin
                we_mem = 1;
                op2_sel = 1; // Imm
                alu_sel = ALU_ADD;
                is_store = 1;
            end
            
            BRANCH: begin
                op2_sel = 0; // Compare Registers
                is_branch = 1;
                // Pick the ALU op that produces the flag each branch needs:
                //   BEQ/BNE   -> SUB  (zero_flag carries equality)
                //   BLT/BGE   -> SLT  (signed less-than lands in alu_out[0])
                //   BLTU/BGEU -> SLTU (unsigned less-than lands in alu_out[0])
                case(funct3)
                    3'b000, 3'b001: alu_sel = ALU_SUB;  // BEQ, BNE
                    3'b100, 3'b101: alu_sel = ALU_SLT;  // BLT, BGE
                    3'b110, 3'b111: alu_sel = ALU_SLTU; // BLTU, BGEU
                    default:        alu_sel = ALU_SUB;
                endcase
            end
            
            JAL: begin
                we_reg = 1;
                op2_sel = 1; // Imm
                is_jump = 1;
                wb_sel = 2; // PC+4
            end
            
            JALR: begin
                we_reg = 1;
                op2_sel = 1;
                is_jump = 1;
                is_jalr = 1; // Jump to Reg+Imm
                wb_sel = 2; // Return address PC+4
            end
            
            LUI: begin
                we_reg = 1;
                op2_sel = 1;
                alu_sel = ALU_LUI; // Special Op
            end

            AUIPC: begin
                we_reg = 1;
                op1_sel = 1; // PC
                op2_sel = 1; // Imm (U-type)
                alu_sel = ALU_ADD; // rd = PC + imm
            end

            default: ;
        endcase
    end

endmodule
