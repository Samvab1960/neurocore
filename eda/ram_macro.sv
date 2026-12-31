(* blackbox *)
module unified_ram #(
    parameter int WORDS = 8192
)(
    input  logic        clk,
    input  logic        imem_en,
    input  logic [31:0] imem_addr,
    output logic [31:0] imem_rdata,
    input  logic        host_we,
    input  logic [31:0] host_addr,
    input  logic [31:0] host_wdata,
    input  logic        dmem_we,
    input  logic [3:0]  dmem_be,
    input  logic [31:0] dmem_addr,
    input  logic [31:0] dmem_wdata,
    output logic [31:0] dmem_rdata
);
endmodule
