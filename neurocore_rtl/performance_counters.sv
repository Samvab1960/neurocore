module performance_counters (
    input  logic        clk,
    input  logic        rst_n,
    input  logic        active,

    input  logic        stall_event,
    input  logic        retire_event,
    input  logic        branch_event,
    input  logic        mispredict_event,
    input  logic        load_event,
    input  logic        store_event,

    output logic [31:0] cnt_cycles,
    output logic [31:0] cnt_retired,
    output logic [31:0] cnt_stalls,
    output logic [31:0] cnt_branches,
    output logic [31:0] cnt_mispredicts,
    output logic [31:0] cnt_loads,
    output logic [31:0] cnt_stores
);
    always_ff @(posedge clk) begin
        if (!rst_n) begin
            cnt_cycles      <= 32'd0;
            cnt_retired     <= 32'd0;
            cnt_stalls      <= 32'd0;
            cnt_branches    <= 32'd0;
            cnt_mispredicts <= 32'd0;
            cnt_loads       <= 32'd0;
            cnt_stores      <= 32'd0;
        end else if (active) begin
            cnt_cycles <= cnt_cycles + 32'd1;
            if (retire_event)     cnt_retired     <= cnt_retired + 32'd1;
            if (stall_event)      cnt_stalls      <= cnt_stalls + 32'd1;
            if (branch_event)     cnt_branches    <= cnt_branches + 32'd1;
            if (mispredict_event) cnt_mispredicts <= cnt_mispredicts + 32'd1;
            if (load_event)       cnt_loads       <= cnt_loads + 32'd1;
            if (store_event)      cnt_stores      <= cnt_stores + 32'd1;
        end
    end
endmodule
