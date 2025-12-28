`timescale 1ns / 1ps

module Branch_Unit(
    input [6:0] opcode,
    input [2:0] funct3,
    input zero_flag, // From ALU
    input neg_flag,  // From ALU
    
    output reg branch_taken,
    output reg jump_taken // Unconditional Jump (JAL, JALR)
);

    // Determines if a Branch or Jump should be taken based on flags and opcode.
    // This logic operates in the EX stage.
    
    always @(*) begin
        branch_taken = 1'b0;
        jump_taken = 1'b0;
        
        case(opcode)
            7'b1101111: jump_taken = 1'b1; // JAL
            7'b1100111: jump_taken = 1'b1; // JALR
            7'b1100011: begin // BRANCH
                case(funct3)
                    3'b000: branch_taken = zero_flag;       // BEQ
                    3'b001: branch_taken = !zero_flag;      // BNE
                    3'b100: branch_taken = neg_flag;        // BLT
                    3'b101: branch_taken = !neg_flag;       // BGE
                    3'b110: branch_taken = neg_flag;        // BLTU (Unsigned comparison handled by ALU setting neg_flag correctly for unsigned ops)
                    3'b111: branch_taken = !neg_flag;       // BGEU
                    default: branch_taken = 1'b0;
                endcase
            end
            default: ;
        endcase
    end

endmodule
