`timescale 1ns / 1ps

module Perf_Unit(
    input clk,
    input rst,
    input test_enable,
    
    // Performance Signals
    input instr_retired, // valid_WB
    input stall,         // stall_ID
    input flush,         // flush_EX or flush_ID
    
    // Hazard/Forwarding
    input fwd_A,         // fwd_sel_A != 0
    input fwd_B,         // fwd_sel_B != 0
    input branch_taken,
    input jump_taken,
    
    // Instruction Mix (from WB stage for retired instructions)
    input [6:0] opcode_WB,
    
    output reg [63:0] cycles,
    output reg [63:0] instructions,
    output reg [63:0] stalls,
    output reg [63:0] flushes,
    output reg [63:0] bubbles,
    output reg [63:0] forwards,
    output reg [63:0] raw_hazards,
    output reg [63:0] cond_branches,
    output reg [63:0] uncond_branches,
    
    // Mix
    output reg [63:0] mix_alu_r,
    output reg [63:0] mix_alu_i,
    output reg [63:0] mix_load,
    output reg [63:0] mix_store,
    output reg [63:0] mix_branch,
    output reg [63:0] mix_jump,
    output reg [63:0] mix_system
);

    always @(posedge clk) begin
        if (rst) begin
            cycles <= 0;
            instructions <= 0;
            stalls <= 0;
            flushes <= 0;
            bubbles <= 0;
            forwards <= 0;
            raw_hazards <= 0;
            cond_branches <= 0;
            uncond_branches <= 0;
            mix_alu_r <= 0;
            mix_alu_i <= 0;
            mix_load <= 0;
            mix_store <= 0;
            mix_branch <= 0;
            mix_jump <= 0;
            mix_system <= 0;
        end else if (test_enable) begin
            cycles <= cycles + 1;
            
            if (instr_retired) begin
                instructions <= instructions + 1;
                
                // Track mix based on opcode_WB
                case(opcode_WB)
                    7'b0110011: mix_alu_r <= mix_alu_r + 1;
                    7'b0010011: mix_alu_i <= mix_alu_i + 1;
                    7'b0000011: mix_load <= mix_load + 1;
                    7'b0100011: mix_store <= mix_store + 1;
                    7'b1100011: mix_branch <= mix_branch + 1;
                    7'b1101111, 7'b1100111: mix_jump <= mix_jump + 1;
                    7'b1110011: mix_system <= mix_system + 1;
                    default: ;
                endcase
            end
            
            if (stall) stalls <= stalls + 1;
            if (flush) flushes <= flushes + 1;
            
            // Forwards
            if (fwd_A || fwd_B) forwards <= forwards + 1;
            
            // Branches/Jumps (Events)
            if (branch_taken) cond_branches <= cond_branches + 1;
            if (jump_taken) uncond_branches <= uncond_branches + 1;
            
            // Simple hazard heuristic: stall implies raw hazard in this core
            if (stall) raw_hazards <= raw_hazards + 1;
        end
    end

    // Simulation-only performance logging
    integer f;
    final begin
        if (test_enable) begin
            f = $fopen("logs/perf_counters.txt", "w");
            if (f == 0) begin
                $display("[Perf] ERROR: Could not open logs/perf_counters.txt");
            end else begin
                $fwrite(f, "CYCLES=%0d\n", cycles);
                $fwrite(f, "INSTRUCTIONS=%0d\n", instructions);
                $fwrite(f, "STALLS=%0d\n", stalls);
                $fwrite(f, "FLUSHES=%0d\n", flushes);
                $fwrite(f, "BUBBLES=%0d\n", bubbles);
                $fwrite(f, "FORWARDS=%0d\n", forwards);
                $fwrite(f, "RAW_HAZARDS=%0d\n", raw_hazards);
                $fwrite(f, "COND_BRANCHES=%0d\n", cond_branches);
                $fwrite(f, "UNCOND_BRANCHES=%0d\n", uncond_branches);
                $fwrite(f, "ALU_R=%0d\n", mix_alu_r);
                $fwrite(f, "ALU_I=%0d\n", mix_alu_i);
                $fwrite(f, "LOAD=%0d\n", mix_load);
                $fwrite(f, "STORE=%0d\n", mix_store);
                $fwrite(f, "BRANCH=%0d\n", mix_branch);
                $fwrite(f, "JUMP=%0d\n", mix_jump);
                $fwrite(f, "SYSTEM=%0d\n", mix_system);
                $fclose(f);
            end
        end
    end

endmodule
