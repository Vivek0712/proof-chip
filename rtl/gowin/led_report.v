// led_report: shows the result of the suite firmware on the one user LED of
// the Tang Nano 4K. See docs/gowin.md section 6.
//
// T = 2^UNIT_LOG2 clock cycles (155 ms at 27 MHz for the default 22).
//
//   Lamp test   after every reset: lit 4T, then dark 4T
//   Running     until done or fault: toggles every T/2
//   PASS        done and code 0: steady lit
//   FAIL n      done and code n (1 to 7), or fault (n = 4): n pulses
//               (lit T, dark T), then dark 6T, repeated
//
// The result is latched when it is first seen after the lamp test, so the
// blink code cannot change while it is shown. "Lit" is the logical state;
// LED_ACTIVE_LOW sets the pin polarity. The pin is driven from a flip-flop,
// so it has no glitches. Verilog-2005.

`default_nettype none

module led_report #(
    parameter integer UNIT_LOG2      = 22,
    parameter         LED_ACTIVE_LOW = 1
) (
    input  wire       clk,
    input  wire       rst,               // synchronous, active high
    input  wire       done,
    input  wire       fault,
    input  wire [2:0] code,              // LEDS[2:0] of the SoC
    output wire       led                // pin level
);
    localparam [1:0] LAMP = 2'd0;
    localparam [1:0] RUN  = 2'd1;
    localparam [1:0] SHOW = 2'd2;

    reg [1:0]           phase;
    reg [UNIT_LOG2-1:0] sub;             // cycles within one T
    reg [4:0]           slot;            // T units within the phase or frame
    reg [2:0]           n;               // pulses to show; 0 = PASS
    reg                 lit;

    wire       unit_end = &sub;
    wire [4:0] frame    = {1'b0, n, 1'b0} + 5'd6;   // 2n + 6 slots

    always @(posedge clk) begin
        if (rst) begin
            phase <= LAMP;
            sub   <= {UNIT_LOG2{1'b0}};
            slot  <= 5'd0;
            n     <= 3'd0;
            lit   <= 1'b1;
        end else begin
            sub <= sub + 1'b1;
            case (phase)
                LAMP: begin
                    if (unit_end) begin
                        slot <= slot + 5'd1;
                        if (slot == 5'd7) begin
                            phase <= RUN;
                            slot  <= 5'd0;
                        end
                    end
                    lit <= (slot < 5'd4);
                end
                RUN: begin
                    if (done || fault) begin
                        phase <= SHOW;
                        sub   <= {UNIT_LOG2{1'b0}};
                        slot  <= 5'd0;
                        n     <= fault ? 3'd4 : code;
                        lit   <= 1'b1;   // PASS, or the first pulse
                    end else begin
                        lit <= sub[UNIT_LOG2-1];
                    end
                end
                default: begin           // SHOW
                    if (unit_end)
                        slot <= (slot == frame - 5'd1) ? 5'd0 : slot + 5'd1;
                    lit <= (n == 3'd0) ||
                           ((slot < {1'b0, n, 1'b0}) && !slot[0]);
                end
            endcase
        end
    end

    assign led = LED_ACTIVE_LOW ? !lit : lit;
endmodule

`default_nettype wire
