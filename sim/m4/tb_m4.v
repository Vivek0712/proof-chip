// Runs images written by rvcc on proofchip_core (docs/m4.md, section 6).
//   +list=FILE   one line for each image: PATH A0 HALT_PC RETIRED
//   +seed=N      for the random stalls
// Prints "M4 TB PASS" only if every check of every image passed.
//
// Compile with -DRISCV_FORMAL: retired instructions are counted on RVFI.
`timescale 1ns/1ps

module tb_m4;
    localparam integer MEM_WORDS  = 16384;           // 64 KiB, as on F2
    localparam integer MAX_CYCLES = 200000;
    localparam [31:0]  EBREAK     = 32'h00100073;
    localparam [31:0]  DONE       = 32'h1000000C, RESULT = 32'h10000010;

    reg         clk = 0, rst = 1, ir = 0, dr = 0;
    wire        iv, dv, halted, r_valid, r_trap;
    wire [31:0] ia, da, dwd, r_insn, r_pc;
    wire [3:0]  dwm;
    reg  [31:0] mem [0:MEM_WORDS-1], init [0:MEM_WORDS-1];

    // Read data is junk unless the transfer happens now.
    wire [31:0] ird = (iv && ir && ia < 4*MEM_WORDS) ? mem[ia[15:2]] : 32'hdeadbeef;
    wire [31:0] drd = (dv && dr && da < 4*MEM_WORDS) ? mem[da[15:2]] : 32'hdeadbeef;

    proofchip_core dut (
        .clk(clk), .rst(rst),
        .imem_valid(iv), .imem_ready(ir), .imem_addr(ia), .imem_rdata(ird),
        .dmem_valid(dv), .dmem_ready(dr), .dmem_addr(da), .dmem_wmask(dwm),
        .dmem_wdata(dwd), .dmem_rdata(drd), .halted(halted),
        .rvfi_valid(r_valid), .rvfi_insn(r_insn), .rvfi_trap(r_trap), .rvfi_pc_rdata(r_pc),
        .rvfi_order(), .rvfi_halt(), .rvfi_intr(), .rvfi_mode(), .rvfi_ixl(),
        .rvfi_rs1_addr(), .rvfi_rs2_addr(), .rvfi_rs1_rdata(), .rvfi_rs2_rdata(),
        .rvfi_rd_addr(), .rvfi_rd_wdata(), .rvfi_pc_wdata(), .rvfi_mem_addr(),
        .rvfi_mem_rmask(), .rvfi_mem_wmask(), .rvfi_mem_rdata(), .rvfi_mem_wdata());

    always #5 clk = ~clk;

    integer seed, list, fd, i, b;
    integer images = 0, checks = 0, errors = 0, cycles = 0, retired = 0, dones = 0, results = 0;
    reg [8*512-1:0] list_name, path;
    reg [31:0] want_a0, want_pc, w, done, result, last_pc, last_insn;
    integer    want_retired;
    reg        last_trap;

    // Both ports stall at random.
    always @(negedge clk) begin
        ir = $random(seed);
        dr = $random(seed);
    end

    task check(input [8*24-1:0] what, input [31:0] got, input [31:0] want);
        begin
            checks = checks + 1;
            if (got !== want) begin
                errors = errors + 1;
                $display("ERROR %0s: %0s: got %h, want %h", path, what, got, want);
            end
        end
    endtask

    always @(posedge clk) if (!rst) begin
        cycles = cycles + 1;
        if (iv && ir && !(ia < 4*MEM_WORDS)) check("fetch address", ia, 0);
        if (dv && dr) begin
            if (dwm == 0) begin
                if (!(da < 4*MEM_WORDS)) check("load address", da, 0);
            end else if (da < 4*MEM_WORDS) begin
                for (b = 0; b < 4; b = b + 1)
                    if (dwm[b]) mem[da[15:2]][8*b +: 8] <= dwd[8*b +: 8];
            end else if (da === DONE) begin
                dones = dones + 1; done = dwd;
                check("DONE byte enables", dwm, 4'hf);
            end else if (da === RESULT) begin
                results = results + 1; result = dwd;
                check("RESULT byte enables", dwm, 4'hf);
            end else check("store address", da, 0);
        end
        if (r_valid) begin
            retired = retired + 1;                   // includes the final EBREAK
            last_trap = r_trap; last_pc = r_pc; last_insn = r_insn;
        end
    end

    initial begin
        seed = 1;
        if ($value$plusargs("seed=%d", seed)) ;
        list = 0;
        if ($value$plusargs("list=%s", list_name)) list = $fopen(list_name, "r");
        if (list == 0) begin
            $display("M4 TB FAIL: +list=FILE is required");
            $finish;
        end

        while ($fscanf(list, "%s %h %h %d", path, want_a0, want_pc, want_retired) == 4) begin
            images = images + 1;
            @(negedge clk);
            rst = 1;
            for (i = 0; i < MEM_WORDS; i = i + 1) mem[i] = 32'ha5a5a5a5;
            i = 0;
            fd = $fopen(path, "r");
            if (fd != 0) begin
                while (i < MEM_WORDS && $fscanf(fd, "%h", w) == 1) begin
                    mem[i] = w;
                    i = i + 1;
                end
                $fclose(fd);
            end
            check("image is not empty", i > 0, 1);
            for (i = 0; i < MEM_WORDS; i = i + 1) init[i] = mem[i];
            // Nothing may depend on what an earlier program left in a register.
            for (i = 1; i < 32; i = i + 1) dut.regs[i] = 32'hx;
            repeat (2) @(negedge clk);
            cycles = 0; retired = 0; dones = 0; results = 0;
            done = 32'hx; result = 32'hx; last_pc = 32'hx; last_insn = 32'hx; last_trap = 1'bx;
            rst = 0;

            while (!halted && cycles < MAX_CYCLES) @(negedge clk);
            repeat (2) @(negedge clk);

            check("halted", halted, 1);
            check("halted by a trap", last_trap, 1);
            check("last instruction", last_insn, EBREAK);
            check("halt pc", last_pc, want_pc);
            check("a0", dut.regs[10], want_a0);
            check("RESULT", result, want_a0);
            check("stores to RESULT", results, 1);
            check("DONE", done, 1);
            check("stores to DONE", dones, 1);
            check("retired", retired, want_retired);
            for (i = 0; i < MEM_WORDS; i = i + 1)
                if (mem[i] !== init[i]) check("memory changed", mem[i], init[i]);
        end
        if (!$feof(list)) begin
            errors = errors + 1;
            $display("ERROR the list has a malformed line after %0d images", images);
        end

        $display("%0d images, %0d checks, %0d errors", images, checks, errors);
        if (errors == 0 && images > 0) $display("M4 TB PASS");
        else                           $display("M4 TB FAIL");
        $finish;
    end
endmodule
