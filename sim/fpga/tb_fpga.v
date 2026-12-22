// Runs one program on proofchip_icebreaker, using only the board pins, and
// checks the UART text and the LEDs. The same file tests the RTL, the
// synthesised netlist and the routed netlist. Use sim/fpga/run-gatesim.sh.
//
//   +prog=NAME       fib, sort, primes, or the hardware tests bus, trap
//                    and done
//   +corrupt=N       optional: make expected character N wrong (0 = first), to
//                    show that the check can fail
//
// For the RTL, compile with -DRTL_IMAGE="file": the netlists already contain
// their program. Prints FPGA PASS only if every check holds.
//
// The expected text was worked out independently of the programs; see
// docs/fpga.md section 8.2.
`timescale 1ns/1ps

module tb_fpga;
    localparam real    HALF_CLK_NS = 41.6667;     // 12 MHz
    localparam real    BIT_NS      = 8680.6;      // nominal 115200 baud
    localparam real    TIMEOUT_NS  = 100.0e6;     // per run of the program
    localparam integer MAX_TEXT    = 256;         // characters

    reg        clk = 0, btn_n = 1;
    wire       tx, ledg_n, ledr_n;
    wire [4:0] led;

`ifdef RTL_IMAGE
    proofchip_icebreaker #(.IMAGE(`RTL_IMAGE)) dut (
