// Simulates proofchip_rvcc_tn4k on one batch until the sequencer finishes and
// prints "RVCC TB code C images I" (C = FAIL code, 0 = PASS; I = images run).
// +rom=FILE +tab=FILE; N_IMAGES with -P. LED unit 2^6 so the lamp test is short.
`timescale 1ns/1ps
module tb_rvcc;
    reg clk = 0;
    always #5 clk = ~clk;
    wire led, tx, lp, lf, lr;
    proofchip_rvcc_tn4k #(.ROM(`ROM), .N_IMAGES(`N), .UNIT_LOG2(6), .MAX_CYCLES(200000))
        dut (.CLK(clk), .KEY1_N(1'b1), .LED(led), .UART_TX(tx), .LED_PASS(lp), .LED_FAIL(lf), .LED_RUN(lr));
    integer t;
    initial begin
        for (t = 0; t < 20000000 && dut.finished !== 1; t = t + 1) @(posedge clk);
        repeat (4) @(posedge clk);
        $display("RVCC TB code %0d images %0d pass_led %0d fail_led %0d", dut.code, dut.idx + 1, lp, lf);
        $finish;
    end
endmodule
