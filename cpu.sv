/**
    * cpu.sv
    * 
    * This module represents a simplified pipelined CPU with fetch, decode, execute,
    * memory, and writeback stages. It connects the stages together and manages the
    * flow of instructions and data through the pipeline.
    *
    */


module cpu (
    input logic clk, 
    input logic reset, 
    input logic [31:0] instruction_data,
    output logic [31:0] instruction_address,

    output logic [31:0] data_address,
    input logic [31:0] data_readdata,
    output logic data_write_en,
    output logic [3:0] data_byte_en,
    output logic [31:0] data_writedata


    );

    import instr_strings_pkg::*;
    import enum_defines_pkg::*;

    enum_defines_pkg::pc_src_t s_pc_src;

    logic [31:0] ifid_pc;
    logic [31:0] ifid_instr;

    logic [31:0] idex_pc;
    logic [31:0] idex_instr;
    logic [31:0] idex_reg1;
    logic [31:0] idex_reg2;
    logic [31:0] idex_immed;

    logic [4:0] idex_rs1;
    logic [4:0] idex_rs2;

    branch_sel_t  idex_branch_sel;
    rfwt_sel_t idex_rfwt_sel;
    branch_op_t idex_branch_op;
    logic s_flush_pipeline; // signal to indicate whether to flush the pipeline (i.e., when we are taking a branch and the instructions that were fetched after the branch instruction are not valid and need to be flushed)


    logic s_load_hazard; // signal to indicate whether there is a load-use hazard that requires stalling the pipeline (i.e., when the instruction in the EX stage is a load instruction that is loading into a register that is being used by the instruction in the decode stage, which means we need to stall the pipeline to wait for the load instruction to finish and write the loaded value to the register file before we can use that value in the decode stage)

    alu_op_t      idex_alu_op;
    alu_src1_sel_t    idex_alu_src1_sel;
    alu_src2_sel_t    idex_alu_src2_sel;
    logic         idex_regwrite;

    // Additional decoded output
    logic [4:0]    idex_rd;   // destination register address, so WB stage can know destination register

    // new control signals
    logic idex_memwrite; // whether this instruction is a memory write instruction (e.g., sw, sh, sb) that should write to the data memory in the MEM stage
    logic[3:0] idex_byte_en; // 0001 for sb, 0011 for sh, 1111 for sw
    ldop_t idex_ldop; // 1 for any load instruction, 0 for not 



    logic [31:0] exme_pc;
    logic [31:0] exme_instr;
    logic [31:0] exme_alu_result;
    logic [4:0]    exme_rd;   // destination register address, so WB stage can know destination register
    logic        exme_regwrite;


    logic [31:0] exme_target_address;
    rfwt_sel_t exme_rfwt_sel;
    logic exme_alu_zero;
    branch_op_t exme_branch_op; 

    // new signals
    logic exme_memwrite; // whether this instruction is a memory write instruction (e.g., sw, sh, sb) that should write to the data memory in the MEM stage
    logic[3:0] exme_byte_en; // 0001 for sb, 0011 for sh, 1111 for sw
    ldop_t exme_ldop; // don't need in me stage 
    // need to pass through reg2 (which is the value to be stored)
    logic [31:0] exme_reg2;
    


    logic [31:0] mewb_pc;
    logic [31:0] mewb_instr;
    logic [31:0] mewb_alu_result;
    logic [4:0]  mewb_rd;   // destination register address, so WB stage can know destination register
    logic        mewb_regwrite;

    rfwt_sel_t mewb_rfwt_sel;

    logic [31:0] mewb_load_data; // data read from mem, to write to regfile if load instr


    logic wb_regwrite;
    logic [4:0] wb_rd;
    logic [31:0] wb_writedata;

    fetch fetch_stage (
        .clk(clk),
        .reset(reset),
        .instruction_data(instruction_data),
        .instruction_address(instruction_address),
        .ifid_pc(ifid_pc),
        .ifid_instr(ifid_instr),
        .s_pc_src(s_pc_src),
        .branch_target_address(exme_target_address),
        .s_flush_pipeline(s_flush_pipeline),
        .s_load_hazard(s_load_hazard)
    );

    decode decode_stage(
        .clk(clk),
        .reset(reset),
        .ifid_pc(ifid_pc),
        .ifid_instr(ifid_instr),
        .idex_pc(idex_pc), 
        .idex_instr(idex_instr), 
        .idex_reg1(idex_reg1), 
        .idex_reg2(idex_reg2), 
        .idex_immed(idex_immed), 
//        .idex_instr_str(idex_instr_str), 
        .wb_regwrite(wb_regwrite), 
        .wb_rd(wb_rd), 
        .wb_writedata(wb_writedata),
        .idex_alu_op(idex_alu_op),
        .idex_alu_src2_sel(idex_alu_src2_sel),
        .idex_regwrite(idex_regwrite),
        .idex_rd(idex_rd),
        .idex_rs1(idex_rs1),
        .idex_rs2(idex_rs2),
        .idex_alu_src1_sel(idex_alu_src1_sel),
        .idex_branch_sel(idex_branch_sel),
        .idex_rfwt_sel(idex_rfwt_sel),
        .idex_branch_op(idex_branch_op),
        .s_flush_pipeline(s_flush_pipeline),

        .idex_memwrite(idex_memwrite), // whether this instruction is a memory write instruction (e.g., sw, sh, sb) that should write to the data memory in the MEM stage
        .idex_byte_en(idex_byte_en), // 0001 for sb, 0011 for sh, 1111 for sw
        .idex_ldop(idex_ldop), // 1 for any load instruction, 0 for not
        .s_load_hazard(s_load_hazard)

    );

    execute execute_stage (
        .clk(clk),
        .reset(reset),
        .idex_pc(idex_pc),
        .idex_instr(idex_instr),
        .exme_pc(exme_pc), 
        .exme_instr(exme_instr), 
        .exme_alu_result(exme_alu_result),
        .exme_rd (exme_rd),
        .exme_regwrite(exme_regwrite),
        .idex_reg1(idex_reg1),
        .idex_reg2(idex_reg2),
        .idex_immed(idex_immed),
//        .idex_instr_str(idex_instr_str),
    // Control signals decoded from instruction
        .idex_alu_op(idex_alu_op),
        .idex_alu_src2_sel(idex_alu_src2_sel),
        .idex_regwrite(idex_regwrite),
        .idex_rd(idex_rd),   // destination register address, so WB stage can know destination register
        .idex_rs1(idex_rs1),
        .idex_rs2(idex_rs2),
//        .mewb_alu_result(mewb_alu_result),
        .mewb_alu_result(wb_writedata), // value being written back (ALU result, load data, ...)
        .mewb_rd(mewb_rd),
        .mewb_regwrite(mewb_regwrite),
        .idex_alu_src1_sel(idex_alu_src1_sel),
        .idex_branch_sel(idex_branch_sel),
        .idex_rfwt_sel(idex_rfwt_sel),
        .idex_branch_op(idex_branch_op),
        .exme_target_address(exme_target_address),
        .exme_rfwt_sel(exme_rfwt_sel),
        .exme_alu_zero(exme_alu_zero),
        .exme_branch_op(exme_branch_op),
        .s_flush_pipeline(s_flush_pipeline),

        .idex_memwrite(idex_memwrite), // whether this instruction is a memory write instruction (e.g., sw, sh, sb) that should write to the data memory in the MEM stage
        .idex_byte_en(idex_byte_en), // 0001 for sb, 0011 for sh, 1111 for sw
        .idex_ldop(idex_ldop), // 1 for any load instruction, 0 for not
        .exme_memwrite(exme_memwrite), // whether this instruction is a memory write instruction (e.g., sw, sh, sb) that should write to the data memory in the MEM stage
        .exme_byte_en(exme_byte_en), // 0001 for sb, 0011 for sh, 1111 for sw
        .exme_ldop(exme_ldop), // don't need in me stage
        .exme_reg2(exme_reg2) // need to pass through reg2 (which is the value to be stored) for sw instruction
    
    );

    mem mem_stage (
        .clk(clk),
        .reset(reset),
        .exme_pc(exme_pc),
        .exme_instr(exme_instr),
        .mewb_pc(mewb_pc), // not connected further in this simplified CPU
        .mewb_instr(mewb_instr), // not connected further in this simplified CPU

        .exme_alu_result(exme_alu_result),
        .exme_rd(exme_rd),   // destination register address, so WB stage can know destination register
        .exme_regwrite(exme_regwrite),

        .mewb_alu_result(mewb_alu_result),
        .mewb_rd(mewb_rd),   // destination register address, so WB stage can know destination register
        .mewb_regwrite(mewb_regwrite),

        .exme_rfwt_sel(exme_rfwt_sel),
        .exme_alu_zero(exme_alu_zero),
        .exme_branch_op(exme_branch_op),
        .s_pc_src(s_pc_src),
        .mewb_rfwt_sel(mewb_rfwt_sel),

        
        // just directly connect the mem stage to the data memory 
        .data_address(data_address),
        .data_readdata(data_readdata),
        .data_write_en(data_write_en),
        .data_byte_en(data_byte_en), 
        .data_writedata(data_writedata),

        // control signals

        .exme_memwrite(exme_memwrite), // whether this instruction is a memory write instruction (e.g., sw, sh, sb) that should write to the data memory in the MEM stage
        .exme_byte_en(exme_byte_en), // 0001 for sb, 0011 for sh, 1111 for sw
        .exme_ldop(exme_ldop), // don't need here
        // value loaded from memory (to be written back to register file if this is a load instruction)
        .mewb_load_data(mewb_load_data),
        .exme_reg2(exme_reg2) // need reg2 from ex stage (which is the value to be stored) for sw instruction

    );

    writeback writeback_stage (
        .clk(clk),
        .reset(reset),
        .mewb_pc(mewb_pc),
        .mewb_instr(mewb_instr),
        .mewb_alu_result(mewb_alu_result),
        .mewb_rd(mewb_rd),   // destination register address, so WB stage can know destination register
        .mewb_regwrite(mewb_regwrite),

        .s_wb_rd(wb_rd),         // destination register address
        .s_wb_writedata(wb_writedata), // data to write to destination register
        .s_wb_regwrite(wb_regwrite),         // write enable

        .mewb_rfwt_sel(mewb_rfwt_sel),


        .mewb_load_data(mewb_load_data) // data read from mem, to write to regfile if load instr

    );



endmodule

/*
Some warnings from icarus verilog (that are all fine)
warning: Static variable initialization requires explicit lifetime in this context.
warning: System task ($display) cannot be synthesized in an always_ff process
warning: Assinging to a non-integral variable (instr_string) cannot be synthesized in an always_comb process.
*/