`else
    proofchip_icebreaker dut (
`endif
        .CLK(clk), .BTN_N(btn_n), .TX(tx), .LEDG_N(ledg_n), .LEDR_N(ledr_n),
        .LED1(led[0]), .LED2(led[1]), .LED3(led[2]), .LED4(led[3]), .LED5(led[4]));

    always #(HALF_CLK_NS) clk = ~clk;

    integer errors = 0, corrupt = -1, i;

    // ------------------------------------------------------------------
    // Expected results
    // ------------------------------------------------------------------
    reg [8*16-1:0]       prog;
    reg [8*MAX_TEXT-1:0] want;                    // right-aligned string
    integer              want_len;
    reg                  want_fault;
    reg [4:0]            want_led;

    localparam [15:0] CRLF = 16'h0d0a;

    task set_expected;
        begin
            want_fault = 0;
            want_led   = 5'b00000;
            case (prog)
                "fib":    want = {"fib a0=359945", CRLF};
                "sort":   want = {"sort swaps=32", CRLF,
                                  "sort out=1 3 7 14 19 25 33 42 56 61 88 99", CRLF};
                "primes": want = {"primes count=25", CRLF,
                                  "primes out=2 3 5 7 11 13 17 19 23 29 31 37 41 ",
                                  "43 47 53 59 61 67 71 73 79 83 89 97", CRLF};
                "bus": begin
                    want = {">bus errors=0", CRLF};
                    want_fault = 1; want_led = 5'b01101;
                end
                "trap": begin
                    want = {"trap next", CRLF};
                    want_fault = 1;
                end
                "done":   want = {"done set, still running", CRLF};
                default: begin
                    $display("FPGA FAIL: unknown +prog=%0s", prog);
                    $finish;
                end
            endcase
            want_len = 0;
            for (i = 0; i < MAX_TEXT; i = i + 1)
                if (want[8*i +: 8] != 8'd0) want_len = i + 1;
            if (corrupt >= 0) begin
                $display("note: expected character %0d is deliberately wrong", corrupt);
                if (corrupt >= want_len) begin
                    $display("FPGA FAIL: +corrupt must be below %0d", want_len);
                    $finish;
                end
                want[8*(want_len-1-corrupt)] = !want[8*(want_len-1-corrupt)];
            end
        end
    endtask

    // ------------------------------------------------------------------
    // UART receiver, timed from the nominal baud rate, not from the clock
    // ------------------------------------------------------------------
    reg       armed = 0;                          // set once reset is active
    reg [7:0] text [0:MAX_TEXT-1];
    reg [7:0] ch;
    integer   len = 0, b;
    real      first_start;                        // first start bit of this run

    initial begin
        wait (armed);
        forever begin
            @(negedge tx);
            if (len == 0) first_start = $realtime;
            #(BIT_NS / 2) if (tx !== 1'b0) begin
                errors = errors + 1; $display("FAIL false start bit at %0t", $time);
            end
            for (b = 0; b < 8; b = b + 1) #(BIT_NS) ch[b] = tx;
            #(BIT_NS) if (tx !== 1'b1 || (^ch) === 1'bx) begin
                errors = errors + 1; $display("FAIL framing at %0t", $time);
            end
            if (len < MAX_TEXT) text[len] = ch;
            len = len + 1;
        end
    end

    // The outputs must never be undefined, and the red LED must stay off unless
    // the test expects a fault. Sampled away from the clock edge, because a
    // netlist without delays can glitch in zero time.
    reg output_error = 0;
    always @(negedge clk) if (armed && !output_error) begin
        if ((^{tx, ledg_n, ledr_n, led}) === 1'bx) begin
            output_error = 1; $display("FAIL undefined output at %0t", $time);
        end
        if (!want_fault && ledr_n !== 1'b1) begin
            output_error = 1; $display("FAIL fault LED on at %0t", $time);
        end
    end

    // ------------------------------------------------------------------
    // One run: wait for the program to end, then compare
    // ------------------------------------------------------------------
    real    start;
    integer bad;
    real    power_on_delay, button_delay;         // reset released to first bit

    task check_run;
        input integer number;
        begin
            start = $realtime;
            // A faulting test ends when its text is complete.
            while ((want_fault ? (len < want_len || ledr_n !== 1'b0)
                               : (ledg_n !== 1'b0)) &&
                   $realtime - start < TIMEOUT_NS) @(negedge clk);
            if ($realtime - start >= TIMEOUT_NS) begin
                errors = errors + 1; $display("FAIL run %0d: timeout", number);
            end
            #(30 * BIT_NS);                       // room for an extra byte

            bad = 0;
            for (i = 0; i < want_len || i < len; i = i + 1)
                if (bad == 0 && (i >= len || i >= want_len ||
                                 text[i] !== want[8*(want_len-1-i) +: 8])) begin
                    bad = 1;
                    $display("FAIL run %0d: text differs at character %0d (got %0d, want %0d characters)",
                             number, i, len, want_len);
                end
            errors = errors + bad;
            if (ledr_n !== !want_fault || ledg_n !== want_fault) begin
                errors = errors + 1;
                $display("FAIL run %0d: LEDG_N=%b LEDR_N=%b", number, ledg_n, ledr_n);
            end
            if (led !== want_led) begin
                errors = errors + 1;
                $display("FAIL run %0d: LED5..LED1=%b, want %b", number, led, want_led);
            end
            $display("run %0d: %0d characters, %0.2f ms", number, len,
                     ($realtime - start) / 1.0e6);
            for (i = 0; i < len && i < MAX_TEXT; i = i + 1)
                if (text[i] != 8'h0d) $write("%c", text[i]);
        end
    endtask

    initial begin
        if (!$value$plusargs("prog=%s", prog)) begin
            $display("FPGA FAIL: +prog is required"); $finish;
        end
        if (!$value$plusargs("corrupt=%d", corrupt)) corrupt = -1;
        set_expected;

        repeat (4) @(negedge clk);
        armed = 1;
        check_run(1);
        power_on_delay = first_start;             // the clock starts at time 0

        // Press the button, off the clock edge. The program must start again
        // and print the same text, although the RAM is not reloaded.
        #(HALF_CLK_NS / 3) btn_n = 0;
        #(20 * BIT_NS);
        if (ledg_n !== 1'b1 || ledr_n !== 1'b1 || led !== 5'b00000 || tx !== 1'b1) begin
            errors = errors + 1; $display("FAIL outputs are not idle during reset");
        end
        len   = 0;
        btn_n = 1;
        button_delay = $realtime;
        check_run(2);
        button_delay = first_start - button_delay;

        // Both runs execute the same program, so the difference is the power-on
        // reset: 256 cycles, less the few cycles of the button synchroniser.
        if (power_on_delay - button_delay < 250 * 2 * HALF_CLK_NS ||
            power_on_delay - button_delay > 260 * 2 * HALF_CLK_NS) begin
            errors = errors + 1;
            $display("FAIL power-on reset: %0.1f cycles longer than a button reset, want about 254",
                     (power_on_delay - button_delay) / (2 * HALF_CLK_NS));
        end

        if (errors == 0 && !output_error) $display("FPGA PASS");
        else $display("FPGA FAIL");
        $finish;
    end
endmodule
