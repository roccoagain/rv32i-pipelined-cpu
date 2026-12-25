/**
    * fetch.sv
    * 
    * This module represents the fetch stage of a pipelined processor.
    * It fetches instructions from instruction memory based on the program counter (PC)
    * and passes the fetched instruction and PC to the next stage.
    */

module fetch (
    input logic clk, 
    input logic reset, 

    // To/from the instruction memory (assumed combinational)    
    input logic [31:0] instruction_data,
    output logic [31:0] instruction_address,

    // passing to the next stage
    output logic [31:0] ifid_pc,
    output logic [31:0] ifid_instr,
    output logic s_flush_pipeline,

    // Branch control
    input enum_defines_pkg::pc_src_t s_pc_src,
    input logic [31:0] branch_target_address,

    // Load-use stall
    input logic s_load_hazard

    );
    // Program Counter 
    logic [31:0] pc;
    // Instruction 
    logic [31:0] s_id_instr;
    logic [31:0] s_next_pc;

    assign instruction_address = pc; 
    assign s_id_instr = instruction_data;
    assign s_next_pc = (s_pc_src == enum_defines_pkg::PC_TARGET) ? branch_target_address : (pc + 32'd4);
    assign s_flush_pipeline = (s_pc_src == enum_defines_pkg::PC_TARGET) ? 1'b1 : 1'b0;

    always_ff @(posedge clk) begin
        if (reset) begin
            pc <= 32'h0;
        end else if (!s_load_hazard) begin
            // select the next PC from PC+4 or a branch target.
            pc <= s_next_pc;
        end
    end

    always_ff @(posedge clk) begin
        if (reset || s_flush_pipeline) begin
            ifid_pc <= 32'h0;
            ifid_instr <= 32'h0;
        end else if (!s_load_hazard) begin
            // pass pc and instruction data to the next stage
            ifid_pc <= pc;
            ifid_instr <= s_id_instr;
        end
    end

    // Print out the fetch stage PC and instruction
    always_ff @(posedge clk) begin: fetch_print_outputs
        if (!reset) begin
            $display("(%0d) Fetch Stage: PC = %h, Instruction = %h", $time, pc, s_id_instr);
        end
    end

endmodule
