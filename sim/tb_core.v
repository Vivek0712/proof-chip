// Directed simulation of proofchip_core, aimed at what the configured
// riscv-formal checks do not cover: illegal/SYSTEM traps, FENCE, reset out of
// HALT, stable requests under stalls, and RVFI agreeing with the data port.
//
// Run from the repository root:
//   mkdir -p sim/build
//   iverilog -g2005 -Wall -DRISCV_FORMAL -o sim/build/tb sim/tb_core.v rtl/proofchip_core.v
//   vvp -n sim/build/tb
`timescale 1ns/1ps

module tb_core;
    reg         clk = 0, rst = 1;
    wire        iv, dv, halted;
    reg         ir = 0, dr = 0;
    wire [31:0] ia, da, dwd;
    wire [3:0]  dwm;
    reg  [31:0] imem [0:63];
    reg  [31:0] dmem [0:63];

    // Read data is garbage unless the transfer really happens this cycle.
    wire [31:0] ird = (iv && ir) ? imem[ia[7:2]] : 32'hdeadbeef;
    wire [31:0] drd = (dv && dr) ? dmem[da[7:2]] : 32'hdeadbeef;

    wire        r_valid, r_trap, r_halt, r_intr;
    wire [63:0] r_order;
    wire [31:0] r_insn, r_rs1d, r_rs2d, r_rdd, r_pc, r_npc, r_ma, r_mrd, r_mwd;
    wire [1:0]  r_mode, r_ixl;
    wire [4:0]  r_rs1, r_rs2, r_rd;
    wire [3:0]  r_rm, r_wm;

    proofchip_core dut (
        .clk(clk), .rst(rst),
        .imem_valid(iv), .imem_ready(ir), .imem_addr(ia), .imem_rdata(ird),
        .dmem_valid(dv), .dmem_ready(dr), .dmem_addr(da), .dmem_wmask(dwm),
        .dmem_wdata(dwd), .dmem_rdata(drd), .halted(halted),
        .rvfi_valid(r_valid), .rvfi_order(r_order), .rvfi_insn(r_insn),
        .rvfi_trap(r_trap), .rvfi_halt(r_halt), .rvfi_intr(r_intr),
        .rvfi_mode(r_mode), .rvfi_ixl(r_ixl),
        .rvfi_rs1_addr(r_rs1), .rvfi_rs2_addr(r_rs2),
        .rvfi_rs1_rdata(r_rs1d), .rvfi_rs2_rdata(r_rs2d),
        .rvfi_rd_addr(r_rd), .rvfi_rd_wdata(r_rdd),
        .rvfi_pc_rdata(r_pc), .rvfi_pc_wdata(r_npc),
        .rvfi_mem_addr(r_ma), .rvfi_mem_rmask(r_rm), .rvfi_mem_wmask(r_wm),
        .rvfi_mem_rdata(r_mrd), .rvfi_mem_wdata(r_mwd));

    always #5 clk = ~clk;

    integer errors = 0, retired = 0, transfers = 0, stalls = 0;
    integer i, b, n, tests = 0;
    reg         last_trap;
    reg  [31:0] last_pc;
    reg         p_iv = 0, p_dv = 0;          // request pending from last cycle
    reg  [31:0] p_ia, p_da, p_dwd;
    reg  [3:0]  p_dwm;

    task fail(input [8*40-1:0] what);
        begin
            errors = errors + 1;
            $display("FAIL %0s: insn=%h pc=%h t=%0t", what, r_insn, r_pc, $time);
        end
    endtask

    always @(negedge clk) begin ir <= $random; dr <= $random; end

    // Sample just before each rising edge, when everything has settled.
    always @(posedge clk) begin
        if (rst) begin
            if (iv !== 0 || dv !== 0 || r_valid !== 0) fail("active in reset");
            p_iv <= 0; p_dv <= 0; retired <= 0;
        end else begin
            if (p_iv && (iv !== 1 || ia !== p_ia)) fail("imem unstable");
            if (p_dv && (dv !== 1 || da !== p_da || dwm !== p_dwm || dwd !== p_dwd))
                fail("dmem unstable");
            if ((p_iv && iv) || (p_dv && dv)) stalls = stalls + 1;
            p_iv <= iv && !ir; p_ia <= ia;
            p_dv <= dv && !dr; p_da <= da; p_dwm <= dwm; p_dwd <= dwd;

            if (halted && (iv || dv || r_valid)) fail("active in halt");
            // Every data transfer retires with matching RVFI, and vice versa.
            if ((dv && dr) !== (r_valid && ((r_rm | r_wm) != 0))) fail("rvfi/bus event");
            if (dv && dr) begin
                transfers = transfers + 1;
                if (r_ma !== da || r_wm !== dwm || r_mrd !== drd ||
                    (dwm != 0 && r_mwd !== dwd) || (dwm == 0 && r_rm == 0))
                    fail("rvfi/bus data");
                for (b = 0; b < 4; b = b + 1)
                    if (dwm[b]) dmem[da[7:2]][8*b +: 8] <= dwd[8*b +: 8];
            end
            if (r_valid) begin
                if (r_order !== retired) fail("order");
                if (r_trap !== r_halt) fail("halt flag");
                retired <= retired + 1;
                last_trap <= r_trap; last_pc <= r_pc;
            end
        end
    end

    // Instruction encoders
    function [31:0] R(input [6:0] f7, input [4:0] rs2, rs1, input [2:0] f3, input [4:0] rd);
        R = {f7, rs2, rs1, f3, rd, 7'h33}; endfunction
    function [31:0] I(input [11:0] imm, input [4:0] rs1, input [2:0] f3, input [4:0] rd, input [6:0] op);
        I = {imm, rs1, f3, rd, op}; endfunction
    function [31:0] S(input [11:0] imm, input [4:0] rs2, rs1, input [2:0] f3);
        S = {imm[11:5], rs2, rs1, f3, imm[4:0], 7'h23}; endfunction
    function [31:0] B(input [12:0] imm, input [4:0] rs2, rs1, input [2:0] f3);
        B = {imm[12], imm[10:5], rs2, rs1, f3, imm[4:1], imm[11], 7'h63}; endfunction
    function [31:0] J(input [20:0] imm, input [4:0] rd);
        J = {imm[20], imm[10:1], imm[11], imm[19:12], rd, 7'h6f}; endfunction

    localparam [31:0] EBREAK = 32'h00100073;

    task put(input [31:0] insn); begin imem[n] = insn; n = n + 1; end endtask

    task start;   // clear memories; the caller then fills the program
        begin
            n = 0;
            for (i = 0; i < 64; i = i + 1) begin imem[i] = EBREAK; dmem[i] = 0; end
        end
    endtask

    task run;     // reset, then run until halt
        begin
            @(negedge clk) rst = 1;
            @(negedge clk) rst = 0;
            i = 0;
            while (!halted && i < 2000) begin @(negedge clk); i = i + 1; end
            if (!halted) fail("timeout");
            repeat (5) @(negedge clk);
            if (!halted) fail("left halt");
            tests = tests + 1;
        end
    endtask

    task expect_mem(input integer idx, input [31:0] want);
        if (dmem[idx] !== want) begin
            errors = errors + 1;
            $display("FAIL dmem[%0d] = %h, want %h", idx, dmem[idx], want);
        end
    endtask

    // x1 = 1 and x5 = 0x55, then the instruction. It must trap at pc 8, must
    // not write x5, and must make no data access.
    task must_trap(input [31:0] insn);
        integer t0;
        begin
            start;
            put(I(12'd1,  0, 0, 1, 7'h13));
            put(I(12'h55, 0, 0, 5, 7'h13));
            put(insn);
            t0 = transfers;
            run;
            if (!last_trap || last_pc !== 32'd8 || retired !== 3 || ia !== 32'd8 ||
                transfers !== t0 || dut.regs[5] !== 32'h55) begin
                errors = errors + 1;
                $display("FAIL must_trap %h: pc=%h retired=%0d", insn, last_pc, retired);
            end
        end
    endtask

    // Same setup, but the instruction must execute and fall through.
    task must_pass(input [31:0] insn);
        begin
            start;
            put(I(12'd1,  0, 0, 1, 7'h13));
            put(I(12'h55, 0, 0, 5, 7'h13));
            put(insn);
            run;
            if (last_pc !== 32'd12 || retired !== 4 || dut.regs[5] !== 32'h55) begin
                errors = errors + 1;
                $display("FAIL must_pass %h: pc=%h retired=%0d", insn, last_pc, retired);
            end
        end
    endtask

    initial begin
        // --- Program 1: ALU, loads, stores ---
        start;
        put(32'h80f0f0b7);                       // lui  x1, 0x80f0f
        put(I(12'h781, 1, 0, 1, 7'h13));         // addi x1, x1, 0x781 -> 80f0f781
        put(S(12'd0, 1, 0, 3'b010));             // sw   x1, 0(x0)
        put(I(12'd0, 0, 3'b000, 2, 7'h03));      // lb   -> ffffff81
        put(S(12'd4, 2, 0, 3'b010));
        put(I(12'd3, 0, 3'b100, 2, 7'h03));      // lbu  -> 00000080
        put(S(12'd8, 2, 0, 3'b010));
        put(I(12'd2, 0, 3'b001, 2, 7'h03));      // lh   -> ffff80f0
        put(S(12'd12, 2, 0, 3'b010));
        put(I(12'd0, 0, 3'b101, 2, 7'h03));      // lhu  -> 0000f781
        put(S(12'd16, 2, 0, 3'b010));
        put(S(12'd21, 1, 0, 3'b000));            // sb   x1, 21(x0)
        put(S(12'd26, 1, 0, 3'b001));            // sh   x1, 26(x0)
        put(I(12'h404, 1, 3'b101, 3, 7'h13));    // srai x3, x1, 4 -> f80f0f78
        put(S(12'd28, 3, 0, 3'b010));
        put(I(12'h004, 1, 3'b101, 3, 7'h13));    // srli x3, x1, 4 -> 080f0f78
        put(S(12'd32, 3, 0, 3'b010));
        put(R(7'h20, 1, 0, 3'b000, 3));          // sub  x3, x0, x1 -> 7f0f087f
        put(S(12'd36, 3, 0, 3'b010));
        put(R(7'h00, 0, 1, 3'b010, 3));          // slt  x3, x1, x0 -> 1
        put(S(12'd40, 3, 0, 3'b010));
        put(R(7'h00, 0, 1, 3'b011, 3));          // sltu x3, x1, x0 -> 0
        put(S(12'd44, 3, 0, 3'b010));
        put(I(12'd7, 0, 0, 0, 7'h13));           // addi x0, x0, 7: discarded
        put(S(12'd48, 0, 0, 3'b010));
        put({20'h00001, 5'd4, 7'h17});           // auipc x4, 1 at 0x64 -> 1064
        put(S(12'd52, 4, 0, 3'b010));
        run;
        expect_mem(0, 32'h80f0f781);  expect_mem(1, 32'hffffff81);
        expect_mem(2, 32'h00000080);  expect_mem(3, 32'hffff80f0);
        expect_mem(4, 32'h0000f781);  expect_mem(5, 32'h00008100);
        expect_mem(6, 32'hf7810000);  expect_mem(7, 32'hf80f0f78);
        expect_mem(8, 32'h080f0f78);  expect_mem(9, 32'h7f0f087f);
        expect_mem(10, 32'd1);        expect_mem(11, 32'd0);
        expect_mem(12, 32'd0);        expect_mem(13, 32'h00001064);

        // --- Program 2: sum 1..10 with a backward branch, then call/return ---
        start;
        put(I(12'd10, 0, 0, 1, 7'h13));          // 00 addi x1, x0, 10
        put(I(12'd0, 0, 0, 2, 7'h13));           // 04 addi x2, x0, 0
        put(R(7'h00, 1, 2, 0, 2));               // 08 add  x2, x2, x1
        put(I(12'hfff, 1, 0, 1, 7'h13));         // 0c addi x1, x1, -1
        put(B(-13'sd8, 0, 1, 3'b001));           // 10 bne  x1, x0, 08
        put(J(21'd12, 6));                       // 14 jal  x6, 20
        put(S(12'd0, 2, 0, 3'b010));             // 18 sw   x2, 0(x0)
        put(EBREAK);                             // 1c
        put(I(12'd100, 2, 0, 2, 7'h13));         // 20 addi x2, x2, 100
        put(I(12'd1, 6, 0, 0, 7'h67));           // 24 jalr x0, 1(x6): bit 0 cleared
        run;
        expect_mem(0, 32'd155);
        if (last_pc !== 32'h1c) fail("program 2 end");

        // --- SYSTEM, FENCE.I and reserved encodings trap ---
        must_trap(32'h00000073);                 // ecall
        must_trap(EBREAK);
        must_trap(32'h30200073);                 // mret
        must_trap(32'h10500073);                 // wfi
        must_trap(32'hc00022f3);                 // rdcycle x5
        must_trap(32'h0000100f);                 // fence.i
        must_trap(32'h00000000);
        must_trap(32'hffffffff);
        must_trap(R(7'h01, 1, 1, 0, 5));         // mul
        must_trap(R(7'h20, 1, 1, 3'b111, 5));    // and with funct7 = 0x20
        must_trap(I(12'h401, 1, 3'b001, 5, 7'h13));  // slli with bit 30 set
        must_trap(I(12'h021, 1, 3'b101, 5, 7'h13));  // srli with shamt[5] set
        must_trap(I(12'd0, 0, 3'b011, 5, 7'h03));    // ld
        must_trap(I(12'd0, 0, 3'b110, 5, 7'h03));    // lwu
        must_trap(I(12'd0, 0, 3'b111, 5, 7'h03));
        must_trap(S(12'd0, 1, 0, 3'b011));           // sd
        must_trap(S(12'd0, 1, 0, 3'b100));
        must_trap(B(13'd8, 0, 0, 3'b010));
        must_trap(B(13'd8, 0, 0, 3'b011));
        must_trap(I(12'd0, 0, 3'b001, 5, 7'h67));    // jalr, funct3 != 0
        must_trap(32'h00000001);                     // compressed

        // --- Misaligned accesses and targets trap; link is not written ---
        must_trap(I(12'd0, 1, 3'b001, 5, 7'h03));    // lh  0(x1), x1 = 1
        must_trap(I(12'd1, 1, 3'b010, 5, 7'h03));    // lw  1(x1)
        must_trap(S(12'd0, 1, 1, 3'b001));           // sh  0(x1)
        must_trap(S(12'd1, 1, 1, 3'b010));           // sw  1(x1)
        must_trap(J(21'd6, 5));                      // jal x5, +6
        must_trap(I(12'd2, 0, 0, 5, 7'h67));         // jalr x5, 2(x0)
        must_trap(B(13'd6, 0, 0, 3'b000));           // beq taken, +6

        // --- FENCE is a no-op; an untaken misaligned branch does not trap ---
        must_pass(32'h0ff0000f);                     // fence iorw, iorw
        must_pass(32'h8330000f);                     // fence.tso
        must_pass(32'h0ff0828f);                     // fence with rd = x5, rs1 = x1
        must_pass(B(13'd6, 0, 0, 3'b001));           // bne not taken, +6

        $display("tests=%0d transfers=%0d stalls=%0d errors=%0d",
                 tests, transfers, stalls, errors);
        if (errors == 0 && stalls > 0) $display("TB PASS");
        else $display("TB FAIL");
        $finish;
    end
endmodule
