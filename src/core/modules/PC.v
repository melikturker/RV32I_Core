`timescale 1ns / 1ps

module PC(
    input clk,
    input rst,
    input we, // Write Enable (from Hazard Controller)
    input [31:0] pc_next,
    output reg [31:0] pc_current
);

    always @(posedge clk) begin
        if (rst) begin
            pc_current <= 32'b0; // Reset Vector
        end else if (we) begin
            pc_current <= pc_next;
        end
        // else hold
    end

endmodule
