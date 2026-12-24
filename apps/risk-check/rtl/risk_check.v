// Pre-trade risk check: one order in, one decision out, one cycle later.
// An order is accepted only if
//   1. its quantity is between 1 and cfg_max_qty,
//   2. its price is inside the band [cfg_price_lo, cfg_price_hi], and
//   3. the notional (price x quantity) of everything accepted so far, plus this order,
//      stays within cfg_credit.
// Prices are in ticks and quantities in shares, both unsigned. Planted bugs for the
// negative proofs are selected with `define BUG_* (see ../run.sh); the default build has none.
module risk_check (
    input  wire        clk,
    input  wire        rst,
    input  wire        in_valid,
    input  wire [31:0] in_price,
    input  wire [31:0] in_qty,
    input  wire [31:0] cfg_max_qty,
    input  wire [31:0] cfg_price_lo,
    input  wire [31:0] cfg_price_hi,
    input  wire [63:0] cfg_credit,
    output reg         out_valid,
    output reg         out_accept,
    output reg  [1:0]  out_reason,   // 0 accepted, 1 quantity, 2 price band, 3 credit
    output reg  [63:0] used          // notional accepted so far
);
`ifdef BUG_WRAP32
    wire [63:0] notional = {32'd0, in_price * in_qty};           // product kept in 32 bits
`else
    wire [63:0] notional = {32'd0, in_price} * {32'd0, in_qty};
`endif
    wire [64:0] total = {1'b0, used} + {1'b0, notional};

`ifdef BUG_QTY_OFF_BY_ONE
    wire qty_ok = (in_qty != 32'd0) && (in_qty <= cfg_max_qty + 32'd1);
`else
    wire qty_ok = (in_qty != 32'd0) && (in_qty <= cfg_max_qty);
`endif
`ifdef BUG_BAND_LOW_ONLY
    wire price_ok = (in_price >= cfg_price_lo);
`else
    wire price_ok = (in_price >= cfg_price_lo) && (in_price <= cfg_price_hi);
`endif
`ifdef BUG_CREDIT_STRICT
    wire credit_ok = (total < {1'b0, cfg_credit});                // rejects an order that fills the line exactly
`else
    wire credit_ok = (total <= {1'b0, cfg_credit});
`endif

    always @(posedge clk) begin
        if (rst) begin
            out_valid  <= 1'b0;
            out_accept <= 1'b0;
            out_reason <= 2'd0;
            used       <= 64'd0;
        end else begin
            out_valid  <= in_valid;
            out_accept <= in_valid && qty_ok && price_ok && credit_ok;
            out_reason <= !qty_ok ? 2'd1 : !price_ok ? 2'd2 : !credit_ok ? 2'd3 : 2'd0;
`ifdef BUG_NO_ADD
            // the running total is never updated
`else
            if (in_valid && qty_ok && price_ok && credit_ok)
                used <= total[63:0];
`endif
        end
    end
endmodule
