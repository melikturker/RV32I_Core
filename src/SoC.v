`timescale 1ns / 1ps

module SoC(
    input clk,
    input rst,
    input test_enable,
    output program_finished
);

    // Generic Core Interface Signals
    wire [31:0] core_video_addr;
    wire [31:0] core_video_data;
    wire [3:0]  core_video_be;
    wire core_video_we;
    wire core_program_finished;
    
    // Connect output to top-level
    assign program_finished = core_program_finished;

    // Core Instantiation (Modern Pipeline Core)
    wire retired_wire;
    Core core_inst (
        .clk(clk),
        .rst(rst),
        .test_enable(test_enable), 
        .program_finished(core_program_finished),
        .video_addr(core_video_addr),
        .video_data(core_video_data),
        .video_be(core_video_be),
        .video_we(core_video_we),
        .instruction_retired(retired_wire) 
    );


    // Instantiate Video Memory
    // The Core handles address filtering, so we connect directly to video ports.
    Video_Mem video_mem_inst (
        .clk(clk),
        .we(core_video_we),
        .be(core_video_be),
        .address(core_video_addr),
        .data_in(core_video_data)
    );


endmodule
