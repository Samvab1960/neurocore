module hazard_unit (
    input  logic       if_id_valid,
    input  logic [4:0] id_rs1,
    input  logic [4:0] id_rs2,

    input  logic       id_ex_valid,
    input  logic       id_ex_mem_read,
    input  logic [4:0] id_ex_rd,

    input  logic       mispredict,

    output logic       stall_load_use,
    output logic       flush_if_id,
    output logic       flush_id_ex
);
    always_comb begin
        stall_load_use = !mispredict && if_id_valid && id_ex_valid && id_ex_mem_read &&
                         (id_ex_rd != 5'd0) &&
                         ((id_ex_rd == id_rs1) || (id_ex_rd == id_rs2));

        flush_if_id = mispredict;
        flush_id_ex = mispredict || stall_load_use;
    end
endmodule
