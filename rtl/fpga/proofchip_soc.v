// proofchip_soc: proofchip_core with 8 KiB of RAM, a UART transmitter, an LED
// register and a done/fault indication.
//
//   0x0000_0000 - 0x0000_1FFF   RAM (code and data)
//   0x1000_0000   UART_DATA     W    send bits [7:0]; dropped while busy
//   0x1000_0004   UART_STATUS   R    bit 0 = tx_busy
//   0x1000_0008   LEDS          R/W  bits [4:0]
//   0x1000_000C   DONE          R/W  bit 0; set by writing 1
//   anything else               reads 0, ignores writes, sets bus_err
//
// See docs/fpga.md sections 4 to 7. Verilog-2005.

`default_nettype none

module proofchip_soc #(
    parameter         IMAGE        = "",   // $readmemh file, 2048 words
    parameter integer UART_DIVIDER = 104   // 12 MHz / 115200 baud
) (
    input  wire       clk,
    input  wire       rst,                 // synchronous, active high
    output wire       uart_txd,
    output wire [4:0] leds,
    output wire       done,                // program finished normally
    output wire       fault                // trap before DONE, or a bus error
);
    // ------------------------------------------------------------------
    // Core
    // ------------------------------------------------------------------
    wire        imem_valid, imem_ready;
    wire [31:0] imem_addr;
    wire        dmem_valid, dmem_ready;
    wire [31:0] dmem_addr, dmem_wdata;
    wire [3:0]  dmem_wmask;
    wire [31:0] rdata;                     // shared by both ports
    wire        halted;

    proofchip_core core (
        .clk        (clk),
        .rst        (rst),
        .imem_valid (imem_valid),
        .imem_ready (imem_ready),
        .imem_addr  (imem_addr),
        .imem_rdata (rdata),
        .dmem_valid (dmem_valid),
        .dmem_ready (dmem_ready),
        .dmem_addr  (dmem_addr),
        .dmem_wmask (dmem_wmask),
        .dmem_wdata (dmem_wdata),
        .dmem_rdata (rdata),
        .halted     (halted)
    );

    // ------------------------------------------------------------------
    // Bus: the core never requests a fetch and data in the same cycle, so the
    // two ports share one memory port. Every access takes two cycles: `start`
    // in the first, `ack` in the second. Side effects happen only on `start`,
    // otherwise a store would happen twice.
    // ------------------------------------------------------------------
    reg         ack;
    wire        req   = imem_valid || dmem_valid;
    wire        start = req && !ack;
    wire [31:0] addr  = imem_valid ? imem_addr : dmem_addr;
    wire [3:0]  wmask = dmem_valid ? dmem_wmask : 4'b0000;

    always @(posedge clk) begin
        if (rst) ack <= 1'b0;
        else     ack <= start;
    end

    assign imem_ready = ack && imem_valid;
    assign dmem_ready = ack && dmem_valid;

    // Full address decode, so nothing aliases. Code cannot run from I/O.
    wire sel_ram = (addr[31:13] == 19'd0);
    wire sel_io  = dmem_valid && (addr[31:4] == 28'h1000000);

    // ------------------------------------------------------------------
    // RAM
    // ------------------------------------------------------------------
    wire [31:0] ram_rdata;

    soc_ram #(.IMAGE(IMAGE)) ram (
        .clk   (clk),
        .en    (start && sel_ram),
        .wmask (wmask),
        .addr  (addr[12:2]),
        .wdata (dmem_wdata),
        .rdata (ram_rdata)
    );

    // ------------------------------------------------------------------
    // I/O registers: every field lives in byte lane 0
    // ------------------------------------------------------------------
    localparam [1:0] UART_DATA   = 2'd0;
    localparam [1:0] UART_STATUS = 2'd1;
    localparam [1:0] LEDS        = 2'd2;
    localparam [1:0] DONE        = 2'd3;

    wire [1:0] io_reg   = addr[3:2];
    wire       io_write = start && sel_io && wmask[0];

    wire       tx_busy;
    reg  [4:0] leds_q;
    reg        done_q;
    reg        bus_err;                    // sticky

    uart_tx #(.DIVIDER(UART_DIVIDER)) uart (
        .clk   (clk),
        .rst   (rst),
        .write (io_write && (io_reg == UART_DATA)),
        .data  (dmem_wdata[7:0]),
        .busy  (tx_busy),
        .tx    (uart_txd)
    );

    always @(posedge clk) begin
        if (rst) begin
            leds_q  <= 5'd0;
            done_q  <= 1'b0;
            bus_err <= 1'b0;
        end else begin
            if (io_write && (io_reg == LEDS))
                leds_q <= dmem_wdata[4:0];
            if (io_write && (io_reg == DONE) && dmem_wdata[0])
                done_q <= 1'b1;
            if (start && !sel_ram && !sel_io)
                bus_err <= 1'b1;
        end
    end

    // ------------------------------------------------------------------
    // Read data, registered to line up with the RAM output
    // ------------------------------------------------------------------
    reg       rsel_ram;
    reg [4:0] io_rdata;                    // no register is wider than 5 bits

    always @(posedge clk) begin
        rsel_ram <= sel_ram;
        io_rdata <= 5'd0;
        if (sel_io) begin
            case (io_reg)
                UART_STATUS: io_rdata <= {4'd0, tx_busy};
                LEDS:        io_rdata <= leds_q;
                DONE:        io_rdata <= {4'd0, done_q};
                default:     io_rdata <= 5'd0;
            endcase
        end
    end

    assign rdata = rsel_ram ? ram_rdata : {27'd0, io_rdata};

    // ------------------------------------------------------------------
    // Outputs
    // ------------------------------------------------------------------
    assign leds  = leds_q;
    assign done  = halted && done_q && !bus_err;
    assign fault = bus_err || (halted && !done_q);
endmodule

`default_nettype wire
