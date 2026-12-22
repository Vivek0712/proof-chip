// uart_tx: 8N1 UART transmitter, least significant bit first, idle high.
//
// A byte is accepted when `write` is high and `busy` is low. A write while
// busy is dropped. `busy` is high from the write until the end of the stop bit,
// so one byte takes exactly 10 * DIVIDER cycles.
//
// See docs/fpga.md section 7. Verilog-2005.

`default_nettype none

module uart_tx #(
    parameter integer DIVIDER = 104      // clock cycles per bit, 2 to 256
) (
    input  wire       clk,
    input  wire       rst,               // synchronous, active high
    input  wire       write,
    input  wire [7:0] data,
    output wire       busy,
    output wire       tx
);
    localparam integer LAST_TICK = DIVIDER - 1;

    reg [9:0] shift;                     // stop bit, data[7:0], start bit
    reg [3:0] bits_left;                 // 0 = idle
    reg [7:0] tick;                      // position within the current bit

    assign busy = (bits_left != 4'd0);
    assign tx   = shift[0];

    always @(posedge clk) begin
        if (rst) begin
            shift     <= 10'h3ff;
            bits_left <= 4'd0;
            tick      <= 8'd0;
        end else if (!busy) begin
            tick <= 8'd0;
            if (write) begin
                shift     <= {1'b1, data, 1'b0};
                bits_left <= 4'd10;
            end
        end else if (tick == LAST_TICK[7:0]) begin
            tick      <= 8'd0;
            shift     <= {1'b1, shift[9:1]};   // refill with the idle level
            bits_left <= bits_left - 4'd1;
        end else begin
            tick <= tick + 8'd1;
        end
    end
endmodule

`default_nettype wire
