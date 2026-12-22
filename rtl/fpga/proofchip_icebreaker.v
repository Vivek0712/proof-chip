// proofchip_icebreaker: top level for the iCEBreaker board (iCE40 UP5K, SG48).
//
// Adds the power-on reset, the button synchroniser and the LED polarity to
// proofchip_soc. Pins are in icebreaker.pcf. See docs/fpga.md sections 6 and 9.
// Verilog-2005.

`default_nettype none

module proofchip_icebreaker #(
    parameter IMAGE = "build/fpga/fib.hex"
) (
    input  wire CLK,                     // 12 MHz
    input  wire BTN_N,                   // reset button, low when pressed
    output wire TX,
    output wire LEDG_N,                  // low = program finished
    output wire LEDR_N,                  // low = fault
    output wire LED1,
    output wire LED2,
    output wire LED3,
    output wire LED4,
    output wire LED5
);
    // Hold reset for 256 cycles after configuration: UP5K block RAM is not
    // reliably readable straight away. These flip-flops rely on their initial
    // values, which the bitstream sets.
    reg [8:0] por_count = 9'd0;
    wire      por_done  = por_count[8];

    always @(posedge CLK)
        if (!por_done) por_count <= por_count + 9'd1;

    // BTN_N is asynchronous. The synchroniser starts in the pressed state.
    reg [1:0] btn_n_sync = 2'b00;

    always @(posedge CLK)
        btn_n_sync <= {btn_n_sync[0], BTN_N};

    reg rst = 1'b1;

    always @(posedge CLK)
        rst <= !por_done || !btn_n_sync[1];

    wire done, fault;

    proofchip_soc #(.IMAGE(IMAGE)) soc (
        .clk      (CLK),
        .rst      (rst),
        .uart_txd (TX),
        .leds     ({LED5, LED4, LED3, LED2, LED1}),
        .done     (done),
        .fault    (fault)
    );

    assign LEDG_N = !done;
    assign LEDR_N = !fault;
endmodule

`default_nettype wire
