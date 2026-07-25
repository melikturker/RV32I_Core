`timescale 1ns / 1ps

module Load_Unit(
    input      [2:0]  funct3,     // Load size/signedness (instruction bits 14:12)
    input      [1:0]  addr_lo,    // Byte address bits [1:0] of the access
    input      [31:0] mem_data,   // Raw 32-bit word returned by the memory
    output reg [31:0] load_data   // Extended value written to rd
);

    // Sub-word load extension. Purely combinational, and it lives in the MEM
    // stage on purpose: Core.v feeds this output to BOTH the MEM/WB register
    // AND the EX-stage forwarding muxes, so the bypass cannot carry a raw,
    // unextended word. That bypass is not what makes this placement necessary
    // -- see Core.v's fwd_data comment, no ordinary consumer reaches it -- so
    // treat this as defence in depth plus the practical benefit that funct3
    // never has to enter the MEM/WB register.
    //
    // addr_lo selects the lane inside the word the memory returned:
    //   byte     -> shift right by 8*addr_lo, keep 8 bits
    //   halfword -> shift right by 8*addr_lo, keep 16 bits
    //   word     -> addr_lo ignored (see the alignment policy in
    //               docs/ARCHITECTURE.md)
    wire [31:0] lane = mem_data >> {addr_lo, 3'b000};

    always @(*) begin
        case (funct3)
            3'b000:  load_data = {{24{lane[7]}},  lane[7:0]};   // LB
            3'b001:  load_data = {{16{lane[15]}}, lane[15:0]};  // LH
            3'b010:  load_data = mem_data;                      // LW
            3'b100:  load_data = {24'b0, lane[7:0]};            // LBU
            3'b101:  load_data = {16'b0, lane[15:0]};           // LHU
            // funct3 = 3, 6, 7 are not RV32I loads. This core has no illegal
            // instruction trap, so they degrade to a word load.
            default: load_data = mem_data;
        endcase
    end

endmodule
