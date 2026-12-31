`include "neurocore_defs.svh"

module decoder (
    input  logic [31:0] inst,

    output logic [4:0]  rs1,
    output logic [4:0]  rs2,
    output logic [4:0]  rd,
    output logic [2:0]  funct3,
    output logic [31:0] imm,

    output logic [3:0]  alu_op,
    output logic        alu_src_imm,
    output logic        alu_sel_pc,
    output logic        alu_sel_zero,

    output logic        reg_write,
    output logic        mem_read,
    output logic        mem_write,
    output logic        wb_sel_pc4,

    output logic        is_branch,
    output logic        is_jal,
    output logic        is_jalr,
    output logic        is_ecall
);
    wire [6:0] opcode = inst[6:0];
    wire [6:0] funct7 = inst[31:25];
    assign funct3 = inst[14:12];

    wire [31:0] imm_i = {{20{inst[31]}}, inst[31:20]};
    wire [31:0] imm_s = {{20{inst[31]}}, inst[31:25], inst[11:7]};
    wire [31:0] imm_b = {{19{inst[31]}}, inst[31], inst[7], inst[30:25], inst[11:8], 1'b0};
    wire [31:0] imm_u = {inst[31:12], 12'd0};
    wire [31:0] imm_j = {{11{inst[31]}}, inst[31], inst[19:12], inst[20], inst[30:21], 1'b0};

    logic uses_rs1, uses_rs2;

    always_comb begin
        rd           = inst[11:7];
        imm          = 32'd0;
        alu_op       = ALU_ADD;
        alu_src_imm  = 1'b0;
        alu_sel_pc   = 1'b0;
        alu_sel_zero = 1'b0;
        reg_write    = 1'b0;
        mem_read     = 1'b0;
        mem_write    = 1'b0;
        wb_sel_pc4   = 1'b0;
        is_branch    = 1'b0;
        is_jal       = 1'b0;
        is_jalr      = 1'b0;
        is_ecall     = 1'b0;
        uses_rs1     = 1'b0;
        uses_rs2     = 1'b0;

        case (opcode)
            OP_LUI: begin
                imm          = imm_u;
                alu_sel_zero = 1'b1;
                alu_src_imm  = 1'b1;
                reg_write    = 1'b1;
            end
            OP_AUIPC: begin
                imm         = imm_u;
                alu_sel_pc  = 1'b1;
                alu_src_imm = 1'b1;
                reg_write   = 1'b1;
            end
            OP_JAL: begin
                imm        = imm_j;
                is_jal     = 1'b1;
                reg_write  = 1'b1;
                wb_sel_pc4 = 1'b1;
            end
            OP_JALR: begin
                imm        = imm_i;
                is_jalr    = 1'b1;
                reg_write  = 1'b1;
                wb_sel_pc4 = 1'b1;
                uses_rs1   = 1'b1;
            end
            OP_BRANCH: begin
                imm       = imm_b;
                is_branch = 1'b1;
                uses_rs1  = 1'b1;
                uses_rs2  = 1'b1;
            end
            OP_LOAD: begin
                imm         = imm_i;
                mem_read    = 1'b1;
                reg_write   = 1'b1;
                alu_src_imm = 1'b1;
                uses_rs1    = 1'b1;
            end
            OP_STORE: begin
                imm         = imm_s;
                mem_write   = 1'b1;
                alu_src_imm = 1'b1;
                uses_rs1    = 1'b1;
                uses_rs2    = 1'b1;
            end
            OP_IMM: begin
                imm         = imm_i;
                reg_write   = 1'b1;
                alu_src_imm = 1'b1;
                uses_rs1    = 1'b1;
                case (funct3)
                    3'b000: alu_op = ALU_ADD;
                    3'b010: alu_op = ALU_SLT;
                    3'b011: alu_op = ALU_SLTU;
                    3'b100: alu_op = ALU_XOR;
                    3'b110: alu_op = ALU_OR;
                    3'b111: alu_op = ALU_AND;
                    3'b001: alu_op = ALU_SLL;
                    3'b101: alu_op = funct7[5] ? ALU_SRA : ALU_SRL;
                    default: alu_op = ALU_ADD;
                endcase
            end
            OP_REG: begin
                reg_write = 1'b1;
                uses_rs1  = 1'b1;
                uses_rs2  = 1'b1;
                case (funct3)
                    3'b000: alu_op = funct7[5] ? ALU_SUB : ALU_ADD;
                    3'b001: alu_op = ALU_SLL;
                    3'b010: alu_op = ALU_SLT;
                    3'b011: alu_op = ALU_SLTU;
                    3'b100: alu_op = ALU_XOR;
                    3'b101: alu_op = funct7[5] ? ALU_SRA : ALU_SRL;
                    3'b110: alu_op = ALU_OR;
                    3'b111: alu_op = ALU_AND;
                    default: alu_op = ALU_ADD;
                endcase
            end
            OP_SYSTEM: begin
                if (inst == 32'h0000_0073) is_ecall = 1'b1;
            end
            default: ;
        endcase
    end

    assign rs1 = uses_rs1 ? inst[19:15] : 5'd0;
    assign rs2 = uses_rs2 ? inst[24:20] : 5'd0;
endmodule
