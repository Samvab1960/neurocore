module uart_mmio_bridge #(
    parameter int CLK_FREQ_HZ = 27_000_000,
    parameter int BAUD_RATE   = 115_200
)(
    input  logic        clk,
    input  logic        rst_n,

    // Physical UART Pins
    input  logic        uart_rx,
    output logic        uart_tx,

    // Host Control Ports to top_neurocore
    output logic        host_halt,
    output logic        host_mem_we,
    output logic [31:0] host_mem_addr,
    output logic [31:0] host_mem_wdata,
    output logic        host_cfg_we,
    output logic [1:0]  host_cfg_wdata,

    // Status & Performance Counters from top_neurocore
    input  logic        program_done,
    input  logic [31:0] result_reg,
    input  logic [31:0] cnt_cycles,
    input  logic [31:0] cnt_retired,
    input  logic [31:0] cnt_stalls,
    input  logic [31:0] cnt_branches,
    input  logic [31:0] cnt_mispredicts,
    input  logic [31:0] cnt_loads,
    input  logic [31:0] cnt_stores
);
    localparam int CLKS_PER_BIT = CLK_FREQ_HZ / BAUD_RATE;
    localparam int HALF_BIT     = CLKS_PER_BIT / 2;

    // ---------------------------------------------------------
    // UART RX (8N1)
    // ---------------------------------------------------------
    logic [2:0]  rx_sync;
    always_ff @(posedge clk) begin
        if (!rst_n) rx_sync <= 3'b111;
        else        rx_sync <= {rx_sync[1:0], uart_rx};
    end
    wire rx_in = rx_sync[2];

    typedef enum logic [1:0] {RX_IDLE, RX_START, RX_DATA, RX_STOP} rx_state_t;
    rx_state_t rx_state;
    logic [15:0] rx_clk_cnt;
    logic [2:0]  rx_bit_idx;
    logic [7:0]  rx_shift;
    logic        rx_valid;
    logic [7:0]  rx_byte;

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            rx_state   <= RX_IDLE;
            rx_clk_cnt <= 16'd0;
            rx_bit_idx <= 3'd0;
            rx_shift   <= 8'd0;
            rx_valid   <= 1'b0;
            rx_byte    <= 8'd0;
        end else begin
            rx_valid <= 1'b0;
            case (rx_state)
                RX_IDLE: begin
                    rx_clk_cnt <= 16'd0;
                    rx_bit_idx <= 3'd0;
                    if (!rx_in) rx_state <= RX_START;
                end
                RX_START: begin
                    if (rx_clk_cnt == 16'(HALF_BIT)) begin
                        if (!rx_in) begin
                            rx_clk_cnt <= 16'd0;
                            rx_state   <= RX_DATA;
                        end else begin
                            rx_state   <= RX_IDLE;
                        end
                    end else begin
                        rx_clk_cnt <= rx_clk_cnt + 16'd1;
                    end
                end
                RX_DATA: begin
                    if (rx_clk_cnt == 16'(CLKS_PER_BIT - 1)) begin
                        rx_clk_cnt           <= 16'd0;
                        rx_shift[rx_bit_idx] <= rx_in;
                        if (rx_bit_idx == 3'd7) rx_state <= RX_STOP;
                        else                    rx_bit_idx <= rx_bit_idx + 3'd1;
                    end else begin
                        rx_clk_cnt <= rx_clk_cnt + 16'd1;
                    end
                end
                RX_STOP: begin
                    if (rx_clk_cnt == 16'(CLKS_PER_BIT - 1)) begin
                        rx_valid <= 1'b1;
                        rx_byte  <= rx_shift;
                        rx_state <= RX_IDLE;
                    end else begin
                        rx_clk_cnt <= rx_clk_cnt + 16'd1;
                    end
                end
            endcase
        end
    end

    // ---------------------------------------------------------
    // UART TX (8N1)
    // ---------------------------------------------------------
    typedef enum logic [1:0] {TX_IDLE, TX_START, TX_DATA, TX_STOP} tx_state_t;
    tx_state_t   tx_state;
    logic [15:0] tx_clk_cnt;
    logic [2:0]  tx_bit_idx;
    logic [7:0]  tx_shift;
    logic        tx_start;
    logic [7:0]  tx_data;
    wire         tx_busy = (tx_state != TX_IDLE);

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            tx_state   <= TX_IDLE;
            uart_tx    <= 1'b1;
            tx_clk_cnt <= 16'd0;
            tx_bit_idx <= 3'd0;
            tx_shift   <= 8'd0;
        end else begin
            case (tx_state)
                TX_IDLE: begin
                    uart_tx    <= 1'b1;
                    tx_clk_cnt <= 16'd0;
                    tx_bit_idx <= 3'd0;
                    if (tx_start) begin
                        tx_shift <= tx_data;
                        tx_state <= TX_START;
                    end
                end
                TX_START: begin
                    uart_tx <= 1'b0;
                    if (tx_clk_cnt == 16'(CLKS_PER_BIT - 1)) begin
                        tx_clk_cnt <= 16'd0;
                        tx_state   <= TX_DATA;
                    end else begin
                        tx_clk_cnt <= tx_clk_cnt + 16'd1;
                    end
                end
                TX_DATA: begin
                    uart_tx <= tx_shift[tx_bit_idx];
                    if (tx_clk_cnt == 16'(CLKS_PER_BIT - 1)) begin
                        tx_clk_cnt <= 16'd0;
                        if (tx_bit_idx == 3'd7) tx_state <= TX_STOP;
                        else                    tx_bit_idx <= tx_bit_idx + 3'd1;
                    end else begin
                        tx_clk_cnt <= tx_clk_cnt + 16'd1;
                    end
                end
                TX_STOP: begin
                    uart_tx <= 1'b1;
                    if (tx_clk_cnt == 16'(CLKS_PER_BIT - 1)) begin
                        tx_clk_cnt <= 16'd0;
                        tx_state   <= TX_IDLE;
                    end else begin
                        tx_clk_cnt <= tx_clk_cnt + 16'd1;
                    end
                end
            endcase
        end
    end

    // ---------------------------------------------------------
    // MMIO Command FSM (Matches fpga_uart.py)
    // ---------------------------------------------------------
    localparam logic [7:0] CMD_HALT          = 8'h01;
    localparam logic [7:0] CMD_WRITE_MEM     = 8'h02;
    localparam logic [7:0] CMD_SET_CONFIG    = 8'h03;
    localparam logic [7:0] CMD_RUN           = 8'h04;
    localparam logic [7:0] CMD_READ_COUNTERS = 8'h05;

    typedef enum logic [2:0] {
        ST_IDLE, ST_GET_LEN, ST_RECV_DATA, ST_GET_CFG,
        ST_SEND_ACK, ST_WAIT_DONE, ST_SEND_CNTRS, ST_WAIT_TX
    } cmd_state_t;

    cmd_state_t  state, next_after_tx;
    logic [31:0] total_len, byte_idx, word_buf;
    logic [1:0]  len_cnt;
    logic [5:0]  cntr_byte_idx;
    logic [255:0] cntr_snapshot;

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            state          <= ST_IDLE;
            next_after_tx  <= ST_IDLE;
            host_halt      <= 1'b1;
            host_mem_we    <= 1'b0;
            host_mem_addr  <= 32'd0;
            host_mem_wdata <= 32'd0;
            host_cfg_we    <= 1'b0;
            host_cfg_wdata <= 2'd0;
            tx_start       <= 1'b0;
            tx_data        <= 8'd0;
            total_len      <= 32'd0;
            byte_idx       <= 32'd0;
            word_buf       <= 32'd0;
            len_cnt        <= 2'd0;
            cntr_byte_idx  <= 6'd0;
            cntr_snapshot  <= 256'd0;
        end else begin
            host_mem_we <= 1'b0;
            host_cfg_we <= 1'b0;
            tx_start    <= 1'b0;

            case (state)
                ST_IDLE: begin
                    if (rx_valid) begin
                        case (rx_byte)
                            CMD_HALT: host_halt <= 1'b1;
                            CMD_WRITE_MEM: begin
                                host_halt     <= 1'b1;
                                len_cnt       <= 2'd0;
                                byte_idx      <= 32'd0;
                                host_mem_addr <= 32'd0;
                                state         <= ST_GET_LEN;
                            end
                            CMD_SET_CONFIG: begin
                                host_halt <= 1'b1;
                                state     <= ST_GET_CFG;
                            end
                            CMD_RUN: begin
                                host_halt <= 1'b0;
                                state     <= ST_WAIT_DONE;
                            end
                            CMD_READ_COUNTERS: begin
                                cntr_snapshot <= {result_reg, cnt_stores, cnt_loads,
                                                  cnt_mispredicts, cnt_branches,
                                                  cnt_stalls, cnt_retired, cnt_cycles};
                                cntr_byte_idx <= 6'd0;
                                state         <= ST_SEND_CNTRS;
                            end
                            default: ;
                        endcase
                    end
                end

                ST_GET_LEN: begin
                    if (rx_valid) begin
                        total_len <= {rx_byte, total_len[31:8]};
                        if (len_cnt == 2'd3) begin
                            if ({rx_byte, total_len[31:8]} == 32'd0)
                                state <= ST_SEND_ACK;
                            else
                                state <= ST_RECV_DATA;
                        end else begin
                            len_cnt <= len_cnt + 2'd1;
                        end
                    end
                end

                ST_RECV_DATA: begin
                    if (rx_valid) begin
                        word_buf <= {rx_byte, word_buf[31:8]};
                        if (byte_idx[1:0] == 2'd3) begin
                            host_mem_we    <= 1'b1;
                            host_mem_wdata <= {rx_byte, word_buf[31:8]};
                            host_mem_addr <= {byte_idx[31:2], 2'd0};
                        end
                        if (byte_idx + 32'd1 >= total_len) begin
                            state <= ST_SEND_ACK;
                        end
                        byte_idx <= byte_idx + 32'd1;
                    end
                end

                ST_GET_CFG: begin
                    if (rx_valid) begin
                        host_cfg_we    <= 1'b1;
                        host_cfg_wdata <= rx_byte[1:0];
                        state          <= ST_SEND_ACK;
                    end
                end

                ST_SEND_ACK: begin
                    if (!tx_busy) begin
                        tx_data       <= 8'hAA;
                        tx_start      <= 1'b1;
                        next_after_tx <= ST_IDLE;
                        state         <= ST_WAIT_TX;
                    end
                end

                ST_WAIT_DONE: begin
                    if (program_done && !tx_busy) begin
                        tx_data       <= 8'h55;
                        tx_start      <= 1'b1;
                        next_after_tx <= ST_IDLE;
                        state         <= ST_WAIT_TX;
                    end
                end

                ST_SEND_CNTRS: begin
                    if (!tx_busy) begin
                        tx_data  <= cntr_snapshot[7:0];
                        tx_start <= 1'b1;
                        cntr_snapshot <= {8'd0, cntr_snapshot[255:8]};
                        if (cntr_byte_idx == 6'd31) begin
                            next_after_tx <= ST_IDLE;
                        end else begin
                            cntr_byte_idx <= cntr_byte_idx + 6'd1;
                            next_after_tx <= ST_SEND_CNTRS;
                        end
                        state <= ST_WAIT_TX;
                    end
                end

                ST_WAIT_TX: begin
                    // Wait 1+ cycle until TX starts and finishes
                    if (!tx_start && !tx_busy) state <= next_after_tx;
                end

                default: state <= ST_IDLE;
            endcase
        end
    end
endmodule
