/**
    * decode.sv
    *
    * This module represents the decode stage of a pipelined processor.
    * It decodes the instruction, reads from the register file, extracts immediate values,
    * and passes necessary information to the next stage.
    *
    * It also determines control signals and source register IDs for later pipeline stages.
    */
module decode (
    input logic clk,
    input logic reset,

    // Inputs from fetch stage
    input logic [31:0] ifid_pc,
    input logic [31:0] ifid_instr,

    // Inputs from writeback
    input logic        wb_regwrite, // write enable signal
    input logic [4:0]  wb_rd,       // destination register address
    input logic [31:0] wb_writedata, // data to write back

    input logic s_flush_pipeline,

    // Pass along program counter and instruction
    output logic [31:0] idex_pc,
    output logic [31:0] idex_instr,

    // register outputs and immediate values
    output logic [31:0] idex_reg1,  // value read from rs1
    output logic [31:0] idex_reg2,  // value read from rs2
    output logic [4:0]  idex_rd, // destination register address, so WB stage can know destination register
    output logic [31:0] idex_immed, // immediate value extracted from instruction

    // Instruction string for debug printing
    // output instr_strings_pkg::instr_op_t idex_instr_str,

    // Control signals for the execute stage
    output enum_defines_pkg::alu_op_t       idex_alu_op,       // selects what operation the ALU performs
    output enum_defines_pkg::alu_src1_sel_t idex_alu_src1_sel, // selects ALU input 1 source
    output enum_defines_pkg::alu_src2_sel_t idex_alu_src2_sel, // selects what the ALU input should be (reg or imm)
    output logic                            idex_regwrite,     // set to 1 for instructions that write to the regfile
    output enum_defines_pkg::branch_sel_t   idex_branch_sel,
    output enum_defines_pkg::rfwt_sel_t     idex_rfwt_sel,
    output enum_defines_pkg::branch_op_t    idex_branch_op,
    
    // Output rs1/rs2 to the execute stage for forwarding.
    output logic [4:0]                      idex_rs1,
    output logic [4:0]                      idex_rs2,

    // Memory control signals
    output logic idex_memwrite,
    output logic [3:0] idex_byte_en,
    output enum_defines_pkg::ldop_t idex_ldop,
    output logic s_load_hazard
    );

    // This package defines the instr_op_t enum and the get_instr_string function
    import instr_strings_pkg::*;

    // Signals internal to the decode stage
    logic [6:0]  s_id_opc;
    logic [4:0]  s_id_rd;
    logic [2:0]  s_id_fun3;
    logic [4:0]  s_id_rs1; // reg1 address
    logic [4:0]  s_id_rs2; // reg2 address
    logic [6:0]  s_id_fun7;
    logic [31:0] s_id_immedi;
    logic [31:0] s_id_immedb;
    logic [31:0] s_id_immeds;
    logic [31:0] s_id_immedj;
    logic [31:0] s_id_immedu;
    logic [31:0] s_id_immed;
    enum_defines_pkg::alu_op_t s_id_alu_op;
    enum_defines_pkg::alu_src1_sel_t s_id_alu_src1_sel;
    enum_defines_pkg::alu_src2_sel_t s_id_alu_src2_sel;
    logic s_id_regwrite;
    enum_defines_pkg::branch_sel_t s_id_branch_sel;
    enum_defines_pkg::rfwt_sel_t s_id_rfwt_sel;
    enum_defines_pkg::branch_op_t s_id_branch_op;

    logic [31:0] s_id_reg1; // Value read from reg 1
    logic [31:0] s_id_reg2; // Value read from reg 2

    logic s_id_memwrite;
    logic [3:0] s_id_byte_en;
    enum_defines_pkg::ldop_t s_id_ldop;
    logic s_id_rs1_used;
    logic s_id_rs2_used;

    assign s_load_hazard = (idex_ldop != enum_defines_pkg::LDOP_NOT)
                            && (idex_rd != 5'b0) 
                            && (((idex_rd == s_id_rs1) && s_id_rs1_used) 
                            || ((idex_rd == s_id_rs2) && s_id_rs2_used));

    // instantiate the register file
    regfile regfile_inst (
        .clk(clk),
        .reset(reset),
        .we(wb_regwrite),
        .w_addr(wb_rd),
        .w_data(wb_writedata),
        .r_addr1(s_id_rs1),
        .r_addr2(s_id_rs2),
        .r_data1(s_id_reg1),
        .r_data2(s_id_reg2)
    );

    // Enum for RISC-V instruction types
    typedef enum logic [6:0] {
        R_TYPE=7'b0110011,
        I_TYPE_ALU=7'b0010011,
        I_TYPE_LOAD=7'b0000011,
        I_TYPE_ECALL=7'b1110011,
        I_TYPE_JUMP=7'b1100111,
        S_TYPE=7'b0100011,
        B_TYPE=7'b1100011,
        J_TYPE=7'b1101111,
        U_TYPE_LUI=7'b0110111,
        U_TYPE_AUIPC=7'b0010111
    } opcodes_t;

    // Copy fixed fields from instruction to variables
    // note: s_id_opc must be converted to enum opcodes_t
    assign s_id_opc = ifid_instr[6:0];
    opcodes_t opc;
    assign opc = opcodes_t'(s_id_opc);

    assign s_id_fun3 = ifid_instr[14:12];
    assign s_id_fun7 = ifid_instr[31:25];
    assign s_id_rd = ifid_instr[11:7];
    assign s_id_rs1 = ifid_instr[19:15];
    assign s_id_rs2 = ifid_instr[24:20];

    // Copy immediates for every instruction type, and then select the correct one based on opcode
    assign s_id_immedi = {{20{ifid_instr[31]}}, ifid_instr[31:20]}; // I-type
    assign s_id_immeds = {{20{ifid_instr[31]}}, ifid_instr[31:25], ifid_instr[11:7]}; // S-type
    assign s_id_immedb = {{19{ifid_instr[31]}}, ifid_instr[31], ifid_instr[7], ifid_instr[30:25], ifid_instr[11:8], 1'b0}; // B-type
    assign s_id_immedu = {ifid_instr[31:12], 12'b0}; // U-type (upper 20 bits)
    assign s_id_immedj = {{11{ifid_instr[31]}}, ifid_instr[31], ifid_instr[19:12], ifid_instr[20], ifid_instr[30:21], 1'b0}; // J-type
    always_comb begin: decode_immediate_mux
        s_id_immed = '0;
        case(opc)
            I_TYPE_ALU, I_TYPE_LOAD, I_TYPE_JUMP, I_TYPE_ECALL: s_id_immed = s_id_immedi;
            S_TYPE: s_id_immed = s_id_immeds;
            B_TYPE: s_id_immed = s_id_immedb;
            U_TYPE_LUI, U_TYPE_AUIPC: s_id_immed = s_id_immedu;
            J_TYPE: s_id_immed = s_id_immedj;
            default: s_id_immed = 32'b0;
        endcase
    end

    // Determine and assign instruction string based on opcode, fun3, and fun7
    instr_op_t instr_string;
    always_comb begin
        instr_string = OP_UNKNOWN;
        case(opc)
            R_TYPE: begin
                case(s_id_fun3)
                    3'h0: begin
                        if (s_id_fun7 == 7'h20) begin
                            instr_string = OP_SUB;
                        end else if (s_id_fun7 == 7'h00) begin
                            instr_string = OP_ADD;
                        end else begin
                            instr_string = OP_UNKNOWN;
                        end
                    end
                    3'h1: instr_string = OP_SLL;
                    3'h2: instr_string = OP_SLT;
                    3'h3: instr_string = OP_SLTU;
                    3'h4: instr_string = OP_XOR;
                    3'h5: begin
                        if (s_id_fun7 == 7'h20) begin
                            instr_string = OP_SRA;
                        end else if (s_id_fun7 == 7'h00) begin
                            instr_string = OP_SRL;
                        end else begin
                            instr_string = OP_UNKNOWN;
                        end
                    end
                    3'h6: instr_string = OP_OR;
                    3'h7: instr_string = OP_AND;
                    default: instr_string = OP_UNKNOWN;
                endcase
            end
            I_TYPE_ALU: begin
                case(s_id_fun3)
                    3'h0: instr_string = OP_ADDI;
                    3'h1: begin
                        if (s_id_fun7 == 7'h00) begin
                            instr_string = OP_SLLI;
                        end else begin
                            instr_string = OP_UNKNOWN;
                        end
                    end
                    3'h2: instr_string = OP_SLTI;
                    3'h3: instr_string = OP_SLTIU;
                    3'h4: instr_string = OP_XORI;
                    3'h5: begin
                        if (s_id_fun7 == 7'h20) begin
                            instr_string = OP_SRAI;
                        end else if (s_id_fun7 == 7'h00) begin
                            instr_string = OP_SRLI;
                        end else begin
                            instr_string = OP_UNKNOWN;
                        end
                    end
                    3'h6: instr_string = OP_ORI;
                    3'h7: instr_string = OP_ANDI;
                    default: instr_string = OP_UNKNOWN;
                endcase
            end
            I_TYPE_LOAD: begin
                case(s_id_fun3)
                    3'h0: instr_string = OP_LB;
                    3'h1: instr_string = OP_LH;
                    3'h2: instr_string = OP_LW;
                    3'h4: instr_string = OP_LBU;
                    3'h5: instr_string = OP_LHU;
                    default: instr_string = OP_UNKNOWN;
                endcase
            end
            I_TYPE_JUMP: begin
                if (s_id_fun3 == 3'h0) begin
                    instr_string = OP_JALR;
                end else begin
                    instr_string = OP_UNKNOWN;
                end
            end
            I_TYPE_ECALL: begin
                if (s_id_fun3 == 3'h0) begin // ecall/ebreak are only valid when func3 is 0h0
                    case(ifid_instr[31:20])
                        12'h000: instr_string = OP_ECALL;
                        12'h001: instr_string = OP_EBREAK;
                        default: instr_string = OP_UNKNOWN;
                    endcase
                end
            end
            S_TYPE: begin
                case(s_id_fun3)
                    3'h0: instr_string = OP_SB;
                    3'h1: instr_string = OP_SH;
                    3'h2: instr_string = OP_SW;
                    default: instr_string = OP_UNKNOWN;
                endcase
            end
            B_TYPE: begin
                case(s_id_fun3)
                    3'h0: instr_string = OP_BEQ;
                    3'h1: instr_string = OP_BNE;
                    3'h4: instr_string = OP_BLT;
                    3'h5: instr_string = OP_BGE;
                    3'h6: instr_string = OP_BLTU;
                    3'h7: instr_string = OP_BGEU;
                    default: instr_string = OP_UNKNOWN;
                endcase
            end
            J_TYPE: instr_string = OP_JAL;
            U_TYPE_LUI: instr_string = OP_LUI;
            U_TYPE_AUIPC: instr_string = OP_AUIPC;
            default: instr_string = OP_UNKNOWN;
        endcase
    end

    // Determine control signals based on decoded instruction
    always_comb begin: decode_control_signals
        // Defaults
        s_id_regwrite = 1'b0;
        s_id_alu_op = enum_defines_pkg::ALU_NOP;
        s_id_alu_src1_sel = enum_defines_pkg::ALU1_REG;
        s_id_alu_src2_sel = enum_defines_pkg::ALU2_REG;
        s_id_branch_sel = enum_defines_pkg::BRADDR_ALU;
        s_id_rfwt_sel = enum_defines_pkg::RFWT_ALU;
        s_id_branch_op = enum_defines_pkg::BRANCHOP_FALSE;
        s_id_memwrite = 1'b0;
        s_id_byte_en = 4'b0;
        s_id_ldop = enum_defines_pkg::LDOP_NOT;
        s_id_rs1_used = 1'b0;
        s_id_rs2_used = 1'b0;

        case (instr_string)
            OP_ADD: begin
                s_id_regwrite = 1'b1;
                s_id_alu_op = enum_defines_pkg::ALU_ADD;
                s_id_alu_src1_sel = enum_defines_pkg::ALU1_REG;
                s_id_alu_src2_sel = enum_defines_pkg::ALU2_REG;
                s_id_rs1_used = 1'b1;
                s_id_rs2_used = 1'b1;
            end
            OP_SUB: begin
                s_id_regwrite = 1'b1;
                s_id_alu_op = enum_defines_pkg::ALU_SUB;
                s_id_alu_src1_sel = enum_defines_pkg::ALU1_REG;
                s_id_alu_src2_sel = enum_defines_pkg::ALU2_REG;
                s_id_rs1_used = 1'b1;
                s_id_rs2_used = 1'b1;
            end
            OP_AND: begin
                s_id_regwrite = 1'b1;
                s_id_alu_op = enum_defines_pkg::ALU_AND;
                s_id_alu_src1_sel = enum_defines_pkg::ALU1_REG;
                s_id_alu_src2_sel = enum_defines_pkg::ALU2_REG;
                s_id_rs1_used = 1'b1;
                s_id_rs2_used = 1'b1;
            end
            OP_OR: begin
                s_id_regwrite = 1'b1;
                s_id_alu_op = enum_defines_pkg::ALU_OR;
                s_id_alu_src1_sel = enum_defines_pkg::ALU1_REG;
                s_id_alu_src2_sel = enum_defines_pkg::ALU2_REG;
                s_id_rs1_used = 1'b1;
                s_id_rs2_used = 1'b1;
            end
            OP_XOR: begin
                s_id_regwrite = 1'b1;
                s_id_alu_op = enum_defines_pkg::ALU_XOR;
                s_id_alu_src1_sel = enum_defines_pkg::ALU1_REG;
                s_id_alu_src2_sel = enum_defines_pkg::ALU2_REG;
                s_id_rs1_used = 1'b1;
                s_id_rs2_used = 1'b1;
            end
            OP_SLT: begin
                s_id_regwrite = 1'b1;
                s_id_alu_op = enum_defines_pkg::ALU_SLT;
                s_id_alu_src1_sel = enum_defines_pkg::ALU1_REG;
                s_id_alu_src2_sel = enum_defines_pkg::ALU2_REG;
                s_id_rs1_used = 1'b1;
                s_id_rs2_used = 1'b1;
            end
            OP_SLTU: begin
                s_id_regwrite = 1'b1;
                s_id_alu_op = enum_defines_pkg::ALU_SLTU;
                s_id_alu_src1_sel = enum_defines_pkg::ALU1_REG;
                s_id_alu_src2_sel = enum_defines_pkg::ALU2_REG;
                s_id_rs1_used = 1'b1;
                s_id_rs2_used = 1'b1;
            end
            OP_SLL: begin
                s_id_regwrite = 1'b1;
                s_id_alu_op = enum_defines_pkg::ALU_SLL;
                s_id_alu_src1_sel = enum_defines_pkg::ALU1_REG;
                s_id_alu_src2_sel = enum_defines_pkg::ALU2_REG;
                s_id_rs1_used = 1'b1;
                s_id_rs2_used = 1'b1;
            end
            OP_SRL: begin
                s_id_regwrite = 1'b1;
                s_id_alu_op = enum_defines_pkg::ALU_SRL;
                s_id_alu_src1_sel = enum_defines_pkg::ALU1_REG;
                s_id_alu_src2_sel = enum_defines_pkg::ALU2_REG;
                s_id_rs1_used = 1'b1;
                s_id_rs2_used = 1'b1;
            end
            OP_SRA: begin
                s_id_regwrite = 1'b1;
                s_id_alu_op = enum_defines_pkg::ALU_SRA;
                s_id_alu_src1_sel = enum_defines_pkg::ALU1_REG;
                s_id_alu_src2_sel = enum_defines_pkg::ALU2_REG;
                s_id_rs1_used = 1'b1;
                s_id_rs2_used = 1'b1;
            end
            OP_ADDI: begin
                s_id_regwrite = 1'b1;
                s_id_alu_op = enum_defines_pkg::ALU_ADD;
                s_id_alu_src1_sel = enum_defines_pkg::ALU1_REG;
                s_id_alu_src2_sel = enum_defines_pkg::ALU2_IMM;
                s_id_rs1_used = 1'b1;
            end
            OP_ANDI: begin
                s_id_regwrite = 1'b1;
                s_id_alu_op = enum_defines_pkg::ALU_AND;
                s_id_alu_src1_sel = enum_defines_pkg::ALU1_REG;
                s_id_alu_src2_sel = enum_defines_pkg::ALU2_IMM;
                s_id_rs1_used = 1'b1;
            end
            OP_ORI: begin
                s_id_regwrite = 1'b1;
                s_id_alu_op = enum_defines_pkg::ALU_OR;
                s_id_alu_src1_sel = enum_defines_pkg::ALU1_REG;
                s_id_alu_src2_sel = enum_defines_pkg::ALU2_IMM;
                s_id_rs1_used = 1'b1;
            end
            OP_XORI: begin
                s_id_regwrite = 1'b1;
                s_id_alu_op = enum_defines_pkg::ALU_XOR;
                s_id_alu_src1_sel = enum_defines_pkg::ALU1_REG;
                s_id_alu_src2_sel = enum_defines_pkg::ALU2_IMM;
                s_id_rs1_used = 1'b1;
            end
            OP_SLTI: begin
                s_id_regwrite = 1'b1;
                s_id_alu_op = enum_defines_pkg::ALU_SLT;
                s_id_alu_src1_sel = enum_defines_pkg::ALU1_REG;
                s_id_alu_src2_sel = enum_defines_pkg::ALU2_IMM;
                s_id_rs1_used = 1'b1;
            end
            OP_SLTIU: begin
                s_id_regwrite = 1'b1;
                s_id_alu_op = enum_defines_pkg::ALU_SLTU;
                s_id_alu_src1_sel = enum_defines_pkg::ALU1_REG;
                s_id_alu_src2_sel = enum_defines_pkg::ALU2_IMM;
                s_id_rs1_used = 1'b1;
            end
            OP_SLLI: begin
                s_id_regwrite = 1'b1;
                s_id_alu_op = enum_defines_pkg::ALU_SLL;
                s_id_alu_src1_sel = enum_defines_pkg::ALU1_REG;
                s_id_alu_src2_sel = enum_defines_pkg::ALU2_IMM;
                s_id_rs1_used = 1'b1;
            end
            OP_SRLI: begin
                s_id_regwrite = 1'b1;
                s_id_alu_op = enum_defines_pkg::ALU_SRL;
                s_id_alu_src1_sel = enum_defines_pkg::ALU1_REG;
                s_id_alu_src2_sel = enum_defines_pkg::ALU2_IMM;
                s_id_rs1_used = 1'b1;
            end
            OP_SRAI: begin
                s_id_regwrite = 1'b1;
                s_id_alu_op = enum_defines_pkg::ALU_SRA;
                s_id_alu_src1_sel = enum_defines_pkg::ALU1_REG;
                s_id_alu_src2_sel = enum_defines_pkg::ALU2_IMM;
                s_id_rs1_used = 1'b1;
            end
            OP_LB: begin
                s_id_regwrite = 1'b1;
                s_id_alu_op = enum_defines_pkg::ALU_ADD;
                s_id_alu_src1_sel = enum_defines_pkg::ALU1_REG;
                s_id_alu_src2_sel = enum_defines_pkg::ALU2_IMM;
                s_id_rfwt_sel = enum_defines_pkg::RFWT_LD;
                s_id_byte_en = 4'b0001;
                s_id_ldop = enum_defines_pkg::LDOP_SIGNED;
                s_id_rs1_used = 1'b1;
            end
            OP_LH: begin
                s_id_regwrite = 1'b1;
                s_id_alu_op = enum_defines_pkg::ALU_ADD;
                s_id_alu_src1_sel = enum_defines_pkg::ALU1_REG;
                s_id_alu_src2_sel = enum_defines_pkg::ALU2_IMM;
                s_id_rfwt_sel = enum_defines_pkg::RFWT_LD;
                s_id_byte_en = 4'b0011;
                s_id_ldop = enum_defines_pkg::LDOP_SIGNED;
                s_id_rs1_used = 1'b1;
            end
            OP_LW: begin
                s_id_regwrite = 1'b1;
                s_id_alu_op = enum_defines_pkg::ALU_ADD;
                s_id_alu_src1_sel = enum_defines_pkg::ALU1_REG;
                s_id_alu_src2_sel = enum_defines_pkg::ALU2_IMM;
                s_id_rfwt_sel = enum_defines_pkg::RFWT_LD;
                s_id_byte_en = 4'b1111;
                s_id_ldop = enum_defines_pkg::LDOP_UNSIGNED;
                s_id_rs1_used = 1'b1;
            end
            OP_LBU: begin
                s_id_regwrite = 1'b1;
                s_id_alu_op = enum_defines_pkg::ALU_ADD;
                s_id_alu_src1_sel = enum_defines_pkg::ALU1_REG;
                s_id_alu_src2_sel = enum_defines_pkg::ALU2_IMM;
                s_id_rfwt_sel = enum_defines_pkg::RFWT_LD;
                s_id_byte_en = 4'b0001;
                s_id_ldop = enum_defines_pkg::LDOP_UNSIGNED;
                s_id_rs1_used = 1'b1;
            end
            OP_LHU: begin
                s_id_regwrite = 1'b1;
                s_id_alu_op = enum_defines_pkg::ALU_ADD;
                s_id_alu_src1_sel = enum_defines_pkg::ALU1_REG;
                s_id_alu_src2_sel = enum_defines_pkg::ALU2_IMM;
                s_id_rfwt_sel = enum_defines_pkg::RFWT_LD;
                s_id_byte_en = 4'b0011;
                s_id_ldop = enum_defines_pkg::LDOP_UNSIGNED;
                s_id_rs1_used = 1'b1;
            end
            OP_LUI: begin
                s_id_regwrite = 1'b1;
                s_id_alu_op = enum_defines_pkg::ALU_ADD;
                s_id_alu_src1_sel = enum_defines_pkg::ALU1_ZERO;
                s_id_alu_src2_sel = enum_defines_pkg::ALU2_IMM;
            end
            OP_AUIPC: begin
                s_id_regwrite = 1'b1;
                s_id_alu_op = enum_defines_pkg::ALU_ADD;
                s_id_alu_src1_sel = enum_defines_pkg::ALU1_PC;
                s_id_alu_src2_sel = enum_defines_pkg::ALU2_IMM;
            end
            OP_JAL: begin
                s_id_regwrite = 1'b1;
                s_id_alu_op = enum_defines_pkg::ALU_ADD;
                s_id_alu_src1_sel = enum_defines_pkg::ALU1_REG;
                s_id_alu_src2_sel = enum_defines_pkg::ALU2_REG;
                s_id_branch_sel = enum_defines_pkg::BRADDR_ADDR;
                s_id_rfwt_sel = enum_defines_pkg::RFWT_PC;
                s_id_branch_op = enum_defines_pkg::BRANCHOP_TRUE;
            end
            OP_JALR: begin
                s_id_regwrite = 1'b1;
                s_id_alu_op = enum_defines_pkg::ALU_ADD;
                s_id_alu_src1_sel = enum_defines_pkg::ALU1_REG;
                s_id_alu_src2_sel = enum_defines_pkg::ALU2_IMM;
                s_id_branch_sel = enum_defines_pkg::BRADDR_ALU;
                s_id_rfwt_sel = enum_defines_pkg::RFWT_PC;
                s_id_branch_op = enum_defines_pkg::BRANCHOP_TRUE;
                s_id_rs1_used = 1'b1;
            end
            OP_BEQ: begin
                s_id_regwrite = 1'b0;
                s_id_alu_op = enum_defines_pkg::ALU_SUB;
                s_id_alu_src1_sel = enum_defines_pkg::ALU1_REG;
                s_id_alu_src2_sel = enum_defines_pkg::ALU2_REG;
                s_id_branch_sel = enum_defines_pkg::BRADDR_ADDR;
                s_id_rfwt_sel = enum_defines_pkg::RFWT_ALU;
                s_id_branch_op = enum_defines_pkg::BRANCHOP_COND_TRUE;
                s_id_rs1_used = 1'b1;
                s_id_rs2_used = 1'b1;
            end
            OP_BNE: begin
                s_id_regwrite = 1'b0;
                s_id_alu_op = enum_defines_pkg::ALU_SUB;
                s_id_alu_src1_sel = enum_defines_pkg::ALU1_REG;
                s_id_alu_src2_sel = enum_defines_pkg::ALU2_REG;
                s_id_branch_sel = enum_defines_pkg::BRADDR_ADDR;
                s_id_rfwt_sel = enum_defines_pkg::RFWT_ALU;
                s_id_branch_op = enum_defines_pkg::BRANCHOP_COND_FALSE;
                s_id_rs1_used = 1'b1;
                s_id_rs2_used = 1'b1;
            end
            OP_BLT: begin
                s_id_regwrite = 1'b0;
                s_id_alu_op = enum_defines_pkg::ALU_SLT;
                s_id_alu_src1_sel = enum_defines_pkg::ALU1_REG;
                s_id_alu_src2_sel = enum_defines_pkg::ALU2_REG;
                s_id_branch_sel = enum_defines_pkg::BRADDR_ADDR;
                s_id_rfwt_sel = enum_defines_pkg::RFWT_ALU;
                s_id_branch_op = enum_defines_pkg::BRANCHOP_COND_FALSE;
                s_id_rs1_used = 1'b1;
                s_id_rs2_used = 1'b1;
            end
            OP_BLTU: begin
                s_id_regwrite = 1'b0;
                s_id_alu_op = enum_defines_pkg::ALU_SLTU;
                s_id_alu_src1_sel = enum_defines_pkg::ALU1_REG;
                s_id_alu_src2_sel = enum_defines_pkg::ALU2_REG;
                s_id_branch_sel = enum_defines_pkg::BRADDR_ADDR;
                s_id_rfwt_sel = enum_defines_pkg::RFWT_ALU;
                s_id_branch_op = enum_defines_pkg::BRANCHOP_COND_FALSE;
                s_id_rs1_used = 1'b1;
                s_id_rs2_used = 1'b1;
            end
            OP_BGE: begin
                s_id_regwrite = 1'b0;
                s_id_alu_op = enum_defines_pkg::ALU_SLT;
                s_id_alu_src1_sel = enum_defines_pkg::ALU1_REG;
                s_id_alu_src2_sel = enum_defines_pkg::ALU2_REG;
                s_id_branch_sel = enum_defines_pkg::BRADDR_ADDR;
                s_id_rfwt_sel = enum_defines_pkg::RFWT_ALU;
                s_id_branch_op = enum_defines_pkg::BRANCHOP_COND_TRUE;
                s_id_rs1_used = 1'b1;
                s_id_rs2_used = 1'b1;
            end
            OP_BGEU: begin
                s_id_regwrite = 1'b0;
                s_id_alu_op = enum_defines_pkg::ALU_SLTU;
                s_id_alu_src1_sel = enum_defines_pkg::ALU1_REG;
                s_id_alu_src2_sel = enum_defines_pkg::ALU2_REG;
                s_id_branch_sel = enum_defines_pkg::BRADDR_ADDR;
                s_id_rfwt_sel = enum_defines_pkg::RFWT_ALU;
                s_id_branch_op = enum_defines_pkg::BRANCHOP_COND_TRUE;
                s_id_rs1_used = 1'b1;
                s_id_rs2_used = 1'b1;
            end
            OP_SB: begin
                s_id_alu_op = enum_defines_pkg::ALU_ADD;
                s_id_alu_src1_sel = enum_defines_pkg::ALU1_REG;
                s_id_alu_src2_sel = enum_defines_pkg::ALU2_IMM;
                s_id_memwrite = 1'b1;
                s_id_byte_en = 4'b0001;
                s_id_rs1_used = 1'b1;
                s_id_rs2_used = 1'b1;
            end
            OP_SH: begin
                s_id_alu_op = enum_defines_pkg::ALU_ADD;
                s_id_alu_src1_sel = enum_defines_pkg::ALU1_REG;
                s_id_alu_src2_sel = enum_defines_pkg::ALU2_IMM;
                s_id_memwrite = 1'b1;
                s_id_byte_en = 4'b0011;
                s_id_rs1_used = 1'b1;
                s_id_rs2_used = 1'b1;
            end
            OP_SW: begin
                s_id_alu_op = enum_defines_pkg::ALU_ADD;
                s_id_alu_src1_sel = enum_defines_pkg::ALU1_REG;
                s_id_alu_src2_sel = enum_defines_pkg::ALU2_IMM;
                s_id_memwrite = 1'b1;
                s_id_byte_en = 4'b1111;
                s_id_rs1_used = 1'b1;
                s_id_rs2_used = 1'b1;
            end
            default: begin
                s_id_regwrite = 1'b0;
                s_id_alu_op = enum_defines_pkg::ALU_NOP;
                s_id_alu_src1_sel = enum_defines_pkg::ALU1_REG;
                s_id_alu_src2_sel = enum_defines_pkg::ALU2_REG;
                s_id_branch_sel = enum_defines_pkg::BRADDR_ALU;
                s_id_rfwt_sel = enum_defines_pkg::RFWT_ALU;
                s_id_branch_op = enum_defines_pkg::BRANCHOP_FALSE;
                s_id_memwrite = 1'b0;
                s_id_byte_en = 4'b0;
                s_id_ldop = enum_defines_pkg::LDOP_NOT;
            end
        endcase
    end


    // Outputs from decode stage to execute stage
    always_ff @(posedge clk) begin: decode_outputs
        if (reset || s_flush_pipeline || s_load_hazard) begin
            // On reset, set everything to zero or another default
            idex_pc <= 32'h0;
            idex_instr <= 32'h0;
            idex_reg1 <= 32'h0;
            idex_reg2 <= 32'h0;
            idex_immed <= 32'h0;
            // idex_instr_str <= OP_UNKNOWN;
            idex_alu_op <= enum_defines_pkg::ALU_NOP;
            idex_alu_src1_sel <= enum_defines_pkg::ALU1_REG;
            idex_alu_src2_sel <= enum_defines_pkg::ALU2_REG;
            idex_regwrite <= 1'b0;
            idex_branch_sel <= enum_defines_pkg::BRADDR_ALU;
            idex_rfwt_sel <= enum_defines_pkg::RFWT_ALU;
            idex_branch_op <= enum_defines_pkg::BRANCHOP_FALSE;
            idex_rd <= 5'b0;
            idex_rs1 <= 5'b0;
            idex_rs2 <= 5'b0;
            idex_memwrite <= 1'b0;
            idex_byte_en <= 4'b0;
            idex_ldop <= enum_defines_pkg::LDOP_NOT;
        end else begin
            idex_pc <= ifid_pc;
            idex_instr <= ifid_instr;
            idex_reg1 <= s_id_reg1;
            idex_reg2 <= s_id_reg2;
            idex_immed <= s_id_immed;
            // idex_instr_str <= instr_string;
            idex_alu_op <= s_id_alu_op;
            idex_alu_src1_sel <= s_id_alu_src1_sel;
            idex_alu_src2_sel <= s_id_alu_src2_sel;
            idex_regwrite <= s_id_regwrite;
            idex_branch_sel <= s_id_branch_sel;
            idex_rfwt_sel <= s_id_rfwt_sel;
            idex_branch_op <= s_id_branch_op;
            idex_rd <= s_id_rd;
            idex_rs1 <= s_id_rs1;
            idex_rs2 <= s_id_rs2;
            idex_memwrite <= s_id_memwrite;
            idex_byte_en <= s_id_byte_en;
            idex_ldop <= s_id_ldop;
        end
    end


    // Prints out the decoded instruction in human-readable format
    always_ff @(posedge reset or posedge clk ) begin : decode_print_outputs
        if (reset) begin
            // Do nothing on reset
        end else begin
            // For R_TYPE
            // pc=0x0000, instr=0x12345678: add x1, x2, x3  (where those correspond to rd, rs1, rs2)
            // For I_TYPE_ALU
            // pc=0x0000, instr=0x12345678: addi x1, x2, 13  (where those correspond to rd, rs1, imm in decimal)
            // Note: %0d prints signed decimal with zero padding.
            case(opc)
                R_TYPE:     $display("(%0d) Decode stage: pc=0x%h, instr=0x%h (R-type):  %s x%0d, x%0d, x%0d", $time, ifid_pc, ifid_instr, get_instr_string(instr_string), s_id_rd, s_id_rs1, s_id_rs2);
                I_TYPE_ALU: $display("(%0d) Decode stage: pc=0x%h, instr=0x%h (I-type ALU):  %s x%0d, x%0d, %0d", $time, ifid_pc, ifid_instr, get_instr_string(instr_string), s_id_rd, s_id_rs1, s_id_immed);
                I_TYPE_LOAD: $display("(%0d) Decode stage: pc=0x%h, instr=0x%h (I-type LOAD):  %s x%0d, %0d(x%0d)", $time, ifid_pc, ifid_instr, get_instr_string(instr_string), s_id_rd, s_id_immed, s_id_rs1);
                I_TYPE_JUMP: $display("(%0d) Decode stage: pc=0x%h, instr=0x%h (I-type JUMP):  %s x%0d, x%0d, 0x%0h", $time, ifid_pc, ifid_instr, get_instr_string(instr_string), s_id_rd, s_id_rs1, s_id_immed);
                I_TYPE_ECALL: $display("(%0d) Decode stage: pc=0x%h, instr=0x%h (I-type ECALL/EBREAK):  %s", $time, ifid_pc, ifid_instr, get_instr_string(instr_string));
                S_TYPE: $display("(%0d) Decode stage: pc=0x%h, instr=0x%h (S-type):  %s x%0d, %0d(x%0d)", $time, ifid_pc, ifid_instr, get_instr_string(instr_string), s_id_rs2, s_id_immed,s_id_rs1);
                B_TYPE: $display("(%0d) Decode stage: pc=0x%h, instr=0x%h (B-type):  %s x%0d, x%0d, 0x%0h", $time, ifid_pc, ifid_instr, get_instr_string(instr_string), s_id_rs1, s_id_rs2, s_id_immed);
                J_TYPE: $display("(%0d) Decode stage: pc=0x%h, instr=0x%h (J-type):  %s x%0d, %0h", $time, ifid_pc, ifid_instr, get_instr_string(instr_string), s_id_rd, s_id_immed);
                U_TYPE_LUI: $display("(%0d) Decode stage: pc=0x%h, instr=0x%h (U-type LUI):  %s x%0d, 0x%0h", $time, ifid_pc, ifid_instr, get_instr_string(instr_string), s_id_rd, s_id_immed);
                U_TYPE_AUIPC: $display("(%0d) Decode stage: pc=0x%h, instr=0x%h (U-type AUIPC):  %s x%0d, 0x%0h", $time, ifid_pc, ifid_instr, get_instr_string(instr_string), s_id_rd, s_id_immed);
                default:    $display("(%0d) Decode stage: pc=0x%h, instr=0x%h (other)", $time, ifid_pc, ifid_instr);
            endcase
        end
    end


endmodule
