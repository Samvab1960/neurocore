module forwarding_unit (
    input  logic [4:0] id_ex_rs1,
    input  logic [4:0] id_ex_rs2,

    input  logic       ex_mem_valid,
    input  logic       ex_mem_reg_write,
    input  logic [4:0] ex_mem_rd,

    input  logic       mem_wb_valid,
    input  logic       mem_wb_reg_write,
    input  logic [4:0] mem_wb_rd,

    output logic [1:0] fwd_a,
    output logic [1:0] fwd_b
);
    always_comb begin
        if (ex_mem_valid && ex_mem_reg_write && (ex_mem_rd != 5'd0) && (ex_mem_rd == id_ex_rs1))
            fwd_a = 2'b10;
        else if (mem_wb_valid && mem_wb_reg_write && (mem_wb_rd != 5'd0) && (mem_wb_rd == id_ex_rs1))
            fwd_a = 2'b01;
        else
            fwd_a = 2'b00;

        if (ex_mem_valid && ex_mem_reg_write && (ex_mem_rd != 5'd0) && (ex_mem_rd == id_ex_rs2))
            fwd_b = 2'b10;
        else if (mem_wb_valid && mem_wb_reg_write && (mem_wb_rd != 5'd0) && (mem_wb_rd == id_ex_rs2))
            fwd_b = 2'b01;
        else
            fwd_b = 2'b00;
    end
endmodule
