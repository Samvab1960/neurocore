module fpga_top #(
    parameter int CLK_FREQ_HZ = 27_000_000,
    parameter int BAUD_RATE   = 115_200
)(
    input  logic       clk,
    input  logic       rst_n,
    input  logic       uart_rx,
    output logic       uart_tx,
    output logic [1:0] led_cfg,
    output logic       led_done
);
    logic        host_halt, host_mem_we, host_cfg_we, program_done;
    logic [31:0] host_mem_addr, host_mem_wdata, result_reg;
    logic [1:0]  host_cfg_wdata, active_cfg;
    logic [31:0] cnt_cycles, cnt_retired, cnt_stalls, cnt_branches;
    logic [31:0] cnt_mispredicts, cnt_loads, cnt_stores;

    assign led_cfg  = active_cfg;
    assign led_done = program_done;

    uart_mmio_bridge #(
        .CLK_FREQ_HZ (CLK_FREQ_HZ),
        .BAUD_RATE   (BAUD_RATE)
    ) u_uart (
        .clk             (clk),
        .rst_n           (rst_n),
        .uart_rx         (uart_rx),
        .uart_tx         (uart_tx),
        .host_halt       (host_halt),
        .host_mem_we     (host_mem_we),
        .host_mem_addr   (host_mem_addr),
        .host_mem_wdata  (host_mem_wdata),
        .host_cfg_we     (host_cfg_we),
        .host_cfg_wdata  (host_cfg_wdata),
        .program_done    (program_done),
        .result_reg      (result_reg),
        .cnt_cycles      (cnt_cycles),
        .cnt_retired     (cnt_retired),
        .cnt_stalls      (cnt_stalls),
        .cnt_branches    (cnt_branches),
        .cnt_mispredicts (cnt_mispredicts),
        .cnt_loads       (cnt_loads),
        .cnt_stores      (cnt_stores)
    );

    top_neurocore u_core (
        .clk             (clk),
        .rst_n           (rst_n),
        .host_halt       (host_halt),
        .host_mem_we     (host_mem_we),
        .host_mem_addr   (host_mem_addr),
        .host_mem_wdata  (host_mem_wdata),
        .host_cfg_we     (host_cfg_we),
        .host_cfg_wdata  (host_cfg_wdata),
        .program_done    (program_done),
        .result_reg      (result_reg),
        .active_cfg      (active_cfg),
        .cnt_cycles      (cnt_cycles),
        .cnt_retired     (cnt_retired),
        .cnt_stalls      (cnt_stalls),
        .cnt_branches    (cnt_branches),
        .cnt_mispredicts (cnt_mispredicts),
        .cnt_loads       (cnt_loads),
        .cnt_stores      (cnt_stores)
    );
endmodule
