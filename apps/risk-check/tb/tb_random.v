// Random test: 10,000 orders with typical sizes (price 1 to 100,000 ticks, quantity
// 1 to 10,000 shares) against a reference model kept in 64-bit arithmetic, under the
// desk configuration used in ../formal/spec.sv (DESK). Prints PASS or the first mismatch.
`timescale 1ns/1ps
module tb_random;
    reg clk = 0, rst = 1, in_valid = 0;
    reg [31:0] in_price = 0, in_qty = 0;
    wire out_valid, out_accept; wire [1:0] out_reason; wire [63:0] used;
    localparam [31:0] MAXQ = 32'd1000000, LO = 32'd1, HI = 32'd100000;
    localparam [63:0] CREDIT = 64'd10000000000;
    risk_check dut (.clk(clk), .rst(rst), .in_valid(in_valid), .in_price(in_price), .in_qty(in_qty),
        .cfg_max_qty(MAXQ), .cfg_price_lo(LO), .cfg_price_hi(HI), .cfg_credit(CREDIT),
        .out_valid(out_valid), .out_accept(out_accept), .out_reason(out_reason), .used(used));
    always #5 clk = ~clk;

    reg [63:0] ref_used; reg ref_accept; reg [63:0] notional;
    integer i, seed, fails, accepts;
    initial begin
        seed = 20261224; fails = 0; accepts = 0; ref_used = 0;
        @(posedge clk); @(posedge clk); rst = 0;
        for (i = 0; i < 10000 && fails == 0; i = i + 1) begin
            in_price = 1 + ({$random(seed)} % 100000);
            in_qty   = 1 + ({$random(seed)} % 10000);
            in_valid = 1;
            notional = {32'd0, in_price} * {32'd0, in_qty};
            ref_accept = (in_qty >= 1 && in_qty <= MAXQ && in_price >= LO && in_price <= HI
                          && ref_used + notional <= CREDIT);
            @(posedge clk); #1;
            if (ref_accept) ref_used = ref_used + notional;
            if (out_accept !== ref_accept) begin
                fails = fails + 1;
                $display("MISMATCH at order %0d: price %0d qty %0d, model %0d, design %0d", i, in_price, in_qty, ref_accept, out_accept);
            end
            if (out_accept) accepts = accepts + 1;
        end
        if (fails == 0) $display("PASS: 10000 random orders, %0d accepted, design matches the model", accepts);
        $finish;
    end
endmodule
