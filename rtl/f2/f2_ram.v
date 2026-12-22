// f2_ram: 64 KiB true dual-port RAM, 16384 x 32 bits, byte enables,
// registered reads. Each port returns the old word when it writes. If one port
// writes a word that the other port reads in the same cycle, the read data is
// undefined in hardware.
//
// Two plain always blocks write the array (always_ff would forbid that).
// See docs/f2.md section 8.2. Verilog-2005.

`default_nettype none

module f2_ram (
    input  wire        clk,

    input  wire        a_en,
    input  wire [3:0]  a_we,
    input  wire [13:0] a_addr,       // word address
    input  wire [31:0] a_wdata,
    output reg  [31:0] a_rdata,

    input  wire        b_en,
    input  wire [3:0]  b_we,
    input  wire [13:0] b_addr,
    input  wire [31:0] b_wdata,
    output reg  [31:0] b_rdata
);

    (* ram_style = "block" *) reg [31:0] mem [0:16383];

    integer k;
    initial begin
        for (k = 0; k < 16384; k = k + 1)
            mem[k] = 32'd0;
        a_rdata = 32'd0;
        b_rdata = 32'd0;
    end

    always @(posedge clk) begin
        if (a_en) begin
            if (a_we[0]) mem[a_addr][7:0]   <= a_wdata[7:0];
            if (a_we[1]) mem[a_addr][15:8]  <= a_wdata[15:8];
            if (a_we[2]) mem[a_addr][23:16] <= a_wdata[23:16];
            if (a_we[3]) mem[a_addr][31:24] <= a_wdata[31:24];
            a_rdata <= mem[a_addr];
        end
    end

    always @(posedge clk) begin
        if (b_en) begin
            if (b_we[0]) mem[b_addr][7:0]   <= b_wdata[7:0];
            if (b_we[1]) mem[b_addr][15:8]  <= b_wdata[15:8];
            if (b_we[2]) mem[b_addr][23:16] <= b_wdata[23:16];
            if (b_we[3]) mem[b_addr][31:24] <= b_wdata[31:24];
            b_rdata <= mem[b_addr];
        end
    end

endmodule

`default_nettype wire
