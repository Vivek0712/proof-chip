// Runs the suite firmware on proofchip_tangnano4k, using only the board pins
// (CLK, KEY1_N in; LED, UART_TX, LED_PASS, LED_FAIL, LED_RUN out), and checks
// the UART text, the LED pattern of docs/gowin.md section 6 and the three
// external LEDs of docs/bench.md (steady, active high). The same file tests the RTL, the
// synthesised netlist and the routed netlist. Use sim/gowin/run-gatesim.sh.
//
//   +variant=NAME   suite (all pass), break2 (sort reported as failed) or trap
//                   (illegal instruction after the summary: fault)
//   +unit=N         UNIT_LOG2 of the design under test (the LED time unit is
//                   2^N cycles); must match the netlist
//   +frames=N       FAIL: number of blink frames to check (default 2)
//   +hold=N         PASS: the LED must stay steady lit for N units (default 16)
//   +corrupt=N      make expected character N wrong (0 = first): negative test
//   +want_code=N    expect LED code N instead of the variant's own (negative test)
//
// For the RTL, compile with -DRTL_IMAGE="file" -DRTL_UNIT=N: the netlists
// already contain their image and unit. Prints GOWIN PASS only if every check
// holds. The expected text is this file's own copy of docs/fpga.md section 8.2;
// it is not read from the firmware or from sim/gowin/expected.h.
`timescale 1ns/1ps

module tb_gowin;
    localparam real    HALF_CLK_NS = 18.5185;     // 27 MHz
    localparam real    BIT_NS      = 8680.6;      // nominal 115200 baud
    localparam real    TIMEOUT_NS  = 100.0e6;     // text of one run
    localparam integer MAX_TEXT    = 512;
    localparam integer MAX_EDGES   = 2048;        // more is a failure
    localparam integer TOL         = 4;           // cycles of slack per edge

    reg  clk = 0, key1_n = 1;
    wire led, tx, led_pass, led_fail, led_run;

`ifdef RTL_IMAGE
    proofchip_tangnano4k #(.IMAGE(`RTL_IMAGE), .UNIT_LOG2(`RTL_UNIT)) dut (
