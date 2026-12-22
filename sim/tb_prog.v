// Runs a compiled program (sim/programs/fib.c) on proofchip_core and checks
// its results. Use sim/run-program.sh, which builds the image and passes:
//   +image=FILE      byte-wide Verilog hex image (objcopy -O verilog)
//   +fib_addr=HEX    address of the fib array
//   +halt_addr=HEX   address of the final EBREAK
//   +corrupt=N       optional: make expected value N wrong (0..19 = fib(N),
//                    20 = checksum), to show that the check can fail
//
// Compile with -DRISCV_FORMAL: retired instructions are counted on RVFI.
`timescale 1ns/1ps

module tb_prog;
    localparam integer MEM_BYTES  = 65536;   // as in sim/programs/link.ld
    localparam integer N          = 20;
    localparam integer MAX_CYCLES = 100000;
    localparam [31:0]  EBREAK     = 32'h00100073;

    reg         clk = 0, rst = 1;
    wire        iv, dv, halted;
    reg         ir = 0, dr = 0;
    wire [31:0] ia, da, dwd;
    wire [3:0]  dwm;
    reg  [7:0]  mem [0:MEM_BYTES-1];         // one memory, both ports

    // As in tb_core: read data is garbage unless the transfer happens now.
    wire [15:0] iw = {ia[15:2], 2'b00}, dw = {da[15:2], 2'b00};
    wire [31:0] ird = (iv && ir) ?
        {mem[iw | 16'd3], mem[iw | 16'd2], mem[iw | 16'd1], mem[iw]} : 32'hdeadbeef;
    wire [31:0] drd = (dv && dr) ?
        {mem[dw | 16'd3], mem[dw | 16'd2], mem[dw | 16'd1], mem[dw]} : 32'hdeadbeef;

    wire        r_valid, r_trap;
    wire [31:0] r_insn, r_pc;

    proofchip_core dut (
        .clk(clk), .rst(rst),
        .imem_valid(iv), .imem_ready(ir), .imem_addr(ia), .imem_rdata(ird),
        .dmem_valid(dv), .dmem_ready(dr), .dmem_addr(da), .dmem_wmask(dwm),
        .dmem_wdata(dwd), .dmem_rdata(drd), .halted(halted),
        .rvfi_valid(r_valid), .rvfi_insn(r_insn), .rvfi_trap(r_trap),
        .rvfi_pc_rdata(r_pc),
        .rvfi_order(), .rvfi_halt(), .rvfi_intr(), .rvfi_mode(), .rvfi_ixl(),
        .rvfi_rs1_addr(), .rvfi_rs2_addr(), .rvfi_rs1_rdata(), .rvfi_rs2_rdata(),
        .rvfi_rd_addr(), .rvfi_rd_wdata(), .rvfi_pc_wdata(), .rvfi_mem_addr(),
        .rvfi_mem_rmask(), .rvfi_mem_wmask(), .rvfi_mem_rdata(), .rvfi_mem_wdata());

    always #5 clk = ~clk;

    integer errors = 0, cycles = 0, retired = 0, corrupt = -1;
    integer i, b;
    reg [8*256-1:0] image;
    reg [31:0] fib_addr, halt_addr, got, want, a, a_next, sum;
    reg        last_trap = 0;
    reg [31:0] last_pc = 0, last_insn = 0;

    // Random stalls on both ports, as in tb_core.
    always @(negedge clk) begin ir <= $random; dr <= $random; end

    always @(posedge clk) if (!rst) begin
        if (!halted) cycles = cycles + 1;
        if (iv && ir && ia >= MEM_BYTES) begin
            errors = errors + 1; $display("FAIL fetch outside memory: %h", ia);
        end
        if (dv && dr) begin
            if (da >= MEM_BYTES) begin
                errors = errors + 1; $display("FAIL data access outside memory: %h", da);
            end else
                for (b = 0; b < 4; b = b + 1)
                    if (dwm[b]) mem[dw + b] <= dwd[8*b +: 8];
        end
        if (r_valid) begin
            retired = retired + 1;           // includes the final EBREAK
            last_trap <= r_trap; last_pc <= r_pc; last_insn <= r_insn;
        end
    end

    initial begin
        if (!$value$plusargs("image=%s", image) ||
            !$value$plusargs("fib_addr=%h", fib_addr) ||
            !$value$plusargs("halt_addr=%h", halt_addr)) begin
            $display("PROGRAM FAIL: +image, +fib_addr and +halt_addr are required");
            $finish;
        end else begin
            if ($value$plusargs("corrupt=%d", corrupt)) begin
                $display("note: expected value %0d is deliberately wrong", corrupt);
                if (!(corrupt >= 0 && corrupt <= N)) begin
                    errors = errors + 1; $display("FAIL +corrupt must be 0..%0d", N);
                end
            end
            // Fill with junk, so the program must clear .bss itself.
            for (i = 0; i < MEM_BYTES; i = i + 1) mem[i] = 8'ha5;
            $readmemh(image, mem);

            repeat (2) @(negedge clk);
            rst = 0;
            while (!halted && cycles < MAX_CYCLES) @(negedge clk);
            repeat (2) @(negedge clk);

            $display("cycles=%0d retired=%0d", cycles, retired);
            if (halted !== 1'b1) begin
                errors = errors + 1; $display("FAIL timeout: core did not halt");
            end else if (!last_trap || last_insn !== EBREAK || last_pc !== halt_addr) begin
                errors = errors + 1;
                $display("FAIL halted by insn %h at pc %h, want EBREAK at %h",
                         last_insn, last_pc, halt_addr);
            end

            a = 0; a_next = 1; sum = 0;
            for (i = 0; i < N; i = i + 1) begin
                b = fib_addr + 4*i;
                got  = {mem[b+3], mem[b+2], mem[b+1], mem[b]};
                want = (i == corrupt) ? a + 1 : a;
                $display("fib[%0d] = %0d", i, got);
                if (got !== want) begin
                    errors = errors + 1;
                    $display("FAIL fib[%0d] = %0d, want %0d", i, got, want);
                end
                sum = {sum[30:0], sum[31]} ^ a;
                {a, a_next} = {a_next, a + a_next};
            end

            got  = dut.regs[10];             // a0, main's return value
            want = (corrupt == N) ? sum + 1 : sum;
            $display("checksum = %h", got);
            if (got !== want) begin
                errors = errors + 1;
                $display("FAIL checksum = %h, want %h", got, want);
            end

            if (errors == 0) $display("PROGRAM PASS");
            else $display("PROGRAM FAIL: %0d error(s)", errors);
            $finish;
        end
    end
endmodule
