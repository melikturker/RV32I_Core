`timescale 1ns / 1ps

module RF(
    input clk,
    input rst,
    input we,
    input [4:0] rs1_addr,
    input [4:0] rs2_addr,
    input [4:0] rd_addr,
    input [31:0] rd_data,
    
    output [31:0] rs1_data,
    output [31:0] rs2_data
);

    /*verilator no_inline_module*/
    reg [31:0] rf [31:0] /*verilator public*/;
    integer i;

    // Synchronous Write
    always @(posedge clk) begin
        if (rst) begin
            for (i = 0; i < 32; i = i + 1) begin
                rf[i] <= 32'b0;
            end
        end else if (we && (rd_addr != 5'b0)) begin
            rf[rd_addr] <= rd_data;
        end
    end

    // Asynchronous Read with Internal Forwarding (Write-Through)
    // If reading the register being written in the same cycle, bypass the array.
    assign rs1_data = (rs1_addr == 5'b0) ? 32'b0 :
                      ((we && (rs1_addr == rd_addr) && (rd_addr != 5'b0)) ? rd_data : rf[rs1_addr]);

    assign rs2_data = (rs2_addr == 5'b0) ? 32'b0 :
                      ((we && (rs2_addr == rd_addr) && (rd_addr != 5'b0)) ? rd_data : rf[rs2_addr]);

endmodule
