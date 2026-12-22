// soc_ram: 2048 x 32-bit single-port memory with byte enables (8 KiB).
//
// Reads are registered, so this maps to 16 iCE40 block RAMs. Contents come from
// IMAGE, a $readmemh file with one 32-bit word per line. Reset does not restore
// them. `rdata` holds its value in a write cycle; nothing may depend on it then.
//
// See docs/fpga.md sections 5 and 8.3. Verilog-2005.

`default_nettype none

module soc_ram #(
    parameter IMAGE = ""
) (
    input  wire        clk,
    input  wire        en,
    input  wire [3:0]  wmask,            // 0 = read
    input  wire [10:0] addr,             // word address
    input  wire [31:0] wdata,
    output reg  [31:0] rdata
);
    reg [31:0] mem [0:2047];

    initial $readmemh(IMAGE, mem);

    always @(posedge clk) begin
        if (en) begin
            if (wmask[0]) mem[addr][7:0]   <= wdata[7:0];
            if (wmask[1]) mem[addr][15:8]  <= wdata[15:8];
            if (wmask[2]) mem[addr][23:16] <= wdata[23:16];
            if (wmask[3]) mem[addr][31:24] <= wdata[31:24];
        end
        if (en && (wmask == 4'b0000))
            rdata <= mem[addr];
    end
endmodule

`default_nettype wire
