// Reads vectors (4 inputs, 4 claimed outputs). For each one, prints
//   A S R0 R1 R2 R3
// A: ascending(claimed). S: the same counts in input and claim. Both use sort4_spec.svh.
// R0..R3: what proofchip_core leaves at 0x110..0x11c when it runs sort4 on the input.
// The Rattle program prints the same line from the AnTT side.
// Plusargs: +rom=FILE +vectors=FILE +out=FILE
`timescale 1ns/1ns
`default_nettype none

module tb_vectors;
`include "sort4_spec.svh"

    reg clk = 0;
    reg rst = 1;
    always #5 clk = ~clk;

    reg [31:0] mem [0:127];
    wire        iv, dv, halted;
    wire [31:0] ia, da, dw;
    wire [3:0]  wm;
    proofchip_core core (
        .clk(clk), .rst(rst),
        .imem_valid(iv), .imem_ready(1'b1), .imem_addr(ia), .imem_rdata(mem[ia[8:2]]),
        .dmem_valid(dv), .dmem_ready(1'b1), .dmem_addr(da), .dmem_wmask(wm),
        .dmem_wdata(dw), .dmem_rdata(mem[da[8:2]]), .halted(halted));
    always @(posedge clk) if (dv && wm == 4'hf) mem[da[8:2]] <= dw;

    reg [31:0] w [0:7];
    reg [8*256-1:0] rom_file, vec_file, out_file;
    reg same;
    integer fi, fo, k, n, cycles;

    initial begin
        if (!$value$plusargs("rom=%s", rom_file) || !$value$plusargs("vectors=%s", vec_file)
            || !$value$plusargs("out=%s", out_file)) $fatal(1, "missing plusarg");
        for (k = 0; k < 128; k = k + 1) mem[k] = 0;
        $readmemh(rom_file, mem, 0, 38);
        fi = $fopen(vec_file, "r");
        fo = $fopen(out_file, "w");
        if (fi == 0 || fo == 0) $fatal(1, "cannot open a file");
        n = 0;
        while ($fscanf(fi, "%h %h %h %h %h %h %h %h\n",
                       w[0], w[1], w[2], w[3], w[4], w[5], w[6], w[7]) == 8) begin
            // A value that is in neither list has count 0 on both sides, so these 8 are enough.
            same = 1;
            for (k = 0; k < 8; k = k + 1)
                if (count(w[k], w[0], w[1], w[2], w[3]) != count(w[k], w[4], w[5], w[6], w[7])) same = 0;

            @(negedge clk) rst = 1;
            for (k = 0; k < 4; k = k + 1) begin
                mem[64 + k] = w[k];
                mem[68 + k] = 32'hxxxxxxxx;
            end
            @(negedge clk) rst = 0;
            cycles = 0;
            #1;
            while (!halted) begin
                @(negedge clk);
                cycles = cycles + 1;
                if (cycles > 78) $fatal(1, "vector %0d: not halted after 78 cycles", n);
            end
            $fdisplay(fo, "%0d %0d %h %h %h %h", ascending(w[4], w[5], w[6], w[7]), same,
                      mem[68], mem[69], mem[70], mem[71]);
            n = n + 1;
        end
        if (!$feof(fi)) $fatal(1, "vector %0d: syntax error", n);
        $display("%0d vectors", n);
        $finish;
    end
endmodule

`default_nettype wire
