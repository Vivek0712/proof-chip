// Stand-in for the HDK's tb module, so that cl_proofchip_base_test.sv can be
// run against cl_proofchip.sv without XSIM. It has only the tasks which that
// test uses, and a plain AXI4-Lite master instead of the Shell model.
// This is not evidence about the real Shell model; the owner's XSIM run is.

`timescale 1ns/1ps

module tb;
  import tb_type_defines_pkg::*;

  logic        clk = 0, rst_n = 0;
  logic [31:0] awaddr = 0, wdata = 0, araddr = 0;
  logic        awvalid = 0, wvalid = 0, bready = 0, arvalid = 0, rready = 0;
  wire         awready, wready, bvalid, arready, rvalid;
  wire  [31:0] rdata, id0, id1;

  always #2 clk = !clk;

  // The whole test takes about 25 us of simulated time.
  initial begin
    #1ms;
    $display("stub: timeout: aw %b%b w %b%b b %b%b ar %b%b r %b%b, rst_n %b",
             awvalid, awready, wvalid, wready, bvalid, bready, arvalid, arready, rvalid, rready, rst_n);
    $display("*** TEST FAILED ***");
    $finish;
  end

  cl_proofchip cl (
    .clk_main_a0(clk), .rst_main_n(rst_n), .cl_sh_id0(id0), .cl_sh_id1(id1),
    .ocl_cl_awaddr(awaddr), .ocl_cl_awvalid(awvalid), .cl_ocl_awready(awready),
    .ocl_cl_wdata(wdata), .ocl_cl_wstrb(4'hF), .ocl_cl_wvalid(wvalid), .cl_ocl_wready(wready),
    .cl_ocl_bvalid(bvalid), .ocl_cl_bready(bready),
    .ocl_cl_araddr(araddr), .ocl_cl_arvalid(arvalid), .cl_ocl_arready(arready),
    .cl_ocl_rdata(rdata), .cl_ocl_rvalid(rvalid), .ocl_cl_rready(rready)
  );

  task power_up(input int slot_id = 0, input ClockRecipe::A_RECIPE clk_recipe_a = ClockRecipe::A0);
    repeat (10) @(posedge clk);
    rst_n <= 1;
    repeat (2) @(posedge clk);
    if (id0 != 32'hF010_1D0F || id1 != 32'h1D51_FEDC) $display("stub: unexpected IDs %h %h", id0, id1);
  endtask

  task power_down(input int slot_id = 0);
    rst_n <= 0;
    repeat (10) @(posedge clk);
  endtask

  task poke_ocl(input int slot_id = 0, logic [63:0] addr, logic [31:0] data, logic [5:0] id = 6'h0);
    logic aw_done, w_done;
    @(posedge clk);   // the caller may arrive at any time
    awaddr <= addr[31:0];  awvalid <= 1;
    wdata  <= data;        wvalid  <= 1;
    bready <= 1;
    aw_done = 0;
    w_done  = 0;
    while (!aw_done || !w_done) begin
      @(posedge clk);
      if (awvalid && awready) begin aw_done = 1; awvalid <= 0; end
      if (wvalid && wready)   begin w_done  = 1; wvalid  <= 0; end
    end
    while (!bvalid) @(posedge clk);
    @(posedge clk);
    bready <= 0;
  endtask

  task peek_ocl(input int slot_id = 0, logic [63:0] addr, output logic [63:0] data,
                input logic [5:0] id = 6'h0);
    @(posedge clk);   // the caller may arrive at any time
    araddr <= addr[31:0];  arvalid <= 1;
    do @(posedge clk); while (!arready);
    arvalid <= 0;
    rready  <= 1;
    do @(posedge clk); while (!rvalid);
    data = {32'h0, rdata};
    rready <= 0;
    @(posedge clk);
  endtask

  function logic chk_prot_err_stat();
    return 1'b0;
  endfunction
endmodule

// XSIM elaborates tb and the test as two top modules. Verilator needs one.
module stub_top;
  tb                     tb();
  cl_proofchip_base_test test();
endmodule
