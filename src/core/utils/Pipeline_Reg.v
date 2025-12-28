`timescale 1ns / 1ps

module Pipeline_Reg #(
    parameter WIDTH = 32
)(
    input clk,
    input rst,
    input flush, // Synchronous Clear (Insert NOP/0)
    input stall, // Freeze (Hold Value)
    input [WIDTH-1:0] data_in,
    output reg [WIDTH-1:0] data_out
);

    always @(posedge clk) begin
        if (rst) begin
            data_out <= {WIDTH{1'b0}};
        end
        else if (flush) begin
            // Flush has priority over Stall
            data_out <= {WIDTH{1'b0}};
        end
        else if (stall) begin
            // Hold value
            data_out <= data_out;
        end
        else begin
            // Load new value
            data_out <= data_in;
        end
    end

endmodule
