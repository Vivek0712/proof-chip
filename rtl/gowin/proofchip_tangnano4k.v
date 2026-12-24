// proofchip_tangnano4k: top level for the Sipeed Tang Nano 4K
// (Gowin GW1NSR-LV4CQN48PC6/I5, 27 MHz oscillator).
//
// proofchip_soc from rtl/fpga/ is used unchanged. This file adds the power-on
// reset, the KEY1 synchroniser and the LED report (led_report.v). Pins are in
// tangnano4k.cst. See docs/gowin.md sections 1, 2, 5 and 6. Verilog-2005.

`default_nettype none

module proofchip_tangnano4k #(
    parameter         IMAGE          = "",   // $readmemh file, set by the build
    parameter integer UART_DIVIDER   = 234,  // 27 MHz / 234 = 115,385 baud
    parameter integer UNIT_LOG2      = 22,   // LED time unit, 2^22 cycles
    parameter         LED_ACTIVE_LOW = 1     // polarity not confirmed (F3)
) (
    input  wire CLK,                     // 27 MHz, pin 45
    input  wire KEY1_N,                  // reset key, low when pressed, pin 14
    output wire LED,                     // result, pin 10
    output wire UART_TX,                 // 8N1 to an external adapter, pin 47
    // External LEDs on the header, active high, each through 330 ohm to GND
    // (docs/bench.md). Steady levels, no blink code.
    output reg  LED_PASS = 1'b0,         // green: done and code 0, pin 39
    output reg  LED_FAIL = 1'b0,         // red: done and code 1..7, or fault, pin 40
    output reg  LED_RUN  = 1'b1          // yellow: from reset until done or fault, pin 41
);
    // Hold reset for 256 cycles after configuration, as on the iCEBreaker:
    // block RAM is not relied on straight away. These flip-flops rely on
    // their initial values, which the bitstream sets.
    reg [8:0] por_count = 9'd0;
    wire      por_done  = por_count[8];

    always @(posedge CLK)
        if (!por_done) por_count <= por_count + 9'd1;

    // KEY1_N is asynchronous. The synchroniser starts in the pressed state.
    reg [1:0] key_n_sync = 2'b00;

    always @(posedge CLK)
        key_n_sync <= {key_n_sync[0], KEY1_N};

    reg rst = 1'b1;

    always @(posedge CLK)
        rst <= !por_done || !key_n_sync[1];

    wire       done, fault;
    wire [4:0] leds;

    proofchip_soc #(
        .IMAGE        (IMAGE),
        .UART_DIVIDER (UART_DIVIDER)
    ) soc (
        .clk      (CLK),
        .rst      (rst),
        .uart_txd (UART_TX),
        .leds     (leds),
        .done     (done),
        .fault    (fault)
    );

    led_report #(
        .UNIT_LOG2      (UNIT_LOG2),
        .LED_ACTIVE_LOW (LED_ACTIVE_LOW)
    ) report (
        .clk   (CLK),
        .rst   (rst),
        .done  (done),
        .fault (fault),
        .code  (leds[2:0]),
        .led   (LED)
    );

    // External LEDs. done and fault are levels that stay set until reset and
    // never both hold (proofchip_soc). The code is leds[2:0], as for the
    // on-board LED. Registered, so the pins have no glitches.
    always @(posedge CLK) begin
        LED_RUN  <= rst || !(done || fault);
        LED_PASS <= !rst && done && (leds[2:0] == 3'd0);
        LED_FAIL <= !rst && (fault || (done && (leds[2:0] != 3'd0)));
    end
endmodule

`default_nettype wire
