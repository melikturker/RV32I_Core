`timescale 1ns / 1ps

module Store_Unit(
    input      [2:0]  funct3,      // Store size (instruction bits 14:12)
    input      [1:0]  addr_lo,     // Byte address bits [1:0] of the access
    input      [31:0] store_data,  // rs2 value (already forwarded)
    output reg [3:0]  be,          // Byte enables, one bit per byte lane
    output reg [31:0] aligned_data // store_data shifted into the target lane
);

    // Sub-word store alignment. Memory is word-wide, so the source bytes have
    // to be moved into the lane the address points at, and the byte enables
    // tell the memory which lanes to actually update. The enables are the
    // size/lane pattern only -- Core.v still gates the memory's write enable.
    //
    // addr_lo selects the lane:
    //   SB -> one lane,  addr_lo picks which
    //   SH -> two lanes, addr_lo picks the first one
    //   SW -> all four lanes, addr_lo ignored (see the alignment policy in
    //         docs/ARCHITECTURE.md)
    //
    // SH at addr_lo == 3 would need a byte in the NEXT word; that bit shifts
    // out of `be` and the byte is dropped. That case is documented as
    // UNDEFINED behavior rather than trapped -- this core has no trap
    // environment and no multi-cycle memory state machine.
    wire [4:0]  shift_bits = {addr_lo, 3'b000};

    always @(*) begin
        case (funct3)
            3'b000: begin // SB
                be           = 4'b0001 << addr_lo;
                aligned_data = store_data << shift_bits;
            end
            3'b001: begin // SH
                be           = 4'b0011 << addr_lo;
                aligned_data = store_data << shift_bits;
            end
            // funct3 = 2 is SW; 3..7 are not RV32I stores and degrade to a
            // word store, matching Load_Unit's treatment of illegal sizes.
            default: begin
                be           = 4'b1111;
                aligned_data = store_data;
            end
        endcase
    end

endmodule
