`timescale 1ns / 1ps

module I_mem #(
    parameter DEPTH_WORDS = 2048 // instruction ROM capacity in 32-bit words (8KB default)
)(
    input      [31:0] address,
    output reg [31:0] instruction
);

    reg [31:0] Imem[0:DEPTH_WORDS-1] /*verilator public*/;

    // The I-Memory is initially loaded from the hex image named by +TESTFILE,
    // or a default image when that plusarg is absent.
    reg [1023:0] test_file_path;
    initial begin
        if ($value$plusargs("TESTFILE=%s", test_file_path)) begin
            $display("Loading I_mem from: %0s", test_file_path);
            $readmemh(test_file_path, Imem);
        end else begin
            $readmemh("src/memory/instructions/instr.txt", Imem);
        end
    end

    // Combinational word-addressed ROM fetch. Reset and pipeline flushes are
    // handled by the IF/ID register (which clears to 0 -> a harmless bubble),
    // so this module needs no NOP injection of its own.
    wire [29:0] word_idx = address[31:2];

    always @(*) begin
        instruction = Imem[word_idx];
    end

endmodule
