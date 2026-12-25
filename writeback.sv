/**
    * writeback.sv
    * 
    * This module represents the writeback stage of a pipelined processor.
    */
module writeback (
    input logic clk,
    input logic reset,

    // input and output the pc and instr
    input logic [31:0] mewb_pc,
    input logic [31:0] mewb_instr,

    // Inputs from the memory stage
    input logic [31:0] mewb_alu_result,
    input enum_defines_pkg::rfwt_sel_t mewb_rfwt_sel,
    input logic [31:0] mewb_load_data,
    input logic [4:0] mewb_rd,
    input logic mewb_regwrite,

    // Output control signals (signals not registers since they'll be registered in the reg file) 
    // these are just passed to the decode stage to then use as input for the regfile
    output logic [4:0] s_wb_rd,         // destination register address
    output logic [31:0] s_wb_writedata, // data to write to destination register
    output logic s_wb_regwrite          // write enable

    );

    // Internal signals
    always_comb begin
        case (mewb_rfwt_sel)
            enum_defines_pkg::RFWT_PC: s_wb_writedata = mewb_pc + 32'd4;
            enum_defines_pkg::RFWT_LD: s_wb_writedata = mewb_load_data;
            enum_defines_pkg::RFWT_ALU: s_wb_writedata = mewb_alu_result;
            default: s_wb_writedata = mewb_alu_result;
        endcase
    end

    assign s_wb_rd = mewb_rd;
    assign s_wb_regwrite = (mewb_rd == 5'b0) ? 1'b0 : mewb_regwrite;



    // print out the pc and instruction at the writeback stage
    always_ff @(posedge clk) begin
        if (!reset) begin
            $display("(%0d) Writeback Stage: PC = %h, Instruction = %h", $time, mewb_pc, mewb_instr);
        end
    end
endmodule
