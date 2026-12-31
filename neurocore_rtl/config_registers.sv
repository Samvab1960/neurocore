module config_registers #(
    parameter int FIXED_CFG = -1
)(
    input  logic       clk,
    input  logic       rst_n,
    input  logic       host_halt,
    input  logic       host_cfg_we,
    input  logic [1:0] host_cfg_wdata,
    output logic [1:0] active_cfg
);
    generate
        if (FIXED_CFG >= 0) begin : gen_fixed
            assign active_cfg = FIXED_CFG[1:0];
        end else begin : gen_dynamic
            always_ff @(posedge clk) begin
                if (!rst_n) begin
                    active_cfg <= 2'd0;
                end else if (host_halt && host_cfg_we) begin
                    if (host_cfg_wdata <= 2'd2)
                        active_cfg <= host_cfg_wdata;
                end
            end
        end
    endgenerate
endmodule
