`include "neurocore_defs.svh"

module top_neurocore #(
    parameter int FIXED_CFG = -1
)(
    input  logic        clk,
    input  logic        rst_n,

    input  logic        host_halt,
    input  logic        host_mem_we,
    input  logic [31:0] host_mem_addr,
    input  logic [31:0] host_mem_wdata,
    input  logic        host_cfg_we,
    input  logic [1:0]  host_cfg_wdata,

    output logic        program_done,
    output logic [31:0] result_reg,
    output logic [1:0]  active_cfg,

    output logic [31:0] cnt_cycles,
    output logic [31:0] cnt_retired,
    output logic [31:0] cnt_stalls,
    output logic [31:0] cnt_branches,
    output logic [31:0] cnt_mispredicts,
    output logic [31:0] cnt_loads,
    output logic [31:0] cnt_stores
);
    wire cpu_pause = host_halt || program_done;

    config_registers #(.FIXED_CFG(FIXED_CFG)) u_cfg (
        .clk            (clk),
        .rst_n          (rst_n),
        .host_halt      (host_halt),
        .host_cfg_we    (host_cfg_we),
        .host_cfg_wdata (host_cfg_wdata),
        .active_cfg     (active_cfg)
    );

    logic [31:0] pc_fetch;
    logic        if_id_valid;
    logic [31:0] if_id_pc;
    logic        if_id_pred_taken;
    logic [31:0] if_id_pred_target;
    logic [31:0] imem_rdata;

    logic        stall_load_use, flush_if_id, flush_id_ex;
    logic        mispredict;
    logic [31:0] correct_next_pc;
    logic        pred_taken;
    logic [31:0] pred_target;

    wire        imem_en = !cpu_pause && !stall_load_use;
    wire [31:0] if_next_pc = mispredict ? correct_next_pc :
                             (pred_taken ? pred_target : (pc_fetch + 32'd4));

    always_ff @(posedge clk) begin
        if (!rst_n || host_halt) begin
            pc_fetch          <= 32'd0;
            if_id_valid       <= 1'b0;
            if_id_pc          <= 32'd0;
            if_id_pred_taken  <= 1'b0;
            if_id_pred_target <= 32'd0;
        end else if (!program_done) begin
            if (flush_if_id) begin
                pc_fetch          <= correct_next_pc;
                if_id_valid       <= 1'b0;
            end else if (!stall_load_use) begin
                pc_fetch          <= if_next_pc;
                if_id_valid       <= 1'b1;
                if_id_pc          <= pc_fetch;
                if_id_pred_taken  <= pred_taken;
                if_id_pred_target <= pred_target;
            end
        end
    end

    logic        dmem_we_qual;
    logic [3:0]  dmem_be;
    logic [31:0] ex_mem_alu_result;
    logic [31:0] ex_mem_wdata;
    logic [31:0] dmem_rdata;

    unified_ram #(.WORDS(8192)) u_ram (
        .clk        (clk),
        .imem_en    (imem_en),
        .imem_addr  (pc_fetch),
        .imem_rdata (imem_rdata),
        .host_we    (host_halt && host_mem_we),
        .host_addr  (host_mem_addr),
        .host_wdata (host_mem_wdata),
        .dmem_we    (dmem_we_qual),
        .dmem_be    (dmem_be),
        .dmem_addr  (ex_mem_alu_result),
        .dmem_wdata (ex_mem_wdata),
        .dmem_rdata (dmem_rdata)
    );

    logic [4:0]  id_rs1, id_rs2, id_rd;
    logic [2:0]  id_funct3;
    logic [31:0] id_imm;
    logic [3:0]  id_alu_op;
    logic        id_alu_src_imm, id_alu_sel_pc, id_alu_sel_zero;
    logic        id_reg_write, id_mem_read, id_mem_write, id_wb_sel_pc4;
    logic        id_is_branch, id_is_jal, id_is_jalr, id_is_ecall;

    decoder u_dec (
        .inst         (imem_rdata),
        .rs1          (id_rs1),
        .rs2          (id_rs2),
        .rd           (id_rd),
        .funct3       (id_funct3),
        .imm          (id_imm),
        .alu_op       (id_alu_op),
        .alu_src_imm  (id_alu_src_imm),
        .alu_sel_pc   (id_alu_sel_pc),
        .alu_sel_zero (id_alu_sel_zero),
        .reg_write    (id_reg_write),
        .mem_read     (id_mem_read),
        .mem_write    (id_mem_write),
        .wb_sel_pc4   (id_wb_sel_pc4),
        .is_branch    (id_is_branch),
        .is_jal       (id_is_jal),
        .is_jalr      (id_is_jalr),
        .is_ecall     (id_is_ecall)
    );

    logic [31:0] rf_rdata1, rf_rdata2;
    logic        wb_reg_write_qual;
    logic [4:0]  mem_wb_rd;
    logic [31:0] wb_data;

    register_file u_rf (
        .clk    (clk),
        .rst_n  (rst_n && !host_halt),
        .raddr1 (id_rs1),
        .raddr2 (id_rs2),
        .rdata1 (rf_rdata1),
        .rdata2 (rf_rdata2),
        .we     (wb_reg_write_qual),
        .waddr  (mem_wb_rd),
        .wdata  (wb_data)
    );

    logic        id_ex_valid;
    logic [31:0] id_ex_pc, id_ex_imm, id_ex_rdata1, id_ex_rdata2, id_ex_pred_target;
    logic [4:0]  id_ex_rs1, id_ex_rs2, id_ex_rd;
    logic [2:0]  id_ex_funct3;
    logic [3:0]  id_ex_alu_op;
    logic        id_ex_alu_src_imm, id_ex_alu_sel_pc, id_ex_alu_sel_zero;
    logic        id_ex_reg_write, id_ex_mem_read, id_ex_mem_write, id_ex_wb_sel_pc4;
    logic        id_ex_is_branch, id_ex_is_jal, id_ex_is_jalr, id_ex_is_ecall;
    logic        id_ex_pred_taken;

    always_ff @(posedge clk) begin
        if (!rst_n || host_halt) begin
            id_ex_valid <= 1'b0;
        end else if (!program_done) begin
            if (flush_id_ex || !if_id_valid) begin
                id_ex_valid     <= 1'b0;
                id_ex_reg_write <= 1'b0;
                id_ex_mem_read  <= 1'b0;
                id_ex_mem_write <= 1'b0;
                id_ex_is_branch <= 1'b0;
                id_ex_is_jal    <= 1'b0;
                id_ex_is_jalr   <= 1'b0;
                id_ex_is_ecall  <= 1'b0;
            end else begin
                id_ex_valid        <= 1'b1;
                id_ex_pc           <= if_id_pc;
                id_ex_imm          <= id_imm;
                id_ex_rdata1       <= rf_rdata1;
                id_ex_rdata2       <= rf_rdata2;
                id_ex_rs1          <= id_rs1;
                id_ex_rs2          <= id_rs2;
                id_ex_rd           <= id_rd;
                id_ex_funct3       <= id_funct3;
                id_ex_alu_op       <= id_alu_op;
                id_ex_alu_src_imm  <= id_alu_src_imm;
                id_ex_alu_sel_pc   <= id_alu_sel_pc;
                id_ex_alu_sel_zero <= id_alu_sel_zero;
                id_ex_reg_write    <= id_reg_write;
                id_ex_mem_read     <= id_mem_read;
                id_ex_mem_write    <= id_mem_write;
                id_ex_wb_sel_pc4   <= id_wb_sel_pc4;
                id_ex_is_branch    <= id_is_branch;
                id_ex_is_jal       <= id_is_jal;
                id_ex_is_jalr      <= id_is_jalr;
                id_ex_is_ecall     <= id_is_ecall;
                id_ex_pred_taken   <= if_id_pred_taken;
                id_ex_pred_target  <= if_id_pred_target;
            end
        end
    end

    logic        ex_mem_valid, ex_mem_reg_write, ex_mem_mem_read, ex_mem_mem_write, ex_mem_wb_sel_pc4, ex_mem_is_ecall;
    logic [4:0]  ex_mem_rd;
    logic [2:0]  ex_mem_funct3;
    logic [31:0] ex_mem_pc4;

    logic        mem_wb_valid, mem_wb_reg_write, mem_wb_mem_read, mem_wb_wb_sel_pc4, mem_wb_is_ecall;
    logic [2:0]  mem_wb_funct3;
    logic [31:0] mem_wb_alu_result, mem_wb_pc4;

    logic [1:0] fwd_a, fwd_b;
    forwarding_unit u_fwd (
        .id_ex_rs1        (id_ex_rs1),
        .id_ex_rs2        (id_ex_rs2),
        .ex_mem_valid     (ex_mem_valid),
        .ex_mem_reg_write (ex_mem_reg_write),
        .ex_mem_rd        (ex_mem_rd),
        .mem_wb_valid     (mem_wb_valid),
        .mem_wb_reg_write (mem_wb_reg_write),
        .mem_wb_rd        (mem_wb_rd),
        .fwd_a            (fwd_a),
        .fwd_b            (fwd_b)
    );

    wire [31:0] ex_mem_fwd_val = ex_mem_wb_sel_pc4 ? ex_mem_pc4 : ex_mem_alu_result;
    wire [31:0] rs1_fwd = (fwd_a == 2'b10) ? ex_mem_fwd_val :
                          (fwd_a == 2'b01) ? wb_data : id_ex_rdata1;
    wire [31:0] rs2_fwd = (fwd_b == 2'b10) ? ex_mem_fwd_val :
                          (fwd_b == 2'b01) ? wb_data : id_ex_rdata2;

    wire [31:0] alu_in_a = id_ex_alu_sel_pc   ? id_ex_pc :
                           (id_ex_alu_sel_zero ? 32'd0    : rs1_fwd);
    wire [31:0] alu_in_b = id_ex_alu_src_imm ? id_ex_imm : rs2_fwd;

    logic [31:0] alu_result;
    alu u_alu (
        .a  (alu_in_a),
        .b  (alu_in_b),
        .op (id_ex_alu_op),
        .y  (alu_result)
    );

    logic actual_taken;
    logic [31:0] actual_target;

    branch_unit u_branch (
        .clk               (clk),
        .rst_n             (rst_n && !host_halt),
        .halt              (cpu_pause),
        .cfg_branch_policy (active_cfg),
        .if_pc             (pc_fetch),
        .pred_taken        (pred_taken),
        .pred_target       (pred_target),
        .ex_valid          (id_ex_valid),
        .ex_pc             (id_ex_pc),
        .ex_imm            (id_ex_imm),
        .ex_funct3         (id_ex_funct3),
        .ex_is_branch      (id_ex_is_branch),
        .ex_is_jal         (id_ex_is_jal),
        .ex_is_jalr        (id_ex_is_jalr),
        .ex_rs1            (rs1_fwd),
        .ex_rs2            (rs2_fwd),
        .ex_pred_taken     (id_ex_pred_taken),
        .ex_pred_target    (id_ex_pred_target),
        .actual_taken      (actual_taken),
        .actual_target     (actual_target),
        .mispredict        (mispredict),
        .correct_next_pc   (correct_next_pc)
    );

    hazard_unit u_hazard (
        .if_id_valid    (if_id_valid),
        .id_rs1         (id_rs1),
        .id_rs2         (id_rs2),
        .id_ex_valid    (id_ex_valid),
        .id_ex_mem_read (id_ex_mem_read),
        .id_ex_rd       (id_ex_rd),
        .mispredict     (mispredict),
        .stall_load_use (stall_load_use),
        .flush_if_id    (flush_if_id),
        .flush_id_ex    (flush_id_ex)
    );

    logic [31:0] ex_mem_store_raw;
    always_ff @(posedge clk) begin
        if (!rst_n || host_halt) begin
            ex_mem_valid <= 1'b0;
        end else if (!program_done) begin
            ex_mem_valid      <= id_ex_valid;
            ex_mem_alu_result <= alu_result;
            ex_mem_store_raw  <= rs2_fwd;
            ex_mem_pc4        <= id_ex_pc + 32'd4;
            ex_mem_rd         <= id_ex_rd;
            ex_mem_funct3     <= id_ex_funct3;
            ex_mem_reg_write  <= id_ex_reg_write;
            ex_mem_mem_read   <= id_ex_mem_read;
            ex_mem_mem_write  <= id_ex_mem_write;
            ex_mem_wb_sel_pc4 <= id_ex_wb_sel_pc4;
            ex_mem_is_ecall   <= id_ex_is_ecall;
        end
    end

    wire is_mmio_addr = (ex_mem_alu_result[31:16] == 16'hFFFF);
    assign dmem_we_qual = !cpu_pause && ex_mem_valid && ex_mem_mem_write && !is_mmio_addr;

    always_comb begin
        dmem_be      = 4'b0000;
        ex_mem_wdata = ex_mem_store_raw;
        case (ex_mem_funct3)
            3'b000: begin
                dmem_be      = 4'b0001 << ex_mem_alu_result[1:0];
                ex_mem_wdata = {4{ex_mem_store_raw[7:0]}};
            end
            3'b001: begin
                dmem_be      = ex_mem_alu_result[1] ? 4'b1100 : 4'b0011;
                ex_mem_wdata = {2{ex_mem_store_raw[15:0]}};
            end
            3'b010: begin
                dmem_be      = 4'b1111;
                ex_mem_wdata = ex_mem_store_raw;
            end
            default: ;
        endcase
    end

    always_ff @(posedge clk) begin
        if (!rst_n || host_halt) begin
            result_reg <= 32'd0;
        end else if (!program_done && ex_mem_valid && ex_mem_mem_write && (ex_mem_alu_result == 32'hFFFF_0030)) begin
            result_reg <= ex_mem_store_raw;
        end
    end

    always_ff @(posedge clk) begin
        if (!rst_n || host_halt) begin
            mem_wb_valid <= 1'b0;
        end else if (!program_done) begin
            mem_wb_valid      <= ex_mem_valid;
            mem_wb_alu_result <= ex_mem_alu_result;
            mem_wb_pc4        <= ex_mem_pc4;
            mem_wb_rd         <= ex_mem_rd;
            mem_wb_funct3     <= ex_mem_funct3;
            mem_wb_reg_write  <= ex_mem_reg_write;
            mem_wb_mem_read   <= ex_mem_mem_read;
            mem_wb_wb_sel_pc4 <= ex_mem_wb_sel_pc4;
            mem_wb_is_ecall   <= ex_mem_is_ecall;
        end
    end

    logic [31:0] load_data_ext;
    wire  [1:0]  wb_byte_off = mem_wb_alu_result[1:0];
    wire  [7:0]  wb_byte     = (wb_byte_off==2'd0)?dmem_rdata[7:0]:(wb_byte_off==2'd1)?dmem_rdata[15:8]:(wb_byte_off==2'd2)?dmem_rdata[23:16]:dmem_rdata[31:24];
    wire  [15:0] wb_half     = wb_byte_off[1] ? dmem_rdata[31:16] : dmem_rdata[15:0];

    always_comb begin
        case (mem_wb_funct3)
            3'b000: load_data_ext = {{24{wb_byte[7]}}, wb_byte};
            3'b001: load_data_ext = {{16{wb_half[15]}}, wb_half};
            3'b010: load_data_ext = dmem_rdata;
            3'b100: load_data_ext = {24'd0, wb_byte};
            3'b101: load_data_ext = {16'd0, wb_half};
            default: load_data_ext = dmem_rdata;
        endcase
    end

    assign wb_data = mem_wb_wb_sel_pc4 ? mem_wb_pc4 :
                     (mem_wb_mem_read  ? load_data_ext : mem_wb_alu_result);
    assign wb_reg_write_qual = !cpu_pause && mem_wb_valid && mem_wb_reg_write;

    always_ff @(posedge clk) begin
        if (!rst_n || host_halt)
            program_done <= 1'b0;
        else if (mem_wb_valid && mem_wb_is_ecall)
            program_done <= 1'b1;
    end

    performance_counters u_perf (
        .clk              (clk),
        .rst_n            (rst_n && !host_halt),
        .active           (!cpu_pause),
        .stall_event      (stall_load_use),
        .retire_event     (mem_wb_valid && !mem_wb_is_ecall),
        .branch_event     (id_ex_valid && id_ex_is_branch),
        .mispredict_event (id_ex_valid && id_ex_is_branch && mispredict),
        .load_event       (ex_mem_valid && ex_mem_mem_read),
        .store_event      (ex_mem_valid && ex_mem_mem_write),
        .cnt_cycles       (cnt_cycles),
        .cnt_retired      (cnt_retired),
        .cnt_stalls       (cnt_stalls),
        .cnt_branches     (cnt_branches),
        .cnt_mispredicts  (cnt_mispredicts),
        .cnt_loads        (cnt_loads),
        .cnt_stores       (cnt_stores)
    );
endmodule
