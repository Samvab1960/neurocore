`include "neurocore_defs.svh"

module branch_unit (
    input  logic        clk,
    input  logic        rst_n,
    input  logic        halt,
    input  logic [1:0]  cfg_branch_policy,

    // IF stage prediction
    input  logic [31:0] if_pc,
    output logic        pred_taken,
    output logic [31:0] pred_target,

    // EX stage resolution & update
    input  logic        ex_valid,
    input  logic [31:0] ex_pc,
    input  logic [31:0] ex_imm,
    input  logic [2:0]  ex_funct3,
    input  logic        ex_is_branch,
    input  logic        ex_is_jal,
    input  logic        ex_is_jalr,
    input  logic [31:0] ex_rs1,
    input  logic [31:0] ex_rs2,
    input  logic        ex_pred_taken,
    input  logic [31:0] ex_pred_target,

    output logic        actual_taken,
    output logic [31:0] actual_target,
    output logic        mispredict,
    output logic [31:0] correct_next_pc
);
    logic        btb_valid  [0:31];
    logic [24:0] btb_tag    [0:31];
    logic [31:0] btb_target [0:31];
    logic [1:0]  bht_state  [0:31];

    wire [4:0]  if_idx = if_pc[6:2];
    wire [24:0] if_tag = if_pc[31:7];
    wire [4:0]  ex_idx = ex_pc[6:2];
    wire [24:0] ex_tag = ex_pc[31:7];

    wire btb_hit = btb_valid[if_idx] && (btb_tag[if_idx] == if_tag);

    always_comb begin
        pred_target = btb_target[if_idx];
        case (cfg_branch_policy)
            CFG_STATIC_NT: pred_taken = 1'b0;
            CFG_BHT_2BIT:  pred_taken = btb_hit && bht_state[if_idx][1];
            CFG_BTFN:      pred_taken = btb_hit && (btb_target[if_idx] < if_pc);
            default:       pred_taken = 1'b0;
        endcase
    end

    logic cond_taken;
    always_comb begin
        case (ex_funct3)
            3'b000: cond_taken = (ex_rs1 == ex_rs2);
            3'b001: cond_taken = (ex_rs1 != ex_rs2);
            3'b100: cond_taken = ($signed(ex_rs1) < $signed(ex_rs2));
            3'b101: cond_taken = ($signed(ex_rs1) >= $signed(ex_rs2));
            3'b110: cond_taken = (ex_rs1 < ex_rs2);
            3'b111: cond_taken = (ex_rs1 >= ex_rs2);
            default: cond_taken = 1'b0;
        endcase
    end

    assign actual_taken = ex_valid && ((ex_is_branch && cond_taken) || ex_is_jal || ex_is_jalr);
    assign actual_target = ex_is_jalr ? ((ex_rs1 + ex_imm) & 32'hFFFF_FFFE) : (ex_pc + ex_imm);
    assign mispredict = ex_valid && ((actual_taken != ex_pred_taken) || (actual_taken && (actual_target != ex_pred_target)));
    assign correct_next_pc = actual_taken ? actual_target : (ex_pc + 32'd4);

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            for (int i = 0; i < 32; i++) begin
                btb_valid[i]  <= 1'b0;
                btb_tag[i]    <= 25'd0;
                btb_target[i] <= 32'd0;
                bht_state[i]  <= 2'b01;
            end
        end else if (ex_valid && !halt) begin
            if (ex_is_branch) begin
                btb_valid[ex_idx]  <= 1'b1;
                btb_tag[ex_idx]    <= ex_tag;
                btb_target[ex_idx] <= actual_target;
                if (cond_taken && (bht_state[ex_idx] != 2'b11))
                    bht_state[ex_idx] <= bht_state[ex_idx] + 2'd1;
                else if (!cond_taken && (bht_state[ex_idx] != 2'b00))
                    bht_state[ex_idx] <= bht_state[ex_idx] - 2'd1;
            end else if (ex_is_jal) begin
                btb_valid[ex_idx]  <= 1'b1;
                btb_tag[ex_idx]    <= ex_tag;
                btb_target[ex_idx] <= actual_target;
                bht_state[ex_idx]  <= 2'b11;
            end else if (mispredict) begin
                btb_valid[ex_idx]  <= 1'b0;
            end
        end
    end
endmodule
