`timescale 1ns / 1ps

module Imm_Unit(
    input [31:0] inst,
    output [31:0] imm_I,
    output [31:0] imm_S,
    output [31:0] imm_B,
    output [31:0] imm_U,
    output [31:0] imm_J
);
    // Explicit Sign Extension
    assign imm_I = { {20{inst[31]}}, inst[31:20] };
    assign imm_S = { {20{inst[31]}}, inst[31:25], inst[11:7] };
    assign imm_B = { {19{inst[31]}}, inst[31], inst[7], inst[30:25], inst[11:8], 1'b0 }; // Check RISC-V Spec carefully
    assign imm_U = { inst[31:12], 12'b0 };
    assign imm_J = { {11{inst[31]}}, inst[31], inst[19:12], inst[20], inst[30:21], 1'b0 }; // Check Spec

    // Immediate fields are decoded and sign-extended according to RISC-V specification.
endmodule
