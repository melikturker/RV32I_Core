`timescale 1ps / 1ps

module D_mem(address, data_in, data_out, we, clk);
	
	// ADDR_TOP is the first byte address NOT owned by D-RAM (the VRAM base).
	// Core.v passes its VRAM_BASE here so the partition has one source of truth.
	parameter ADDR_TOP    = 32'h00008000;
	parameter DEPTH_WORDS = 8192; // 8192 words = 32KB, exactly covering [0, ADDR_TOP)

	input we, clk;
	input [31:0] address;
	input [31:0] data_in;

	output reg [31:0] data_out;  // reg is OK in combinational always @(*)

	reg [31:0] Memory[DEPTH_WORDS-1:0] /*verilator public*/;

	// Address Decoding
	// The data address space is partitioned at the VRAM base (0x8000):
	//   [0x0000, 0x8000) -> D-RAM: reads and writes hit this memory.
	//   [0x8000, ...)    -> VRAM (handled in Core): write-only, so from D-RAM's
	//                       point of view it does not exist. Writes are gated off
	//                       in Core and reads here return 0, keeping the two
	//                       regions from aliasing.
	wire is_ram  = (address < ADDR_TOP);
    
    // Video Memory Instance REMOVED
	
	
	// Write Logic (Synchronous)
	always @(posedge clk) begin
		if (we && is_ram) begin
			// $display("D_MEM: Write [%h] <= %h", address, data_in);
			Memory[address[31:2]] <= data_in;
		end
	end
	
	// Read Logic (Combinational - CRITICAL FIX for load-use hazard)
	always @(*) begin
		if (is_ram) begin
			data_out = Memory[address[31:2]];
			// $display("D_MEM: Read [%h] -> %h", address, Memory[address[31:2]]);
		end else begin
			data_out = 32'h0;
		end
	end

endmodule