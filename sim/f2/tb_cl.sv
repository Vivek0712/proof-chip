// Testbench for proofchip_f2. It acts as the host: it uses only the AXI4-Lite
// pins to load programs, run them and read results (docs/f2.md section 10.1).
// It looks inside the design only to count events and to check invariants.
//
// Prints "F2 TB PASS" only if every check passed. Run it with run-tb.sh.
// +corrupt=1, 2 or 3 makes one expected value wrong, so the run must fail.
// +m4_list=FILE runs only the images in FILE instead (sim/m4/run-rvcc.sh).

`timescale 1ns/1ps

module tb_cl;

  localparam logic [31:0] R_ID = 'h00, R_VERSION = 'h04, R_CONTROL = 'h08, R_STATUS = 'h0C,
                          R_CYC_LO = 'h10, R_CYC_HI = 'h14, R_RET_LO = 'h18, R_RET_HI = 'h1C,
                          R_A0 = 'h20, R_PC = 'h24, R_BYTES = 'h28, R_SCRATCH = 'h2C,
                          MEM = 'h10000;
  localparam int MEM_WORDS = 16384;

  `include "fib_image.svh"

  logic        clk = 0, rst_n = 0;
  logic [31:0] awaddr = 0, wdata = 0, araddr = 0;
  logic [3:0]  wstrb = 0;
  logic        awvalid = 0, wvalid = 0, bready = 0, arvalid = 0, rready = 0;
  wire         awready, wready, bvalid, arready, rvalid;
  wire  [1:0]  bresp, rresp;
  wire  [31:0] rdata;

  always #2 clk = !clk;   // 250 MHz

  proofchip_f2 dut (
    .clk(clk), .rst_n(rst_n),
    .s_axil_awaddr(awaddr), .s_axil_awvalid(awvalid), .s_axil_awready(awready),
    .s_axil_wdata(wdata), .s_axil_wstrb(wstrb), .s_axil_wvalid(wvalid), .s_axil_wready(wready),
    .s_axil_bresp(bresp), .s_axil_bvalid(bvalid), .s_axil_bready(bready),
    .s_axil_araddr(araddr), .s_axil_arvalid(arvalid), .s_axil_arready(arready),
    .s_axil_rdata(rdata), .s_axil_rresp(rresp), .s_axil_rvalid(rvalid), .s_axil_rready(rready)
  );

  int   errors = 0, checks = 0;
  logic mutant = 0;   // +mutant: stop at the first error, no full memory fill

  task automatic check(input string what, input logic [31:0] got, input logic [31:0] want);
    checks++;
    if (got !== want) begin
      errors++;
      if (errors <= 20)
        $display("ERROR %0t %s: got %08x, want %08x", $time, what, got, want);
      if (mutant) begin
        $display("F2 TB FAIL");
        $finish;
      end
    end
  endtask

  // ---------------------------------------------------------------- monitors
  // Protocol rules, and counts taken from the core itself.
  logic        prev_ok = 0, prev_b = 0, prev_r = 0;
  logic [31:0] prev_rdata = 0;
  int          n_cycles = 0, n_retired = 0, n_mem = 0;

  always @(posedge clk) begin
    if (prev_ok) begin
      if (^{awready, wready, arready, bvalid, rvalid, bresp, rresp, rdata} === 1'bx)
        check("AXI output is X", 1, 0);
      if (prev_b && !bvalid) check("BVALID dropped", 1, 0);
      if (prev_r && !rvalid) check("RVALID dropped", 1, 0);
      if (prev_r && rdata !== prev_rdata) check("RDATA changed", rdata, prev_rdata);
      if (bvalid && bresp !== 0) check("BRESP", bresp, 0);
      if (rvalid && rresp !== 0) check("RRESP", rresp, 0);
      if (dut.core_rst && dut.ram.a_en) check("core RAM access in reset", 1, 0);
      if (dut.imem_valid === 1 && dut.dmem_valid === 1) check("fetch and data together", 1, 0);
    end
    prev_ok    <= rst_n && !dut.rst;
    prev_b     <= rst_n && bvalid && !bready;
    prev_r     <= rst_n && rvalid && !rready;
    prev_rdata <= rdata;

    if (dut.core_rst) begin
      n_cycles <= 0;  n_retired <= 0;  n_mem <= 0;
    end else begin
      if (!dut.core.halted)                         n_cycles  <= n_cycles + 1;
      if (dut.core.retire)                          n_retired <= n_retired + 1;
      if (dut.core.retire && dut.core.mem_op)       n_mem     <= n_mem + 1;
    end
  end

  // The testbench is never idle for long, so a lost handshake is found here.
  int idle = 0;
  always @(posedge clk) begin
    idle <= ((awvalid && awready) || (wvalid && wready) || (bvalid && bready) ||
             (arvalid && arready) || (rvalid && rready)) ? 0 : idle + 1;
    if (idle == 2000) begin
      $display("ERROR %0t no AXI handshake for 2000 cycles", $time);
      $display("F2 TB FAIL");
      $finish;
    end
  end

  // -------------------------------------------------------------- AXI master
  task automatic send_aw(input logic [31:0] a, input int delay);
    repeat (delay) @(posedge clk);
    awaddr <= a;  awvalid <= 1;
    do @(posedge clk); while (!awready);
    awvalid <= 0;  awaddr <= 'hx;
  endtask

  task automatic send_w(input logic [31:0] d, input logic [3:0] s, input int delay);
    repeat (delay) @(posedge clk);
    wdata <= d;  wstrb <= s;  wvalid <= 1;
    do @(posedge clk); while (!wready);
    wvalid <= 0;  wdata <= 'hx;  wstrb <= 'hx;
  endtask

  task automatic recv_b(input int delay);
    if (delay != 0) begin
      while (!bvalid) @(posedge clk);
      repeat (delay) @(posedge clk);
    end
    bready <= 1;
    do @(posedge clk); while (!bvalid);
    bready <= 0;
  endtask

  task automatic send_ar(input logic [31:0] a, input int delay);
    repeat (delay) @(posedge clk);
    araddr <= a;  arvalid <= 1;
    do @(posedge clk); while (!arready);
    arvalid <= 0;  araddr <= 'hx;
  endtask

  task automatic recv_r(output logic [31:0] d, input int delay);
    if (delay != 0) begin
      while (!rvalid) @(posedge clk);
      repeat (delay) @(posedge clk);
    end
    rready <= 1;
    do @(posedge clk); while (!rvalid);
    d = rdata;
    rready <= 0;
  endtask

  task automatic wr_t(input logic [31:0] a, input logic [31:0] d, input logic [3:0] s,
                      input int daw, input int dw, input int db);
    fork
      send_aw(a, daw);
      send_w(d, s, dw);
      recv_b(db);
    join
  endtask

  task automatic rd_t(input logic [31:0] a, output logic [31:0] d, input int dar, input int dr);
    fork
      send_ar(a, dar);
      recv_r(d, dr);
    join
  endtask

  task automatic poke(input logic [31:0] a, input logic [31:0] d);
    wr_t(a, d, 4'hF, 0, 0, 0);
  endtask

  task automatic peek(input logic [31:0] a, output logic [31:0] d);
    rd_t(a, d, 0, 0);
  endtask

  task automatic expect_reg(input string what, input logic [31:0] a, input logic [31:0] want);
    logic [31:0] d;
    peek(a, d);
    check(what, d, want);
  endtask

  // ----------------------------------------------------------- run a program
  logic [31:0] image [0:MEM_WORDS-1];
  int          image_words;

  task automatic read_image(input string plusarg);
    string file;
    if (!$value$plusargs({plusarg, "_image=%s"}, file)) begin
      $display("ERROR missing +%s_image", plusarg);
      $display("F2 TB FAIL");
      $finish;
    end
    read_image_file(plusarg, file);
  endtask

  task automatic read_image_file(input string name, input string file);
    int fd;
    image_words = 0;
    fd = $fopen(file, "r");
    if (fd != 0) begin
      while (image_words < MEM_WORDS && $fscanf(fd, "%h", image[image_words]) == 1) image_words++;
      $fclose(fd);
    end
    check({name, " image is not empty"}, 32'(image_words > 0), 1);
  endtask

  task automatic addr_arg(input string plusarg, output logic [31:0] a);
    a = 'x;
    if (!$value$plusargs({plusarg, "=%h"}, a)) check({"missing +", plusarg}, 0, 1);
  endtask

  // Fill first, so that a program cannot rely on memory that happens to be 0.
  // The first fill covers all of the memory. The programs change only the first
  // and last KiB, so later fills repeat just those.
  logic filled = 0;

  task automatic load_image(input logic fill);
    poke(R_CONTROL, 1);
    expect_reg("CONTROL after stop", R_CONTROL, 1);
    if (fill) begin
      for (int i = 0; i < MEM_WORDS; i++)
        if (!filled || i < 256 || i >= MEM_WORDS - 256) poke(MEM + 4*i, 32'hA5A5A5A5);
      filled = 1;
    end
    for (int i = 0; i < image_words; i++) poke(MEM + 4*i, image[i]);
    for (int i = 0; i < image_words; i++) expect_reg("image read-back", MEM + 4*i, image[i]);
    expect_reg("STATUS before run", R_STATUS, 0);
  endtask

  task automatic run_to_halt(input string name);
    logic [31:0] s;
    int          polls;
    poke(R_CONTROL, 2);
    s = 0;
    for (polls = 0; polls < 100000 && !s[0]; polls++) peek(R_STATUS, s);
    check({name, " halted"}, {31'd0, s[0]}, 1);
  endtask

  // Runs what is loaded; checks everything except the arrays.
  task automatic run_and_check(input string name, input logic [31:0] want_status,
                               input logic [31:0] want_a0, input logic [31:0] want_pc);
    logic [31:0] cyc, ret, a0;
    run_to_halt(name);
    expect_reg({name, " STATUS"}, R_STATUS, want_status);
    expect_reg({name, " A0"}, R_A0, want_a0);
    expect_reg({name, " PC"}, R_PC, want_pc);
    peek(R_CYC_LO, cyc);
    peek(R_RET_LO, ret);
    peek(R_A0, a0);
    check({name, " CYCLES"}, cyc, n_cycles);
    check({name, " RETIRED"}, ret, n_retired);
    check({name, " cycle formula"}, cyc, 5*ret + 3*n_mem);
    expect_reg({name, " CYCLES_HI"}, R_CYC_HI, 0);
    expect_reg({name, " RETIRED_HI"}, R_RET_HI, 0);
    $display("%-10s A0=%0d cycles=%0d retired=%0d loads+stores=%0d",
             name, a0, cyc, ret, n_mem);
  endtask

  // ----------------------------------------------------- expected results
  int          corrupt = 0;
  logic [31:0] sorted [0:11] = '{1, 3, 7, 14, 19, 25, 33, 42, 56, 61, 88, 99};
  logic [31:0] primes [0:24] = '{2, 3, 5, 7, 11, 13, 17, 19, 23, 29, 31, 37, 41, 43, 47,
                                 53, 59, 61, 67, 71, 73, 79, 83, 89, 97};

  task automatic check_fib(input string name, input logic [31:0] array);
    logic [31:0] a, b, t;
    a = 0;  b = 1;
    for (int i = 0; i < 20; i++) begin
      expect_reg({name, " array"}, MEM + array + 4*i, a);
      t = a + b;  a = b;  b = t;
    end
  endtask

  task automatic do_fib(input string name);
    logic [31:0] array, halt;
    addr_arg("fib_array", array);
    addr_arg("fib_halt", halt);
    read_image("fib");
    load_image(1);
    run_and_check(name, 'h05, corrupt == 1 ? 359946 : 359945, halt);
    check_fib(name, array);
  endtask

  task automatic do_sort;
    logic [31:0] array, halt;
    addr_arg("sort_array", array);
    addr_arg("sort_halt", halt);
    read_image("sort");
    load_image(1);
    run_and_check("sort", 'h05, 32, halt);
    for (int i = 0; i < 12; i++) expect_reg("sort array", MEM + array + 4*i, sorted[i]);
  endtask

  task automatic do_primes;
    logic [31:0] array, halt;
    addr_arg("primes_array", array);
    addr_arg("primes_halt", halt);
    read_image("primes");
    load_image(1);
    run_and_check("primes", 'h05, 25, halt);
    for (int i = 0; i < 25; i++) expect_reg("primes array", MEM + array + 4*i, primes[i]);
  endtask

  // The image compiled into the HDK test, so that a stale file is found here.
  task automatic do_committed_fib;
    for (int i = 0; i < MEM_WORDS; i++) image[i] = 'x;
    for (int i = 0; i < FIB_WORDS; i++) image[i] = fib_image(i);
    image_words = FIB_WORDS;
    load_image(1);
    run_and_check("fib (svh)", 'h05, 359945, FIB_HALT);
    check_fib("fib (svh)", FIB_ARRAY);
  endtask

  // ------------------------------------------------------------- registers
  task automatic test_reset_values;
    expect_reg("ID", R_ID, 32'h50434632);
    expect_reg("VERSION", R_VERSION, 32'h00010000);
    expect_reg("CONTROL reset", R_CONTROL, 1);
    expect_reg("STATUS reset", R_STATUS, 0);
    for (logic [31:0] a = R_CYC_LO; a <= R_A0; a += 4) expect_reg("counters and A0 reset", a, 0);
    expect_reg("MEM_BYTES", R_BYTES, 32'h00010000);
    expect_reg("SCRATCH reset", R_SCRATCH, 0);
  endtask

  task automatic test_registers;
    logic [31:0] unmapped [0:8] = '{'h30, 'h3C, 'h40, 'h2C + 'h40, 'hFFFC, 'h20000, 'h110000,
                                    'h2000008, 'h3FFFFFC};
    // read-only registers keep their values
    for (logic [31:0] a = 0; a <= R_BYTES; a += 4)
      if (a != R_CONTROL) poke(a, 32'hFFFFFFFF);
    test_reset_values();

    poke(R_SCRATCH, 32'h12345678);
    expect_reg("SCRATCH", R_SCRATCH, 32'h12345678);
    for (int b = 0; b < 4; b++) begin
      poke(R_SCRATCH, 0);
      wr_t(R_SCRATCH, 32'hFFFFFFFF, 4'(1 << b), 0, 0, 0);
      expect_reg("SCRATCH strobe", R_SCRATCH, 32'hFF << (8*b));
    end
    wr_t(R_SCRATCH, 0, 4'h0, 0, 0, 0);
    expect_reg("SCRATCH no strobe", R_SCRATCH, 32'hFF000000);
    poke(R_SCRATCH + 3, 32'hCAFE0123);
    expect_reg("SCRATCH low address bits", R_SCRATCH + 2, 32'hCAFE0123);

    // unmapped offsets: fixed read value, and writes reach nothing
    poke(MEM, 32'h01020304);
    poke(MEM + 32'hFFFC, 32'h05060708);
    foreach (unmapped[i]) begin
      poke(unmapped[i], 32'h2);
      expect_reg("unmapped", unmapped[i], 32'hDEADBEEF);
    end
    expect_reg("CONTROL not aliased", R_CONTROL, 1);
    expect_reg("SCRATCH not aliased", R_SCRATCH, 32'hCAFE0123);
    expect_reg("MEM first word", MEM, 32'h01020304);
    expect_reg("MEM last word", MEM + 32'hFFFC, 32'h05060708);

    // CONTROL: unused bits read 0, the strobe counts, 3 and 0 do not run
    wr_t(R_CONTROL, 32'h2, 4'hE, 0, 0, 0);
    expect_reg("CONTROL strobe", R_CONTROL, 1);
    poke(R_CONTROL, 32'hFFFFFFFF);
    expect_reg("CONTROL = 3", R_CONTROL, 3);
    expect_reg("STATUS with CONTROL = 3", R_STATUS, 0);
    poke(R_CONTROL, 0);
    expect_reg("CONTROL = 0", R_CONTROL, 0);
    expect_reg("STATUS with CONTROL = 0", R_STATUS, 0);
    poke(R_CONTROL, 1);
  endtask

  // ------------------------------------------------------------------- AXI
  task automatic test_axi;
    logic [31:0] d, model [0:127];
    logic [31:0] wa, ra, wd, want;
    logic [3:0]  ws;

    for (int k = 0; k < 6; k++) begin
      wr_t(R_SCRATCH, 32'h100 + k, 4'hF, 0, k, 0);          // AW first
      expect_reg("AW first", R_SCRATCH, 32'h100 + k);
      wr_t(R_SCRATCH, 32'h200 + k, 4'hF, k, 0, 0);          // W first
      expect_reg("W first", R_SCRATCH, 32'h200 + k);
      wr_t(R_SCRATCH, 32'h300 + k, 4'hF, 0, 0, k);          // slow BREADY
      rd_t(R_SCRATCH, d, 0, k);                             // slow RREADY
      check("slow ready", d, 32'h300 + k);
    end

    // Accepted in the same cycle: the write goes first.
    fork
      poke(R_SCRATCH, 32'hABCD0001);
      peek(R_SCRATCH, d);
    join
    check("write before read", d, 32'hABCD0001);

    // Half a write must not block a read.
    send_aw(R_SCRATCH, 0);
    expect_reg("read during AW-only write", R_SCRATCH, 32'hABCD0001);
    fork send_w(32'hABCD0002, 4'hF, 0); recv_b(0); join
    send_w(32'hABCD0003, 4'hF, 0);
    expect_reg("read during W-only write", R_SCRATCH, 32'hABCD0002);
    fork send_aw(R_SCRATCH, 0); recv_b(0); join
    expect_reg("SCRATCH after split writes", R_SCRATCH, 32'hABCD0003);

    // An unaccepted write response must not block a read, and the reverse.
    fork send_aw(R_SCRATCH, 0); send_w(32'hABCD0004, 4'hF, 0); join
    expect_reg("read with B waiting", R_SCRATCH, 32'hABCD0004);
    recv_b(0);
    send_ar(R_SCRATCH, 0);
    poke(R_SCRATCH, 32'hABCD0005);
    recv_r(d, 0);
    check("write with R waiting", d, 32'hABCD0004);

    // Random traffic against a model. Read and write use different halves of
    // the model, which swap every round.
    for (int i = 0; i < 128; i++) begin
      model[i] = $urandom;
      poke(MEM + 4*i, model[i]);
    end
    for (int k = 0; k < 3000; k++) begin
      wa = 32'($urandom_range(63)) + (k[0] ? 64 : 0);
      ra = 32'($urandom_range(63)) + (k[0] ? 0 : 64);
      wd = $urandom;
      ws = 4'($urandom);
      want = model[ra];
      fork
        wr_t(MEM + 4*wa, wd, ws, $urandom_range(3), $urandom_range(3), $urandom_range(3));
        rd_t(MEM + 4*ra, d, $urandom_range(6), $urandom_range(3));
      join
      check("random read", d, want);
      for (int b = 0; b < 4; b++)
        if (ws[b]) model[wa][8*b +: 8] = wd[8*b +: 8];
    end
    for (int i = 0; i < 128; i++) expect_reg("random final", MEM + 4*i, model[i]);
  endtask

  // ---------------------------------------------------------------- errors
  task automatic set_image(input logic [31:0] w0, input logic [31:0] w1, input logic [31:0] w2,
                           input logic [31:0] w3, input logic [31:0] w4);
    image[0] = w0;  image[1] = w1;  image[2] = w2;  image[3] = w3;  image[4] = w4;
    image_words = 5;
  endtask

  task automatic test_errors;
    logic [31:0] halt, c0, c1, v0, v1;

    // illegal instruction at address 0
    set_image(0, 0, 0, 0, 0);
    load_image(0);
    run_and_check("illegal", 'h03, 0, 0);

    // EBREAK without DONE
    set_image(32'h00100073, 0, 0, 0, 0);
    load_image(0);
    run_and_check("ebreak", 'h03, 0, 0);

    // jump out of the RAM:  lui x1, 0x20;  jalr x0, 0(x1)
    set_image(32'h000200B7, 32'h00008067, 0, 0, 0);
    load_image(0);
    run_and_check("bad jump", 'h0B, 0, 32'h00020000);

    // jump to DONE, which is not executable:  lui x1, 0x10000;  jalr x0, 12(x1)
    set_image(32'h100000B7, 32'h00C08067, 0, 0, 0);
    load_image(0);
    run_and_check("jump to IO", 'h0B, 0, 32'h1000000C);

    // the core's memory map, with unmapped loads and stores
    addr_arg("test_mmio_halt", halt);
    read_image("test_mmio");
    load_image(1);
    run_and_check("test_mmio", 'h0D, 0, halt);

    // Endless loop that stores a counter:
    //   lui x1, 8;  addi x2, x0, 0;  L: addi x2, x2, 1;  sw x2, 0(x1);  j L
    set_image(32'h000080B7, 32'h00000113, 32'h00110113, 32'h0020A023, 32'hFF9FF06F);
    load_image(0);
    poke(MEM + 32'h9000, 32'h600DF00D);
    poke(R_CONTROL, 2);
    repeat (100) @(posedge clk);
    expect_reg("STATUS running", R_STATUS, 'h10);
    peek(R_CYC_LO, c0);
    peek(R_CYC_LO, c1);
    check("CYCLES advances", 32'(c1 > c0 && c0 > 100), 1);
    poke(MEM + 32'h9000, 32'hBAD0BAD0);
    expect_reg("write denied", MEM + 32'h9000, 32'h600DF00D);
    expect_reg("STATUS denied", R_STATUS, 'h30);

    // Stop at every phase of the loop. Nothing may be written afterwards.
    for (int k = 0; k < 40; k++) begin
      poke(R_CONTROL, 1);
      peek(MEM + 32'h8000, v0);
      expect_reg("STATUS after stop", R_STATUS, 0);
      expect_reg("CYCLES after stop", R_CYC_LO, 0);
      expect_reg("RETIRED after stop", R_RET_LO, 0);
      peek(MEM + 32'h8000, v1);
      check("memory still after stop", v1, v0);
      poke(R_CONTROL, 2);
      repeat (60 + k) @(posedge clk);
    end

    // Shell reset during a run, then a write in the first cycle after it
    poke(R_SCRATCH, 32'h1);
    @(posedge clk) rst_n <= 0;
    repeat (5) @(posedge clk);
    rst_n <= 1;
    poke(R_VERSION, 0);
    test_reset_values();
  endtask

  // -------------------------------------------------------------- M4 images
  // Each line of the list is PATH A0 HALT_PC RETIRED (docs/m4.md section 6).
  string m4_list;

  task automatic do_m4_list;
    string       path;
    logic [31:0] a0, halt;
    int          fd, retired, images;
    images = 0;
    fd = $fopen(m4_list, "r");
    if (fd != 0) begin
      while ($fscanf(fd, "%s %h %h %d", path, a0, halt, retired) == 4) begin
        images++;
        read_image_file(path, path);
        load_image(1);
        run_and_check(path, 'h05, a0, halt);
        expect_reg({path, " expected RETIRED"}, R_RET_LO, retired);
        for (int i = 0; i < image_words; i++)
          expect_reg({path, " memory after run"}, MEM + 4*i, image[i]);
      end
      check("list read to its end", 32'($feof(fd) != 0), 1);
      $fclose(fd);
    end
    check("list is not empty", 32'(images > 0), 1);
    $write("%0d images, ", images);
  endtask

  // ------------------------------------------------------------------ main
  initial begin
    void'($value$plusargs("corrupt=%d", corrupt));
    if ($test$plusargs("mutant")) begin   // used by check-tb.py
      mutant = 1;
      filled = 1;
    end
    if (corrupt == 2) sorted[5] = 26;
    if (corrupt == 3) primes[24] = 98;

    repeat (5) @(posedge clk);
    rst_n <= 1;
    // A request right after reset must not be lost, so do not wait here.
    test_reset_values();
    if ($value$plusargs("m4_list=%s", m4_list)) begin
      do_m4_list();
    end else if (corrupt != 0) begin   // run only the program with the wrong value
      filled = 1;
      case (corrupt)
        1: do_fib("fib");
        2: do_sort();
        3: do_primes();
      endcase
    end else begin
      test_registers();
      test_axi();
      do_fib("fib");
      do_sort();
      do_primes();
      do_fib("fib again");
      do_committed_fib();
      test_errors();
      do_fib("fib last");
    end

    $display("%0d checks, %0d errors", checks, errors);
    if (errors == 0) $display("F2 TB PASS");
    else             $display("F2 TB FAIL");
    $finish;
  end

endmodule
