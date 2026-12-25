/**
    * mem.sv
    * 
    * This module represents the memory stage of a pipelined processor.
    */

module mem (
    input logic clk,
    input logic reset,

    // Pass along program counter and instruction
    input logic [31:0] exme_pc,
    input logic [31:0] exme_instr,
    output logic [31:0] mewb_pc,
    output logic [31:0] mewb_instr,

    // Inputs from the execute stage
    input logic [31:0] exme_alu_result,
    input enum_defines_pkg::rfwt_sel_t exme_rfwt_sel,
    input logic exme_alu_zero,
    input enum_defines_pkg::branch_op_t exme_branch_op,
    input logic [4:0] exme_rd,
    input logic exme_regwrite,
    input logic exme_memwrite,
    input logic [3:0] exme_byte_en,
    input enum_defines_pkg::ldop_t exme_ldop,
    input logic [31:0] exme_reg2,

    // Data memory interface
    output logic [31:0] data_address,
    input logic [31:0] data_readdata,
    output logic data_write_en,
    output logic [3:0] data_byte_en,
    output logic [31:0] data_writedata,

    // Outputs to the writeback stage
    output logic [31:0] mewb_alu_result,
    output logic [31:0] mewb_load_data,
    output enum_defines_pkg::rfwt_sel_t mewb_rfwt_sel,
    output enum_defines_pkg::pc_src_t s_pc_src,
    output logic [4:0] mewb_rd,
    output logic mewb_regwrite
    );

    logic [31:0] s_mem_load_data;

    always_comb begin: mem_branch_ctrl
        s_pc_src = enum_defines_pkg::PC_PC4;
        case (exme_branch_op)
            enum_defines_pkg::BRANCHOP_TRUE: s_pc_src = enum_defines_pkg::PC_TARGET;
            enum_defines_pkg::BRANCHOP_COND_TRUE: begin
                if (exme_alu_zero)
                    s_pc_src = enum_defines_pkg::PC_TARGET;
            end
            enum_defines_pkg::BRANCHOP_COND_FALSE: begin
                if (!exme_alu_zero)
                    s_pc_src = enum_defines_pkg::PC_TARGET;
            end
            default: s_pc_src = enum_defines_pkg::PC_PC4;
        endcase
    end

    assign data_address = exme_alu_result;
    assign data_write_en = exme_memwrite;
    assign data_byte_en = exme_byte_en;
    assign data_writedata = exme_reg2;

    always_comb begin: mem_load_data_mux
        s_mem_load_data = data_readdata;

        if (exme_ldop == enum_defines_pkg::LDOP_SIGNED) begin
            case (exme_byte_en)
                4'b0001: s_mem_load_data = {{24{data_readdata[7]}}, data_readdata[7:0]};
                4'b0011: s_mem_load_data = {{16{data_readdata[15]}}, data_readdata[15:0]};
                4'b1111: s_mem_load_data = data_readdata;
                default: s_mem_load_data = data_readdata;
            endcase
        end else begin
            case (exme_byte_en)
                4'b0001: s_mem_load_data = {24'b0, data_readdata[7:0]};
                4'b0011: s_mem_load_data = {16'b0, data_readdata[15:0]};
                4'b1111: s_mem_load_data = data_readdata;
                default: s_mem_load_data = data_readdata;
            endcase
        end
    end

    // Outputs from memory stage to writeback stage
    always_ff @(posedge clk) begin: mem_outputs
        if (reset) begin
            // On reset, set everything to zero or another default
            mewb_pc <= 32'h0;
            mewb_instr <= 32'h0;
            mewb_alu_result <= 32'h0;
            mewb_load_data <= 32'h0;
            mewb_rfwt_sel <= enum_defines_pkg::RFWT_ALU;
            mewb_rd <= 5'b0;
            mewb_regwrite <= 1'b0;
        end else begin
            // On each clock, assign the outputs to the next stage
            mewb_pc <= exme_pc;
            mewb_instr <= exme_instr;
            mewb_alu_result <= exme_alu_result;
            mewb_load_data <= s_mem_load_data;
            mewb_rfwt_sel <= exme_rfwt_sel;
            mewb_rd <= exme_rd;
            mewb_regwrite <= exme_regwrite;
        end
    end

    // print out the pc and instruction at the memory stage
    always_ff @(posedge clk) begin
        if (!reset) begin
            $display("(%0d) Memory Stage: PC = %h, Instruction = %h", $time, exme_pc, exme_instr);
        end
    end
endmodule