`else
    proofchip_tangnano4k dut (
`endif
        .CLK(clk), .KEY1_N(key1_n), .LED(led), .UART_TX(tx),
        .LED_PASS(led_pass), .LED_FAIL(led_fail), .LED_RUN(led_run));

    always #(HALF_CLK_NS) clk = ~clk;

    // Cycle counter: all LED times are in clock cycles.
    integer cycle = 0;
    always @(posedge clk) cycle = cycle + 1;

    integer errors = 0, corrupt = -1, unit = -1, frames = 2, hold = 16, i, k;
    reg [8*16-1:0] variant;

    // ------------------------------------------------------------------
    // Expected results
    // ------------------------------------------------------------------
    reg [8*MAX_TEXT-1:0] want;                    // right-aligned string
    integer              want_len, want_code;
    localparam [15:0] CRLF = 16'h0d0a;
    localparam [8*256-1:0] PROGRAMS = {
        "fib a0=359945", CRLF,
        "sort swaps=32", CRLF,
        "sort out=1 3 7 14 19 25 33 42 56 61 88 99", CRLF,
        "primes count=25", CRLF,
        "primes out=2 3 5 7 11 13 17 19 23 29 31 37 41 ",
        "43 47 53 59 61 67 71 73 79 83 89 97", CRLF};

    task set_expected;
        begin
            case (variant)
                "suite":  begin want = {PROGRAMS, "suite PASS", CRLF};      want_code = 0; end
                "break2": begin want = {PROGRAMS, "suite FAIL sort", CRLF}; want_code = 2; end
                "trap":   begin want = {PROGRAMS, "suite PASS", CRLF};      want_code = 4; end
                default: begin
                    $display("GOWIN FAIL: unknown +variant=%0s", variant);
                    $finish;
                end
            endcase
            if ($value$plusargs("want_code=%d", k)) want_code = k;
            want_len = 0;
            for (i = 0; i < MAX_TEXT; i = i + 1)
                if (want[8*i +: 8] != 8'd0) want_len = i + 1;
            if (corrupt >= 0) begin
                $display("note: expected character %0d is deliberately wrong", corrupt);
                if (corrupt >= want_len) begin
                    $display("GOWIN FAIL: +corrupt must be below %0d", want_len);
                    $finish;
                end
                want[8*(want_len-1-corrupt)] = !want[8*(want_len-1-corrupt)];
            end
        end
    endtask

    // ------------------------------------------------------------------
    // UART receiver, timed from the nominal baud rate, not from the clock
    // ------------------------------------------------------------------
    reg       armed = 0;
    reg [7:0] text [0:MAX_TEXT-1];
    reg [7:0] ch;
    integer   len = 0, b;
    real      last_stop = 0;

    initial begin
        wait (armed);
        forever begin
            @(negedge tx);
            #(BIT_NS / 2) if (tx !== 1'b0) begin
                errors = errors + 1; $display("FAIL false start bit at %0t", $time);
            end
            for (b = 0; b < 8; b = b + 1) #(BIT_NS) ch[b] = tx;
            #(BIT_NS) if (tx !== 1'b1 || (^ch) === 1'bx) begin
                errors = errors + 1; $display("FAIL framing at %0t", $time);
            end
            if (len < MAX_TEXT) text[len] = ch;
            len = len + 1;
            last_stop = $realtime;
        end
    end

    // ------------------------------------------------------------------
    // LED edge recorder: lit is the logical state (LED_ACTIVE_LOW = 1, the
    // default the build uses). Edges are recorded in cycles.
    // ------------------------------------------------------------------
    wire    lit = !led;
    integer n_edges = 0;
    integer edge_at [0:MAX_EDGES-1];
    reg     edge_to [0:MAX_EDGES-1];              // new lit value
    reg     lit_q;
    reg     output_error = 0;

    always @(negedge clk) if (armed) begin
        if ((^{led, tx, led_pass, led_fail, led_run}) === 1'bx) begin
            if (!output_error) $display("FAIL undefined output at %0t", $time);
            output_error = 1;
        end else if (lit !== lit_q) begin
            if (n_edges < MAX_EDGES) begin
                edge_at[n_edges] = cycle; edge_to[n_edges] = lit;
            end else if (n_edges == MAX_EDGES) begin
                errors = errors + 1; $display("FAIL LED: more than %0d edges", MAX_EDGES);
            end
            n_edges = n_edges + 1;
        end
        lit_q = lit;
    end

    // ------------------------------------------------------------------
    // External LEDs (docs/bench.md): yellow LED_RUN from reset until done or
    // fault, then green LED_PASS (code 0) or red LED_FAIL (code 1..7 or fault),
    // steady. Edges are counted per run; green and red are never on together.
    // ------------------------------------------------------------------
    integer ext_rise [0:2], ext_fall [0:2];       // 0 pass, 1 fail, 2 run
    reg [2:0] ext_q;
    reg       ext_both = 0, ext_seen_start = 0;
    integer   b2, b3;
    wire [2:0] ext = {led_run, led_fail, led_pass};

    task ext_clear;
        for (b3 = 0; b3 < 3; b3 = b3 + 1) begin ext_rise[b3] = 0; ext_fall[b3] = 0; end
    endtask

    always @(negedge clk) if (armed && (^ext) !== 1'bx) begin
        for (b2 = 0; b2 < 3; b2 = b2 + 1)
            if (ext[b2] !== ext_q[b2]) begin
                if (ext[b2]) ext_rise[b2] = ext_rise[b2] + 1;
                else         ext_fall[b2] = ext_fall[b2] + 1;
            end
        if (led_pass && led_fail && !ext_both) begin
            ext_both = 1;
            errors = errors + 1; $display("FAIL EXT: green and red both on at %0t", $time);
        end
        ext_q = ext;
    end
    // While the program runs (first start bit of the text): only yellow.
    always @(negedge tx) if (armed && !ext_seen_start) begin
        ext_seen_start = 1;
        if (ext !== 3'b100) begin
            errors = errors + 1;
            $display("FAIL EXT: at the first character run/fail/pass = %b, want 100", ext);
        end
    end

    // After the run: yellow off once, exactly one of green/red on once, no other edge.
    task check_ext;
        input integer number;
        reg [2:0] want_ext;
        begin
            want_ext = (want_code == 0) ? 3'b001 : 3'b010;
            if (ext !== want_ext ||
                ext_fall[2] != 1 || ext_rise[2] != 0 ||
                ext_rise[0] != want_ext[0] || ext_fall[0] != 0 ||
                ext_rise[1] != want_ext[1] || ext_fall[1] != 0) begin
                errors = errors + 1;
                $display("FAIL EXT run %0d: run/fail/pass = %b, want %b; edges run -%0d +%0d, fail +%0d -%0d, pass +%0d -%0d",
                         number, ext, want_ext, ext_fall[2], ext_rise[2], ext_rise[1], ext_fall[1],
                         ext_rise[0], ext_fall[0]);
            end else
                $display("EXT run %0d: yellow during the run, then %0s steady",
                         number, want_ext[0] ? "green (PASS)" : "red (FAIL)");
        end
    endtask

    // expect_edge(INDEX, CYCLE, VALUE): edge INDEX goes to VALUE at CYCLE +- TOL
    task expect_edge;
        input integer idx, at;
        input         val;
        begin
            if (idx >= n_edges) begin
                errors = errors + 1;
                $display("FAIL LED: edge %0d missing (want lit=%0d at cycle %0d)", idx, val, at);
            end else if (edge_to[idx] !== val || edge_at[idx] < at - TOL || edge_at[idx] > at + TOL) begin
                errors = errors + 1;
                $display("FAIL LED: edge %0d is lit=%0d at cycle %0d, want lit=%0d at %0d",
                         idx, edge_to[idx], edge_at[idx], val, at);
            end
        end
    endtask

    // ------------------------------------------------------------------
    // One run, from a reset that ends at about cycle r0
    // ------------------------------------------------------------------
    real    start;
    integer bad, T, r0, e0, s0, nf, f, j, wait_to;
    integer ti, len_checked = 0;

    task check_text;
        input integer number;
        begin
            start = $realtime;
            // The text is complete when the line is idle for 30 bit times
            // after at least want_len characters, or at the timeout.
            while (!(len >= want_len && $realtime - last_stop > 30 * BIT_NS) &&
                   $realtime - start < TIMEOUT_NS) #(BIT_NS);
            if ($realtime - start >= TIMEOUT_NS) begin
                errors = errors + 1; $display("FAIL run %0d: text timeout", number);
            end
            bad = 0;
            for (ti = 0; ti < want_len || ti < len; ti = ti + 1)
                if (bad == 0 && (ti >= len || ti >= want_len ||
                                 text[ti] !== want[8*(want_len-1-ti) +: 8])) begin
                    bad = 1;
                    $display("FAIL run %0d: text differs at character %0d (got %0d, want %0d characters)",
                             number, ti, len, want_len);
                end
            errors = errors + bad;
            len_checked = len;
            $display("run %0d: %0d characters by %0.2f ms after reset", number, len,
                     ($realtime - start) / 1.0e6);
            for (ti = 0; ti < len && ti < MAX_TEXT; ti = ti + 1)
                if (text[ti] != 8'h0d) $write("%c", text[ti]);
        end
    endtask

    // No byte may arrive after the text was checked (called at the end of a run).
    task check_no_extra;
        input integer number;
        if (len != len_checked) begin
            errors = errors + 1;
            $display("FAIL run %0d: %0d extra characters after the text", number, len - len_checked);
        end
    endtask

    // LED pattern after a reset released at about cycle r0:
    //   lamp test: lit 4T, then dark 4T (ends at s0);
    //   running:   toggles every T/2 (rise at s0 + T/2, fall at s0 + T, ...)
    //              until done or fault; each such edge must be on that grid;
    //   PASS:      lit, then no edge for `hold` units;
    //   FAIL n:    frames of n x (lit T, dark T), then dark 6T.
    integer g, s1, s2, m, flick;

    function on_grid;                             // edge idx is a running toggle
        input integer idx;
        integer d, q;
        begin
            d = edge_at[idx] - s0;
            q = (d + T / 4) / (T / 2);
            on_grid = d > T / 4 && d - q * (T / 2) >= -TOL && d - q * (T / 2) <= TOL &&
                      edge_to[idx] == (q % 2);
        end
    endfunction

    task check_led;
        input integer number;
        begin
            // The lamp test ends 4T after the reset; find that edge first.
            wait_to = r0 + 4 * T + 400;
            while (cycle < wait_to) @(posedge clk);
            if (n_edges < 1 || edge_to[0] !== 1'b0 ||
                edge_at[0] < r0 + 4 * T || edge_at[0] > r0 + 4 * T + 300) begin
                errors = errors + 1;
                $display("FAIL LED run %0d: lamp test does not end 4T after reset (edges %0d, first at %0d, reset at %0d)",
                         number, n_edges, n_edges ? edge_at[0] : -1, r0);
            end
            e0 = edge_at[0];
            s0 = e0 + 4 * T;                      // end of the dark half
            if (want_code == 0) begin
                // Wait until the last edge is `hold` units old (or time out).
                while (!(cycle > s0 && n_edges >= 2 && cycle >= edge_at[n_edges - 1] + hold * T) &&
                       cycle < s0 + (hold + 64) * T + 4000000) @(posedge clk);
                flick = 0;
                for (i = 1; i < n_edges - 1; i = i + 1)
                    if (on_grid(i)) flick = flick + 1;
                    else begin
                        errors = errors + 1;
                        $display("FAIL LED run %0d: edge %0d (lit=%0d at %0d) is not a running toggle",
                                 number, i, edge_to[i], edge_at[i]);
                    end
                if (n_edges < 2 || edge_to[n_edges - 1] !== 1'b1 || edge_at[n_edges - 1] < s0 - TOL ||
                    cycle < edge_at[n_edges - 1] + hold * T) begin
                    errors = errors + 1;
                    $display("FAIL LED run %0d: no steady lit for %0d units after the lamp test (%0d edges)",
                             number, hold, n_edges);
                end else
                    $display("LED run %0d: lamp test, %0d running toggles, then steady lit for %0d units (PASS)",
                             number, flick, hold);
            end else begin
                nf = 2 * want_code + 6;               // units per frame
                // The second frame starts with the first rise after a dark gap of 6T or more.
                g = 0;
                while (g == 0 && cycle < s0 + 64 * T + 4000000) begin
                    @(posedge clk);
                    for (i = 2; i < n_edges && g == 0; i = i + 1)
                        if (edge_to[i] == 1'b1 && edge_to[i - 1] == 1'b0 &&
                            edge_at[i] - edge_at[i - 1] >= 6 * T - TOL) g = i;
                end
                if (g == 0) begin
                    errors = errors + 1;
                    $display("FAIL LED run %0d: no blink frame found (%0d edges)", number, n_edges);
                end else begin
                    s2 = edge_at[g];
                    s1 = s2 - nf * T;
                    wait_to = s2 + frames * nf * T - T / 2;
                    while (cycle < wait_to) @(posedge clk);
                    // Frames 2 .. frames+1, edge by edge, and nothing else.
                    k = g;
                    for (f = 0; f < frames; f = f + 1)
                        for (j = 0; j < want_code; j = j + 1) begin
                            expect_edge(k,     s2 + (f * nf + 2 * j) * T,     1'b1);
                            expect_edge(k + 1, s2 + (f * nf + 2 * j + 1) * T, 1'b0);
                            k = k + 2;
                        end
                    if (n_edges != k) begin
                        errors = errors + 1;
                        $display("FAIL LED run %0d: %0d edges, want %0d", number, n_edges, k);
                    end
                    // Frame 1, which may start while a running toggle has the LED
                    // lit, and the running toggles before it.
                    if (s1 < s0 - TOL) begin
                        errors = errors + 1;
                        $display("FAIL LED run %0d: first frame starts before the lamp test ends", number);
                    end
                    flick = 0; j = 0;
                    for (i = 1; i < g; i = i + 1) begin
                        if (edge_at[i] < s1 - TOL) begin
                            if (on_grid(i)) flick = flick + 1;
                            else begin
                                errors = errors + 1;
                                $display("FAIL LED run %0d: edge %0d (lit=%0d at %0d) is not a running toggle",
                                         number, i, edge_to[i], edge_at[i]);
                            end
                        end else begin
                            // slot m of frame 1: even slots start lit, odd slots dark
                            m = (edge_at[i] - s1 + T / 2) / T;
                            if (edge_at[i] - s1 - m * T < -TOL || edge_at[i] - s1 - m * T > TOL ||
                                edge_to[i] != !(m % 2) || m > 2 * want_code - 1) begin
                                errors = errors + 1;
                                $display("FAIL LED run %0d: edge %0d (lit=%0d at %0d) is not in frame 1 (start %0d)",
                                         number, i, edge_to[i], edge_at[i], s1);
                            end else j = j + 1;
                        end
                    end
                    if (j < 2 * want_code - 1) begin
                        errors = errors + 1;
                        $display("FAIL LED run %0d: frame 1 has %0d edges, want at least %0d",
                                 number, j, 2 * want_code - 1);
                    end
                    $display("LED run %0d: lamp test, %0d running toggles, then 1+%0d frames of %0d pulses (code %0d)",
                             number, flick, frames, want_code, want_code);
                end
            end
        end
    endtask

    // +text_only: for a long LED unit (the shipped UNIT_LOG2 = 22) only the start
    // of the lamp test fits in the run: the LED must be lit with no edge until the
    // text is complete. The full pattern of that netlist is checked by Verilator.
    reg text_only = 0;
    task check_lamp_lit;
        input integer number;
        if (n_edges != 0 || lit !== 1'b1 || cycle > r0 + 4 * T) begin
            errors = errors + 1;
            $display("FAIL LED run %0d: not steady lit during the lamp test (%0d edges, lit=%b)",
                     number, n_edges, lit);
        end else
            $display("LED run %0d: lit for the whole text (start of the lamp test)", number);
    endtask

    initial begin
        if (!$value$plusargs("variant=%s", variant)) begin
            $display("GOWIN FAIL: +variant is required"); $finish;
        end
        if (!$value$plusargs("unit=%d", unit)) begin
            $display("GOWIN FAIL: +unit is required"); $finish;
        end
        if (!$value$plusargs("corrupt=%d", corrupt)) corrupt = -1;
        if (!$value$plusargs("frames=%d", frames)) frames = 2;
        if (!$value$plusargs("hold=%d", hold)) hold = 16;
        text_only = $test$plusargs("text_only");
        T = 1 << unit;
        set_expected;

        // Power-on: the reset lasts 256 cycles plus the registered reset.
        repeat (4) @(negedge clk);
        lit_q = lit;
        ext_q = ext;
        ext_clear;
        if (ext !== 3'b100) begin
            errors = errors + 1; $display("FAIL EXT in power-on reset: run/fail/pass = %b, want 100", ext);
        end
        armed = 1;
        r0 = 257;
        fork
            check_text(1);
            if (!text_only) check_led(1);
        join
        check_no_extra(1);
        if (text_only) check_lamp_lit(1);
        check_ext(1);

        // Press KEY1, off the clock edge. The program must start again and
        // print the same text, although the RAM is not reloaded; the LED
        // shows the lamp test again.
        #(HALF_CLK_NS / 3) key1_n = 0;
        repeat (100) @(negedge clk);
        if (lit !== 1'b1 || tx !== 1'b1) begin
            errors = errors + 1; $display("FAIL outputs during reset: lit=%b tx=%b, want 1 1", lit, tx);
        end
        if (ext !== 3'b100) begin
            errors = errors + 1; $display("FAIL EXT during reset: run/fail/pass = %b, want 100", ext);
        end
        len = 0; len_checked = 0; n_edges = 0;
        ext_clear; ext_seen_start = 0;
        #(HALF_CLK_NS / 3) key1_n = 1;
        r0 = cycle + 3;                           // 2-flip-flop synchroniser + rst
        fork
            check_text(2);
            if (!text_only) check_led(2);
        join
        check_no_extra(2);
        if (text_only) check_lamp_lit(2);
        check_ext(2);

        if (errors == 0 && !output_error) $display("GOWIN PASS");
        else $display("GOWIN FAIL");
        $finish;
    end
endmodule
