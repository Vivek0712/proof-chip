// Runs the programs written by gen.py on proofchip_core and prints the final state
// (docs/m4.md, section 8). It compares nothing: run.sh compares the outputs.
//   +vectors=FILE  +count=N  +out=FILE  +seed=N (for the random stalls)
//
// Each input line is n, pc, x1..x31, mem[0..255]; each output line is pc, x1..x31, mem[0..255].
// Compile with -DRISCV_FORMAL: retired instructions are counted on RVFI.
`timescale 1ns/1ps

module tb_xcheck;
    localparam integer MEM_WORDS  = 256;
    localparam integer MAX_CYCLES = 5000;     // for one program of at most 32 instructions

    reg         clk = 0, rst = 1;
    reg         ir = 0, dr = 0;
    wire        iv, dv, halted, r_valid, r_trap;
    wire [31:0] ia, da, dwd;
    wire [3:0]  dwm;
    reg  [31:0] mem [0:MEM_WORDS-1];

    // Read data is junk unless the transfer happens now.
    wire [31:0] ird = (iv && ir && ia < 4*MEM_WORDS) ? mem[ia[9:2]] : 32'hdeadbeef;
    wire [31:0] drd = (dv && dr && da < 4*MEM_WORDS) ? mem[da[9:2]] : 32'hdeadbeef;

    proofchip_core dut (
        .clk(clk), .rst(rst),
        .imem_valid(iv), .imem_ready(ir), .imem_addr(ia), .imem_rdata(ird),
        .dmem_valid(dv), .dmem_ready(dr), .dmem_addr(da), .dmem_wmask(dwm),
        .dmem_wdata(dwd), .dmem_rdata(drd), .halted(halted),
        .rvfi_valid(r_valid), .rvfi_trap(r_trap),
        .rvfi_order(), .rvfi_insn(), .rvfi_halt(), .rvfi_intr(), .rvfi_mode(), .rvfi_ixl(),
        .rvfi_rs1_addr(), .rvfi_rs2_addr(), .rvfi_rs1_rdata(), .rvfi_rs2_rdata(),
        .rvfi_rd_addr(), .rvfi_rd_wdata(), .rvfi_pc_rdata(), .rvfi_pc_wdata(), .rvfi_mem_addr(),
        .rvfi_mem_rmask(), .rvfi_mem_wmask(), .rvfi_mem_rdata(), .rvfi_mem_wdata());

    always #5 clk = ~clk;

    integer count, seed, fin, fout, got, p, i, b;
    integer n = 0, fetched = 0, retired = 0, cycles = 0, errors = 0;
    reg [31:0] pc0, w, x0 [1:31];
    reg [8*512-1:0] vectors, out;

    // Both ports stall at random. After n fetches the instruction port stays closed.
    // A fetch completes at the rising edge, so `fetched` is up to date here.
    always @(negedge clk) begin
        ir = ($random(seed) & 1) && fetched < n;
        dr = $random(seed);
    end

    always @(posedge clk) if (!rst) begin
        cycles = cycles + 1;
        if (iv && ir) begin
            fetched = fetched + 1;
            if (!(ia < 4*MEM_WORDS) || ia[1:0] !== 2'b00) begin
                errors = errors + 1;
                $display("ERROR program %0d: fetch at %h", p, ia);
            end
        end
        if (dv && dr) begin
            if (!(da < 4*MEM_WORDS)) begin
                errors = errors + 1;
                $display("ERROR program %0d: data access at %h", p, da);
            end else
                for (b = 0; b < 4; b = b + 1)
                    if (dwm[b]) mem[da[9:2]][8*b +: 8] <= dwd[8*b +: 8];
        end
        if (r_valid) begin
            retired = retired + 1;
            if (r_trap !== 1'b0) begin
                errors = errors + 1;
                $display("ERROR program %0d: trap at instruction %0d", p, retired - 1);
            end
        end
    end

    initial begin
        seed = 1;
        if (!$value$plusargs("vectors=%s", vectors) || !$value$plusargs("count=%d", count) ||
            !$value$plusargs("out=%s", out)) begin
            $display("XCHECK CORE FAIL: +vectors, +count and +out are required");
            $finish;
        end
        if ($value$plusargs("seed=%d", seed)) ;
        fin  = $fopen(vectors, "r");
        fout = $fopen(out, "w");
        if (fin == 0 || fout == 0) begin
            $display("XCHECK CORE FAIL: cannot open a file");
            $finish;
        end

        for (p = 0; p < count; p = p + 1) begin
            // Load everything while the core is in reset.
            @(negedge clk);
            rst = 1;
            got = $fscanf(fin, "%h", n);
            got = got + $fscanf(fin, "%h", pc0);
            for (i = 1; i < 32; i = i + 1) begin
                got = got + $fscanf(fin, "%h", w); x0[i] = w;
            end
            for (i = 0; i < MEM_WORDS; i = i + 1) begin
                got = got + $fscanf(fin, "%h", w); mem[i] = w;
            end
            if (got != 33 + MEM_WORDS) begin
                $display("XCHECK CORE FAIL: program %0d is incomplete", p);
                $finish;
            end
            repeat (2) @(negedge clk);

            // Neither pc_q nor regs is written again until the first instruction retires.
            fetched = 0; retired = 0; cycles = 0;
            ir = 0;
            rst = 0;
            dut.pc_q = pc0;
            for (i = 1; i < 32; i = i + 1) dut.regs[i] = x0[i];

            while (retired < n && !halted && cycles < MAX_CYCLES) @(negedge clk);
            // A few more cycles: the core must stay at the next fetch.
            repeat (3) @(negedge clk);
            if (retired != n || fetched != n || halted !== 1'b0 || iv !== 1'b1) begin
                errors = errors + 1;
                $display("ERROR program %0d: %0d of %0d retired, %0d fetched, halted=%b",
                         p, retired, n, fetched, halted);
            end

            $fwrite(fout, "%h", dut.pc_q);
            for (i = 1; i < 32; i = i + 1)        $fwrite(fout, " %h", dut.regs[i]);
            for (i = 0; i < MEM_WORDS; i = i + 1) $fwrite(fout, " %h", mem[i]);
            $fwrite(fout, "\n");
        end
        $fclose(fout);
        if (errors == 0) $display("XCHECK CORE DONE: %0d programs", count);
        else             $display("XCHECK CORE FAIL: %0d errors", errors);
        $finish;
    end
endmodule
