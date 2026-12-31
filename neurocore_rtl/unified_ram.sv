module unified_ram #(
    parameter int WORDS = 8192 // 32 KB
)(
    input  logic        clk,

    // Port A: Instruction Fetch (or Host Memory Load when halted)
    input  logic        imem_en,
    input  logic [31:0] imem_addr,
    output logic [31:0] imem_rdata,

    input  logic        host_we,
    input  logic [31:0] host_addr,
    input  logic [31:0] host_wdata,

    // Port B: Data Memory (MEM stage)
    input  logic        dmem_we,
    input  logic [3:0]  dmem_be,
    input  logic [31:0] dmem_addr,
    input  logic [31:0] dmem_wdata,
    output logic [31:0] dmem_rdata
);
    logic [31:0] mem [0:WORDS-1];

    wire [12:0] imem_word_addr = imem_addr[14:2];
    wire [12:0] host_word_addr = host_addr[14:2];
    wire [12:0] dmem_word_addr = dmem_addr[14:2];

    // Port A: Synchronous read + host upload write
    always_ff @(posedge clk) begin
        if (host_we) begin
            mem[host_word_addr] <= host_wdata;
        end
        if (imem_en) begin
            imem_rdata <= mem[imem_word_addr];
        end
    end

    // Port B: Synchronous read/write with byte enables
    always_ff @(posedge clk) begin
        if (dmem_we) begin
            if (dmem_be[0]) mem[dmem_word_addr][7:0]   <= dmem_wdata[7:0];
            if (dmem_be[1]) mem[dmem_word_addr][15:8]  <= dmem_wdata[15:8];
            if (dmem_be[2]) mem[dmem_word_addr][23:16] <= dmem_wdata[23:16];
            if (dmem_be[3]) mem[dmem_word_addr][31:24] <= dmem_wdata[31:24];
        end
        dmem_rdata <= mem[dmem_word_addr];
    end
endmodule
