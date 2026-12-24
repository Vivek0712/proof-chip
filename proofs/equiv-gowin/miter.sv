// Miter: rtl/proofchip_core.v (gold) and its Gowin netlist (gate), same inputs.
// Copied from proofs/equiv/miter.sv (M2); the only change is that each Gowin
// register-file word is 36 bits wide, of which bits 31:0 hold the register
// (t_pa/t_pb take the 4 unused bits, which are not compared).
// Built and run by equiv-core.sh. All inputs are free in every cycle.
//
// ASSUMPTIONS, all about the first cycle only:
//   A1  rst is high at the first clock edge.
//   A2  insn_q powers up equal on both sides.
//   A3  registers x1..x31 power up equal in the RTL and in BOTH block RAM copies.
// A2 and the RTL half of A3 only pick a power-up state of the RTL, which leaves these
// unspecified. That the two block RAM copies agree at power-up is a real assumption.
//
// The assertions compare every output in every cycle after the first edge, whether or
// not the matching valid is high. The state comparisons make the induction close.
// The forwarding flip-flops need no invariant: they are reloaded on every edge, so
// two steps of induction determine them.

`default_nettype none
`include "regs.vh"

module miter (
    input wire        clk,
    input wire        rst,
    input wire        imem_ready,
    input wire [31:0] imem_rdata,
    input wire        dmem_ready,
    input wire [31:0] dmem_rdata
);
    wire        g_imem_valid, t_imem_valid, g_dmem_valid, t_dmem_valid;
    wire        g_halted, t_halted;
    wire [31:0] g_imem_addr, t_imem_addr, g_dmem_addr, t_dmem_addr;
    wire [31:0] g_dmem_wdata, t_dmem_wdata;
    wire [3:0]  g_dmem_wmask, t_dmem_wmask;

    wire [1:0]  g_state, t_state;
    wire [31:0] g_pc_q, t_pc_q, g_insn_q, t_insn_q;
    wire [1023:0] g_regs;         // register i is bits 32*i+31:32*i; x0 is unused
    wire [1023:0] t_a;            // block RAM copy for read port 0
    wire [1023:0] t_b;            // block RAM copy for read port 1
    wire [127:0]  t_pa, t_pb;     // bits 35:32 of each BSRAM word, unused

    gold u_gold (
        .clk(clk), .rst(rst),
        .imem_valid(g_imem_valid), .imem_ready(imem_ready),
        .imem_addr(g_imem_addr), .imem_rdata(imem_rdata),
        .dmem_valid(g_dmem_valid), .dmem_ready(dmem_ready),
        .dmem_addr(g_dmem_addr), .dmem_wmask(g_dmem_wmask),
        .dmem_wdata(g_dmem_wdata), .dmem_rdata(dmem_rdata),
        .halted(g_halted),
        .state(g_state), .pc_q(g_pc_q), .insn_q(g_insn_q),
        `GOLD_REGS
    );

    gate u_gate (
        .clk(clk), .rst(rst),
        .imem_valid(t_imem_valid), .imem_ready(imem_ready),
        .imem_addr(t_imem_addr), .imem_rdata(imem_rdata),
        .dmem_valid(t_dmem_valid), .dmem_ready(dmem_ready),
        .dmem_addr(t_dmem_addr), .dmem_wmask(t_dmem_wmask),
        .dmem_wdata(t_dmem_wdata), .dmem_rdata(dmem_rdata),
        .halted(t_halted),
        .state(t_state), .pc_q(t_pc_q), .insn_q(t_insn_q),
        `GATE_REGS
    );

    reg started = 1'b0;          // 0 only before the first clock edge
    always @(posedge clk) started <= 1'b1;

    always @* if (!started) begin
        assume (rst);                                              // A1
        assume (g_insn_q == t_insn_q);                             // A2
    end

    always @* if (started) begin
        assert (g_imem_valid == t_imem_valid);
        assert (g_imem_addr  == t_imem_addr);
        assert (g_dmem_valid == t_dmem_valid);
        assert (g_dmem_addr  == t_dmem_addr);
        assert (g_dmem_wmask == t_dmem_wmask);
        assert (g_dmem_wdata == t_dmem_wdata);
        assert (g_halted     == t_halted);

        assert (g_state  == t_state);
        assert (g_pc_q   == t_pc_q);
        assert (g_insn_q == t_insn_q);
    end

    genvar i;
    generate for (i = 1; i < 32; i = i + 1) begin : r
        always @* begin
            if (!started) assume (g_regs[32*i +: 32] == t_a[32*i +: 32] && g_regs[32*i +: 32] == t_b[32*i +: 32]);  // A3
            if (started)  assert (g_regs[32*i +: 32] == t_a[32*i +: 32] && g_regs[32*i +: 32] == t_b[32*i +: 32]);
        end
    end endgenerate

    // The proof would be worthless if the assumptions excluded real behaviour.
    // Everything is observed on the gate side.
    reg wrote_x5 = 1'b0;         // x5 changed in the block RAM
    reg [31:0] x5_last;
    always @(posedge clk) begin
        x5_last  <= t_a[5*32 +: 32];
        if (started && !rst && t_a[5*32 +: 32] != x5_last) wrote_x5 <= 1'b1;
    end

    always @* if (started && !rst) begin
        cover (t_imem_valid && t_imem_addr != 0);                  // next instruction
        cover (t_dmem_valid && t_dmem_wmask == 4'b1111);           // store word
        cover (t_dmem_valid && t_dmem_wmask == 4'b1000);           // store byte, lane 3
        cover (t_dmem_valid && t_dmem_wmask == 4'b0000);           // load
        cover (t_halted);                                          // trap
        cover (wrote_x5 && t_dmem_valid && t_dmem_wmask == 4'b1111 // written, then stored
               && t_insn_q[24:20] == 5'd5 && t_dmem_wdata == 32'hdead_beef);
    end
    // The branch-taken path: the PC goes backwards.
    reg [31:0] pc_last;
    always @(posedge clk) pc_last <= t_pc_q;
    always @* if (started && !rst) cover (pc_last == 32'h8 && t_pc_q == 32'h4);
endmodule

`default_nettype wire
