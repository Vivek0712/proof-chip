// riscv-formal wrapper for proofchip_core (docs/design.md, section 7).
//
// Both memory ports are driven by unconstrained values that the solver picks
// freely in every cycle, so the proofs cover any memory contents and any
// ready timing. The only assumption is bounded waiting, and it exists only
// when the generator defines RISCV_FORMAL_FAIRNESS (the liveness check).

module rvfi_wrapper (
    input clock,
    input reset,
    `RVFI_OUTPUTS
);
    (* keep *) `rvformal_rand_reg        imem_ready;
    (* keep *) `rvformal_rand_reg [31:0] imem_rdata;
    (* keep *) `rvformal_rand_reg        dmem_ready;
    (* keep *) `rvformal_rand_reg [31:0] dmem_rdata;

    (* keep *) wire        imem_valid;
    (* keep *) wire [31:0] imem_addr;
    (* keep *) wire        dmem_valid;
    (* keep *) wire [31:0] dmem_addr;
    (* keep *) wire [3:0]  dmem_wmask;
    (* keep *) wire [31:0] dmem_wdata;
    (* keep *) wire        halted;

    proofchip_core uut (
        .clk        (clock),
        .rst        (reset),

        .imem_valid (imem_valid),
        .imem_ready (imem_ready),
        .imem_addr  (imem_addr),
        .imem_rdata (imem_rdata),

        .dmem_valid (dmem_valid),
        .dmem_ready (dmem_ready),
        .dmem_addr  (dmem_addr),
        .dmem_wmask (dmem_wmask),
        .dmem_wdata (dmem_wdata),
        .dmem_rdata (dmem_rdata),

        .halted     (halted),

        `RVFI_CONN
    );

`ifdef RISCV_FORMAL_FAIRNESS
    // Each port waits at most 3 consecutive cycles (valid && !ready).
    reg [1:0] imem_waits = 0;
    reg [1:0] dmem_waits = 0;

    always @(posedge clock) begin
        imem_waits <= (!reset && imem_valid && !imem_ready) ? imem_waits + 2'd1 : 2'd0;
        dmem_waits <= (!reset && dmem_valid && !dmem_ready) ? dmem_waits + 2'd1 : 2'd0;

        if (!reset && imem_valid && imem_waits == 2'd3) assume (imem_ready);
        if (!reset && dmem_valid && dmem_waits == 2'd3) assume (dmem_ready);
    end
`endif
endmodule
