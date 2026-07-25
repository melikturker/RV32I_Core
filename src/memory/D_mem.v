`timescale 1ns / 1ps

module D_mem #(
    // ADDR_TOP is the first byte address NOT owned by D-RAM (the VRAM base).
    // Core.v passes its VRAM_BASE here so the RTL partition has one source of
    // truth. That does NOT make the base retunable: the simulator wrappers pin
    // the value too (see the note in docs/ARCHITECTURE.md, "Memory Map").
    parameter ADDR_TOP = 32'h00008000
)(
    input             clk,
    input             we,
    input      [3:0]  be,      // Byte enables; one bit per byte lane of data_in
    input      [31:0] address,
    input      [31:0] data_in,
    output reg [31:0] data_out // reg is OK in combinational always @(*)
);

    // Depth is derived from ADDR_TOP so the array always covers exactly
    // [0, ADDR_TOP) and the two can never drift apart.
    localparam DEPTH_WORDS = ADDR_TOP >> 2;

    reg [31:0] Memory[DEPTH_WORDS-1:0] /*verilator public*/;

    // Address Decoding
    // The data address space is partitioned at the VRAM base (0x8000):
    //   [0x0000, 0x8000) -> D-RAM: reads and writes hit this memory.
    //   [0x8000, ...)    -> VRAM (handled in Core): write-only, so from D-RAM's
    //                       point of view it does not exist. Writes are gated off
    //                       in Core and reads here return 0, keeping the two
    //                       regions from aliasing.
    wire is_ram = (address < ADDR_TOP);

    // Write Logic (Synchronous, byte-granular)
    // The word index comes from address[31:2] alone; sub-word placement is the
    // caller's job (Core.v's Store_Unit shifts the source bytes into their lane
    // and produces `be`). A plain word store simply asserts all four enables.
    always @(posedge clk) begin
        if (we && is_ram) begin
            if (be[0]) Memory[address[31:2]][7:0]   <= data_in[7:0];
            if (be[1]) Memory[address[31:2]][15:8]  <= data_in[15:8];
            if (be[2]) Memory[address[31:2]][23:16] <= data_in[23:16];
            if (be[3]) Memory[address[31:2]][31:24] <= data_in[31:24];
        end
    end

    // Read Logic (Combinational - the MEM-stage load forwarding path relies on
    // same-cycle reads; see the fwd_data muxes in Core.v)
    always @(*) begin
        if (is_ram) begin
            data_out = Memory[address[31:2]];
        end else begin
            data_out = 32'h0;
        end
    end

endmodule
