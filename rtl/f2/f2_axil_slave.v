// f2_axil_slave: AXI4-Lite slave in front of a simple host bus.
//
// Host bus: h_valid is a registered one-cycle request pulse; h_write, h_addr,
// h_wdata and h_wstrb are valid with it. For a read with its pulse in cycle t,
// h_rdata is sampled at the end of cycle t+2. The bus never stalls. Pulses for
// a write and a read may be in consecutive cycles.
//
// At most one write and one read are outstanding. AW and W may arrive in any
// order. If a complete write and a read both wait, the write goes first.
// All responses are OKAY. Every output is a register or a constant.
//
// See docs/f2.md section 8.1. Verilog-2005.

`default_nettype none

module f2_axil_slave (
    input  wire        clk,
    input  wire        rst,            // synchronous, active high

    input  wire [31:0] s_axil_awaddr,
    input  wire        s_axil_awvalid,
    output reg         s_axil_awready,

    input  wire [31:0] s_axil_wdata,
    input  wire [3:0]  s_axil_wstrb,
    input  wire        s_axil_wvalid,
    output reg         s_axil_wready,

    output wire [1:0]  s_axil_bresp,
    output reg         s_axil_bvalid,
    input  wire        s_axil_bready,

    input  wire [31:0] s_axil_araddr,
    input  wire        s_axil_arvalid,
    output reg         s_axil_arready,

    output reg  [31:0] s_axil_rdata,
    output wire [1:0]  s_axil_rresp,
    output reg         s_axil_rvalid,
    input  wire        s_axil_rready,

    output reg         h_valid,
    output reg         h_write,
    output reg  [25:0] h_addr,
    output reg  [31:0] h_wdata,
    output reg  [3:0]  h_wstrb,
    input  wire [31:0] h_rdata
);

    assign s_axil_bresp = 2'b00;
    assign s_axil_rresp = 2'b00;

    wire aw_hs = s_axil_awvalid && s_axil_awready;
    wire w_hs  = s_axil_wvalid  && s_axil_wready;
    wire b_hs  = s_axil_bvalid  && s_axil_bready;
    wire ar_hs = s_axil_arvalid && s_axil_arready;
    wire r_hs  = s_axil_rvalid  && s_axil_rready;

    // A request stays held from its handshake until its response is accepted.
    reg         aw_held, w_held, ar_held;
    reg         w_issued, r_issued;    // its h_valid pulse has been launched
    reg         rd_t1, rd_t2;          // cycles t+1 and t+2 of a read
    reg  [25:0] awaddr_q, araddr_q;
    reg  [31:0] wdata_q;
    reg  [3:0]  wstrb_q;

    wire aw_held_n = aw_hs || (aw_held && !b_hs);
    wire w_held_n  = w_hs  || (w_held  && !b_hs);
    wire ar_held_n = ar_hs || (ar_held && !r_hs);

    wire issue_w = aw_held && w_held && !w_issued;
    wire issue_r = ar_held && !r_issued && !issue_w;

    always @(posedge clk) begin
        if (rst) begin
            // ready is low in reset: a request accepted now would be lost
            s_axil_awready <= 1'b0;
            s_axil_wready  <= 1'b0;
            s_axil_arready <= 1'b0;
            s_axil_bvalid  <= 1'b0;
            s_axil_rvalid  <= 1'b0;
            aw_held        <= 1'b0;
            w_held         <= 1'b0;
            ar_held        <= 1'b0;
            w_issued       <= 1'b0;
            r_issued       <= 1'b0;
            rd_t1          <= 1'b0;
            rd_t2          <= 1'b0;
            h_valid        <= 1'b0;
            h_write        <= 1'b0;
        end else begin
            aw_held        <= aw_held_n;
            w_held         <= w_held_n;
            ar_held        <= ar_held_n;
            s_axil_awready <= !aw_held_n;
            s_axil_wready  <= !w_held_n;
            s_axil_arready <= !ar_held_n;

            w_issued <= (w_issued || issue_w) && !b_hs;
            r_issued <= (r_issued || issue_r) && !r_hs;

            h_valid <= issue_w || issue_r;
            h_write <= issue_w;

            rd_t1 <= h_valid && !h_write;
            rd_t2 <= rd_t1;

            if (h_valid && h_write)
                s_axil_bvalid <= 1'b1;
            else if (b_hs)
                s_axil_bvalid <= 1'b0;

            if (rd_t2)
                s_axil_rvalid <= 1'b1;
            else if (r_hs)
                s_axil_rvalid <= 1'b0;
        end
    end

    // Payload registers. Reset only so that no output is X after reset.
    always @(posedge clk) begin
        if (rst) begin
            awaddr_q     <= 26'd0;
            araddr_q     <= 26'd0;
            wdata_q      <= 32'd0;
            wstrb_q      <= 4'd0;
            h_addr       <= 26'd0;
            h_wdata      <= 32'd0;
            h_wstrb      <= 4'd0;
            s_axil_rdata <= 32'd0;
        end else begin
            if (aw_hs)
                awaddr_q <= s_axil_awaddr[25:0];
            if (w_hs) begin
                wdata_q <= s_axil_wdata;
                wstrb_q <= s_axil_wstrb;
            end
            if (ar_hs)
                araddr_q <= s_axil_araddr[25:0];

            h_addr  <= issue_w ? awaddr_q : araddr_q;
            h_wdata <= wdata_q;
            h_wstrb <= wstrb_q;

            if (rd_t2)
                s_axil_rdata <= h_rdata;
        end
    end

    // BAR0 is 64 MiB, so the upper address bits carry no information.
    wire unused = &{1'b0, s_axil_awaddr[31:26], s_axil_araddr[31:26]};

endmodule

`default_nettype wire
