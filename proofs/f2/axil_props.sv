// Checks of rtl/f2/f2_axil_slave.v (docs/f2.md, section 8.1). Run by run-axil.sh.
// Uses only the slave's ports, never its internal registers.
//
// ASSUMPTIONS
//   A1  rst is high at the first clock edge. After that rst is free: it may return at any time.
//   A2  The master keeps AWVALID, WVALID and ARVALID, and their payload, until READY (AXI rule).
// Everything else is free in every cycle: BREADY, RREADY, h_rdata, all addresses and data,
// and the order and spacing of AW, W and AR.
//
// "Accepted" below means VALID && READY at a clock edge with rst low.

`default_nettype none

module axil_props #(
    parameter MAX_ACCEPT = 2,    // cycle limits for the bounded-response checks
    parameter MAX_WRITE  = 5,    // tight: 4 fails
    parameter MAX_READ   = 8     // tight: 7 fails
) (
    input wire        clk,
    input wire        rst,
    input wire        s_axil_awvalid,
    input wire [31:0] s_axil_awaddr,
    input wire        s_axil_wvalid,
    input wire [31:0] s_axil_wdata,
    input wire [3:0]  s_axil_wstrb,
    input wire        s_axil_bready,
    input wire        s_axil_arvalid,
    input wire [31:0] s_axil_araddr,
    input wire        s_axil_rready,
    input wire [31:0] h_rdata
);
    wire        s_axil_awready, s_axil_wready, s_axil_bvalid, s_axil_arready, s_axil_rvalid;
    wire [1:0]  s_axil_bresp, s_axil_rresp;
    wire [31:0] s_axil_rdata;
    wire        h_valid, h_write;
    wire [25:0] h_addr;
    wire [31:0] h_wdata;
    wire [3:0]  h_wstrb;

    f2_axil_slave dut (.*);

    wire aw_hs = s_axil_awvalid && s_axil_awready;
    wire w_hs  = s_axil_wvalid  && s_axil_wready;
    wire b_hs  = s_axil_bvalid  && s_axil_bready;
    wire ar_hs = s_axil_arvalid && s_axil_arready;
    wire r_hs  = s_axil_rvalid  && s_axil_rready;
    wire wpulse = h_valid && h_write;
    wire rpulse = h_valid && !h_write;

    // ---- Model: what has been accepted and not yet finished ----
    reg        started = 0;             // one clock edge with rst high has passed
    reg        aw_q, w_q, b_q;          // AW held, W held, write pulsed but B not accepted
    reg        ar_q, rd1_q, rd2_q, r_q; // AR held, 1 and 2 cycles after the read pulse, data taken
    reg [31:0] aw_a, w_d, ar_a, r_d;
    reg [3:0]  w_s;
    reg [7:0]  t_aw, t_w, t_ar, t_wr, t_rd;

    wire write_open = (aw_q || s_axil_awvalid) && (w_q || s_axil_wvalid) || b_q;
    wire read_busy  = ar_q || rd1_q || rd2_q || r_q;

    // Timers stop while the master holds back the response of the same direction.
    // They do NOT stop for the other direction, so one cannot block the other.
    wire b_stall = s_axil_bvalid && !s_axil_bready;
    wire r_stall = s_axil_rvalid && !s_axil_rready;

    always @(posedge clk) begin
        started <= 1;
        if (rst) begin
            {aw_q, w_q, b_q, ar_q, rd1_q, rd2_q, r_q} <= 0;
            {t_aw, t_w, t_ar, t_wr, t_rd} <= 0;
        end else begin
            if (wpulse) begin aw_q <= 0; w_q <= 0; b_q <= 1; end
            else if (b_hs) b_q <= 0;
            if (aw_hs) begin aw_q <= 1; aw_a <= s_axil_awaddr; end
            if (w_hs)  begin w_q <= 1; w_d <= s_axil_wdata; w_s <= s_axil_wstrb; end

            if (rpulse) ar_q <= 0;
            if (ar_hs) begin ar_q <= 1; ar_a <= s_axil_araddr; end
            rd1_q <= rpulse;
            rd2_q <= rd1_q;
            if (r_hs) r_q <= 0;
            if (rd2_q) begin r_q <= 1; r_d <= h_rdata; end

            if (!s_axil_awvalid || aw_hs || aw_q) t_aw <= 0; else if (!b_stall) t_aw <= t_aw + 1;
            if (!s_axil_wvalid  || w_hs  || w_q)  t_w  <= 0; else if (!b_stall) t_w  <= t_w + 1;
            if (!s_axil_arvalid || ar_hs)         t_ar <= 0; else if (!r_stall) t_ar <= t_ar + 1;
            if (!write_open || b_hs)         t_wr <= 0; else if (!b_stall) t_wr <= t_wr + 1;
            if (!(read_busy || s_axil_arvalid) || r_hs) t_rd <= 0; else if (!r_stall) t_rd <= t_rd + 1;
        end
    end

    // ---- Assumptions ----
    always @* if (!started) assume (rst);
    always @(posedge clk) if (started && !rst && !$past(rst)) begin
        if ($past(s_axil_awvalid && !s_axil_awready)) assume (s_axil_awvalid && s_axil_awaddr == $past(s_axil_awaddr));
        if ($past(s_axil_wvalid && !s_axil_wready))
            assume (s_axil_wvalid && s_axil_wdata == $past(s_axil_wdata) && s_axil_wstrb == $past(s_axil_wstrb));
        if ($past(s_axil_arvalid && !s_axil_arready)) assume (s_axil_arvalid && s_axil_araddr == $past(s_axil_araddr));
    end

    // ---- Assertions ----
    always @(posedge clk) if (started) begin
        if ($past(rst)) p_reset: assert (!s_axil_bvalid && !s_axil_rvalid && !h_valid);

        if (!rst) begin
            // Writes: each accepted AW + W pair gives one pulse, then one B.
            if (aw_hs)  p_aw_room:  assert (!aw_q || wpulse);
            if (w_hs)   p_w_room:   assert (!w_q || wpulse);
            if (wpulse) p_w_pulse:  assert (aw_q && w_q && (!b_q || b_hs));
            if (wpulse) p_w_addr:   assert (h_addr == aw_a[25:0]);
            if (wpulse) p_w_data:   assert (h_wdata == w_d && h_wstrb == w_s);
            if (s_axil_bvalid) p_b_cause: assert (b_q);
            if (s_axil_bvalid) p_b_okay:  assert (s_axil_bresp == 2'b00);

            // Reads: each accepted AR gives one pulse, then one R with that read's data.
            if (ar_hs)  p_ar_room:  assert (!read_busy || r_hs);
            if (rpulse) p_r_pulse:  assert (ar_q);
            if (rpulse) p_r_addr:   assert (h_addr == ar_a[25:0]);
            if (s_axil_rvalid) p_r_cause: assert (r_q);
            if (s_axil_rvalid) p_r_data:  assert (s_axil_rdata == r_d);
            if (s_axil_rvalid) p_r_okay:  assert (s_axil_rresp == 2'b00);

            // Responses are stable until accepted.
            if (!$past(rst)) begin
                if ($past(s_axil_bvalid && !s_axil_bready))
                    p_b_stable: assert (s_axil_bvalid && s_axil_bresp == $past(s_axil_bresp));
                if ($past(s_axil_rvalid && !s_axil_rready))
                    p_r_stable: assert (s_axil_rvalid && s_axil_rdata == $past(s_axil_rdata) && s_axil_rresp == $past(s_axil_rresp));
            end

            // Bounded response: no deadlock and no starvation.
            p_t_accept: assert (t_aw < MAX_ACCEPT && t_w < MAX_ACCEPT);
            p_t_write:  assert (t_wr < MAX_WRITE);
            p_t_read:   assert (t_rd < MAX_READ && t_ar < MAX_READ);
        end
    end

    // ---- Covers: the cases of docs/f2.md, section 10.1 item 5, each up to its response ----
    reg c_awfirst, c_wfirst, c_both, c_bstall, c_rstall, c_rw;
    reg [1:0] n_b, n_r;
    always @(posedge clk) if (rst) begin
        {c_awfirst, c_wfirst, c_both, c_bstall, c_rstall, c_rw, n_b, n_r} <= 0;
    end else begin
        if (aw_hs && !w_hs && !w_q) c_awfirst <= 1;
        if (w_hs && !aw_hs && !aw_q) c_wfirst <= 1;
        if (aw_hs && w_hs) c_both <= 1;
        if (b_stall) c_bstall <= 1;
        if (r_stall) c_rstall <= 1;
        if (aw_hs && w_hs && ar_hs) c_rw <= 1;
        if (b_hs && n_b != 3) n_b <= n_b + 1;
        if (r_hs && n_r != 3) n_r <= n_r + 1;
    end
    always @(posedge clk) if (started && !rst) begin
        c_aw_before_w:   cover (c_awfirst && b_hs && n_b == 0);
        c_w_before_aw:   cover (c_wfirst && b_hs && n_b == 0);
        c_aw_with_w:     cover (c_both && b_hs && n_b == 0);
        c_b_delayed:     cover (c_bstall && b_hs);
        c_r_delayed:     cover (c_rstall && r_hs && s_axil_rdata == 32'h12345678);
        c_read_write:    cover (c_rw && n_b == 1 && n_r == 1);
        c_half_write_rd: cover (aw_q && !w_q && r_hs && n_b == 0);
        c_two_each:      cover (n_b == 2 && n_r == 2);
    end
endmodule
