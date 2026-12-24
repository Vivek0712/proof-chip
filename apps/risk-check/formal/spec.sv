// The specification of the pre-trade risk check, written separately from the design.
// It keeps its own record of what was accepted (ghost state) and checks, for every
// sequence of orders and every configuration:
//   S1 one decision per order: a decision comes out exactly one cycle after each order
//   S2 an accepted order has a quantity between 1 and the limit
//   S3 an accepted order has a price inside the band
//   S4 the total notional ever accepted never exceeds the credit limit
//   S5 no false rejects: an order that meets every limit is accepted
// The configuration is free but held still while orders flow (as a desk sets limits
// before trading), and the design is reset once, at power-on. Nothing else is assumed
// about the orders. The reject reason code (out_reason) is not specified.
module spec (input wire clk);
    (* anyseq *)   reg        in_valid;
    (* anyseq *)   reg [31:0] in_price, in_qty;
    (* anyconst *) reg [31:0] cfg_max_qty, cfg_price_lo, cfg_price_hi;
    (* anyconst *) reg [63:0] cfg_credit;

    reg init = 1'b1;
    wire rst = init;
    always @(posedge clk) init <= 1'b0;

    wire        out_valid, out_accept;
    wire [1:0]  out_reason;
    wire [63:0] used;
    risk_check dut (
        .clk(clk), .rst(rst), .in_valid(in_valid), .in_price(in_price), .in_qty(in_qty),
        .cfg_max_qty(cfg_max_qty), .cfg_price_lo(cfg_price_lo), .cfg_price_hi(cfg_price_hi),
        .cfg_credit(cfg_credit), .out_valid(out_valid), .out_accept(out_accept),
        .out_reason(out_reason), .used(used));

    // The order the decision refers to, and the ghost record of accepted notional.
    reg        p_valid = 1'b0;
    reg [31:0] p_price, p_qty;
    reg [65:0] accepted = 66'd0;     // wide enough that it can never wrap
    reg [65:0] p_accepted = 66'd0;   // the record as it stood when the order came in
    wire [65:0] p_notional = {34'd0, p_price} * {34'd0, p_qty};
    // Total accepted so far, counting the decision that is coming out now.
    wire [65:0] cur_total = (out_valid && out_accept) ? accepted + p_notional : accepted;

    always @(posedge clk) begin
        p_valid    <= !rst && in_valid;
        p_price    <= in_price;
        p_qty      <= in_qty;
        p_accepted <= cur_total;
    end
    always @(posedge clk)
        if (!rst && out_valid && out_accept) accepted <= accepted + p_notional;

    always @(*) if (!init) begin
        // S1
        assert (out_valid == p_valid);
        if (out_valid && out_accept) begin
            // S2
            assert (p_qty != 32'd0 && p_qty <= cfg_max_qty);
            // S3
            assert (p_price >= cfg_price_lo && p_price <= cfg_price_hi);
        end
        // S4, checked on the record including the decision that just came out
        assert (cur_total <= {2'b0, cfg_credit});
        // S5
        if (out_valid && p_qty != 32'd0 && p_qty <= cfg_max_qty
                && p_price >= cfg_price_lo && p_price <= cfg_price_hi
                && p_accepted + p_notional <= {2'b0, cfg_credit})
            assert (out_accept);
        // Inductive strengthening (an invariant about the design, not part of the spec):
        // the design's running total equals the ghost record once the last decision is counted.
`ifndef NO_STRENGTHEN
        assert ({2'b0, used} == cur_total);
`endif
    end

`ifdef DESK
    // A realistic desk configuration, used only to get a readable counterexample:
    // up to 1,000,000 shares per order, prices from 1 to 100,000 ticks,
    // and a credit line of 10,000,000,000 tick-shares.
    always @(*) assume (cfg_max_qty == 32'd1000000 && cfg_price_lo == 32'd1
                        && cfg_price_hi == 32'd100000 && cfg_credit == 64'd10000000000);
`endif

    // Reachability: each outcome can happen, so the checks are not vacuous.
    always @(*) if (!init) begin
        cover (out_valid && out_accept);
        cover (out_valid && !out_accept && out_reason == 2'd1);
        cover (out_valid && !out_accept && out_reason == 2'd2);
        cover (out_valid && !out_accept && out_reason == 2'd3);
        cover (out_valid && out_accept && accepted != 66'd0);
    end
endmodule
