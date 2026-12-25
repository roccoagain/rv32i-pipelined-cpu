/**
    * execute.sv
    * 
    * This module represents the execute stage of a pipelined processor.
    *
    */

module execute (
    input logic clk,
    input logic reset,

    // Pass along the program counter and instruction
    input logic [31:0] idex_pc,
    input logic [31:0] idex_instr,
    output logic [31:0] exme_pc,
    output logic [31:0] exme_instr,

    // Inputs from the decode stage
    input logic [31:0] idex_reg1,  // value read from rs1
    input logic [31:0] idex_reg2,  // value read from rs2
    input logic [31:0] idex_immed, // value of immediate extracted from instruction
    input logic [4:0] idex_rs1,    // source register number for rs1
    input logic [4:0] idex_rs2,    // source register number for rs2

    // Control signal inputs from the decode stage
    input enum_defines_pkg::alu_op_t idex_alu_op,
    input enum_defines_pkg::alu_src1_sel_t idex_alu_src1_sel,
    input enum_defines_pkg::alu_src2_sel_t idex_alu_src2_sel,
    input logic idex_regwrite,
    input enum_defines_pkg::branch_sel_t idex_branch_sel,
    input enum_defines_pkg::rfwt_sel_t idex_rfwt_sel,
    input enum_defines_pkg::branch_op_t idex_branch_op,
    input logic [4:0] idex_rd,
    input logic [31:0] mewb_alu_result, // value that will be written back from WB stage
    input logic [4:0] mewb_rd,          // destination register in WB stage
    input logic mewb_regwrite,          // whether WB stage writes the register file
    input logic s_flush_pipeline,
    
    // Outputs to the memory stage
    output logic [31:0] exme_alu_result, // the output of the ALU
    output logic [31:0] exme_target_address,
    output enum_defines_pkg::rfwt_sel_t exme_rfwt_sel,
    output logic exme_alu_zero,
    output enum_defines_pkg::branch_op_t exme_branch_op,
    output logic [4:0]    exme_rd,   // destination register address, so WB stage can know destination register
    output logic exme_regwrite, // the regwrite signal passed through (pipelined)

    // Memory control signals
    input logic idex_memwrite,
    input logic [3:0] idex_byte_en,
    input enum_defines_pkg::ldop_t idex_ldop,
    output logic exme_memwrite,
    output logic [3:0] exme_byte_en,
    output enum_defines_pkg::ldop_t exme_ldop,
    output logic [31:0] exme_reg2
    );

    // This package defines the instr_op_t enum and the get_instr_string function
    import instr_strings_pkg::*;

    // Internal signals
    enum_defines_pkg::alu_fwd_sel_t s_ex_fwdA_sel;
    enum_defines_pkg::alu_fwd_sel_t s_ex_fwdB_sel;
    logic [31:0] s_ex_fwdA;
    logic [31:0] s_ex_fwdB;
    logic [31:0] s_ex_src1;
    logic [31:0] s_ex_src2;
    logic [31:0] s_ex_alu_result;
    logic [31:0] s_ex_braddr;
    logic [31:0] s_ex_target_address;
    logic [4:0] s_ex_src2_shamt;
    logic s_ex_alu_zero;

    // store the shift amount
    assign s_ex_src2_shamt = s_ex_src2[4:0];

    // Forwarding logic for source register A (rs1)
    always_comb begin: execute_fwdA_ctrl
        s_ex_fwdA_sel = enum_defines_pkg::FWD_IDEX;

        if (exme_regwrite && (exme_rd != 5'b0) && (exme_rd == idex_rs1))
            s_ex_fwdA_sel = enum_defines_pkg::FWD_EXME;
        else if (mewb_regwrite && (mewb_rd != 5'b0) && (mewb_rd == idex_rs1))
            s_ex_fwdA_sel = enum_defines_pkg::FWD_MEWB;
    end

    // Forwarding logic for source register B (rs2)
    always_comb begin: execute_fwdB_ctrl
        s_ex_fwdB_sel = enum_defines_pkg::FWD_IDEX;

        if (exme_regwrite && (exme_rd != 5'b0) && (exme_rd == idex_rs2))
            s_ex_fwdB_sel = enum_defines_pkg::FWD_EXME;
        else if (mewb_regwrite && (mewb_rd != 5'b0) && (mewb_rd == idex_rs2))
            s_ex_fwdB_sel = enum_defines_pkg::FWD_MEWB;
    end

    // Mux for source register A (rs1) after forwarding
    always_comb begin: execute_fwdA_mux
        s_ex_fwdA = idex_reg1;
        case (s_ex_fwdA_sel)
            enum_defines_pkg::FWD_IDEX: s_ex_fwdA = idex_reg1;
            enum_defines_pkg::FWD_EXME: s_ex_fwdA = exme_alu_result;
            enum_defines_pkg::FWD_MEWB: s_ex_fwdA = mewb_alu_result;
            default: s_ex_fwdA = idex_reg1;
        endcase
    end

    // Mux for source register B (rs2) after forwarding
    always_comb begin: execute_fwdB_mux
        s_ex_fwdB = idex_reg2;
        case (s_ex_fwdB_sel)
            enum_defines_pkg::FWD_IDEX: s_ex_fwdB = idex_reg2;
            enum_defines_pkg::FWD_EXME: s_ex_fwdB = exme_alu_result;
            enum_defines_pkg::FWD_MEWB: s_ex_fwdB = mewb_alu_result;
            default: s_ex_fwdB = idex_reg2;
        endcase
    end

    // Select ALU source 1 from forwarded rs1, zero, or the instruction PC.
    always_comb begin: execute_src1_mux
        s_ex_src1 = s_ex_fwdA;
        case (idex_alu_src1_sel)
            enum_defines_pkg::ALU1_REG: s_ex_src1 = s_ex_fwdA;
            enum_defines_pkg::ALU1_ZERO: s_ex_src1 = 32'b0;
            enum_defines_pkg::ALU1_PC: s_ex_src1 = idex_pc;
            default: s_ex_src1 = s_ex_fwdA;
        endcase
    end

    // src2 mux, choose between the immediate and the forwarded rs2 path
    always_comb begin: execute_src2_mux
        if (idex_alu_src2_sel == enum_defines_pkg::ALU2_IMM)
            s_ex_src2 = idex_immed;
        else
            s_ex_src2 = s_ex_fwdB;
    end

    // ALU logic
    always_comb begin: execute_alu_logic
        s_ex_alu_result = 32'b0;
        case (idex_alu_op)
            enum_defines_pkg::ALU_ADD: s_ex_alu_result = s_ex_src1 + s_ex_src2;
            enum_defines_pkg::ALU_AND: s_ex_alu_result = s_ex_src1 & s_ex_src2;
            enum_defines_pkg::ALU_OR: s_ex_alu_result = s_ex_src1 | s_ex_src2;
            enum_defines_pkg::ALU_XOR: s_ex_alu_result = s_ex_src1 ^ s_ex_src2;
            enum_defines_pkg::ALU_SUB: s_ex_alu_result = s_ex_src1 - s_ex_src2;
            enum_defines_pkg::ALU_SLT: s_ex_alu_result = ($signed(s_ex_src1) < $signed(s_ex_src2)) ? 32'b1 : 32'b0;
            enum_defines_pkg::ALU_SRL: s_ex_alu_result = s_ex_src1 >> s_ex_src2_shamt;
            enum_defines_pkg::ALU_SRA: s_ex_alu_result = $signed(s_ex_src1) >>> s_ex_src2_shamt;
            enum_defines_pkg::ALU_SLL: s_ex_alu_result = s_ex_src1 << s_ex_src2_shamt;
            enum_defines_pkg::ALU_SLTU: s_ex_alu_result = (s_ex_src1 < s_ex_src2) ? 32'b1 : 32'b0;
            default: s_ex_alu_result = 32'b0; // ALU_NOP
        endcase
    end

    assign s_ex_alu_zero = (s_ex_alu_result == 32'b0) ? 1'b1 : 1'b0;

    assign s_ex_braddr = idex_pc + idex_immed;

    always_comb begin: execute_target_address_mux
        s_ex_target_address = s_ex_alu_result;
        case (idex_branch_sel)
            enum_defines_pkg::BRADDR_ALU: s_ex_target_address = s_ex_alu_result;
            enum_defines_pkg::BRADDR_ADDR: s_ex_target_address = s_ex_braddr;
            default: s_ex_target_address = s_ex_alu_result;
        endcase
    end
    

    // Outputs from execute stage to memory stage
    always_ff @(posedge clk) begin: execute_outputs
        if (reset || s_flush_pipeline) begin
            // On reset, set everything to zero or another default
            exme_pc <= 32'h0;
            exme_instr <= 32'h0;
            exme_alu_result <= 32'b0;
            exme_target_address <= 32'b0;
            exme_rfwt_sel <= enum_defines_pkg::RFWT_ALU;
            exme_alu_zero <= 1'b0;
            exme_branch_op <= enum_defines_pkg::BRANCHOP_FALSE;
            exme_rd <= 5'b0;
            exme_regwrite <= 1'b0;
            exme_memwrite <= 1'b0;
            exme_byte_en <= 4'b0;
            exme_ldop <= enum_defines_pkg::LDOP_NOT;
            exme_reg2 <= 32'b0;
        end else begin
            // On each clock, assign the outputs to the next stage
            exme_pc <= idex_pc;
            exme_instr <= idex_instr;
            exme_alu_result <= s_ex_alu_result;
            exme_target_address <= s_ex_target_address;
            exme_rfwt_sel <= idex_rfwt_sel;
            exme_alu_zero <= s_ex_alu_zero;
            exme_branch_op <= idex_branch_op;
            exme_rd <= idex_rd;
            exme_regwrite <= idex_regwrite;
            exme_memwrite <= idex_memwrite;
            exme_byte_en <= idex_byte_en;
            exme_ldop <= idex_ldop;
            exme_reg2 <= s_ex_fwdB;
        end
    end

    // Print out the execute stage inputs and ALU result
    always_ff @(posedge clk) begin: execute_print_outputs
        if (!reset) begin
            $display("(%0d) Execute Stage: PC = %h, Instruction = %h, Reg1 = %h, Reg2 = %h, Immediate = %h, ALU Result = %h", $time, idex_pc, idex_instr, s_ex_fwdA, s_ex_fwdB, idex_immed, s_ex_alu_result);
        end
    end

endmodule
