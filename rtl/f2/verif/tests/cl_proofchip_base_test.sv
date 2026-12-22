// HDK simulation test for cl_proofchip (docs/f2.md section 10.2).
// Loads fib over OCL, runs it on proofchip_core and checks the result.
// Structure follows the HDK test CL_TEMPLATE_base_test.sv.
// The image is in fib_image.svh, made by sim/f2/build-programs.sh --update-svh.

`include "common_base_test.svh"

module cl_proofchip_base_test();
   import tb_type_defines_pkg::*;

   `include "fib_image.svh"

   localparam logic [63:0] REG_ID       = 64'h00;
   localparam logic [63:0] REG_VERSION  = 64'h04;
   localparam logic [63:0] REG_CONTROL  = 64'h08;
   localparam logic [63:0] REG_STATUS   = 64'h0C;
   localparam logic [63:0] REG_CYCLES   = 64'h10;
   localparam logic [63:0] REG_RETIRED  = 64'h18;
   localparam logic [63:0] REG_A0       = 64'h20;
   localparam logic [63:0] REG_PC       = 64'h24;
   localparam logic [63:0] REG_SCRATCH  = 64'h2C;
   localparam logic [63:0] MEM          = 64'h10000;

   localparam int MAX_POLLS = 1000;

   // An instruction takes 5 cycles, and a load or store 3 more. These are the
   // counts of the image in fib_image.svh, as measured by sim/f2/tb_cl.sv.
   localparam logic [31:0] FIB_RETIRED = 32'd349;
   localparam logic [31:0] FIB_CYCLES  = 32'd2039;

   logic [63:0] rd;
   int          polls;

   task check_reg(input string name, input logic [63:0] addr, input logic [31:0] want);
      logic [63:0] got;
      tb.peek_ocl(.addr(addr), .data(got));
      if (got[31:0] !== want) begin
         $display("[%t] ***ERROR*** : %s at %0h: got %08h, want %08h",
                  $realtime, name, addr, got[31:0], want);
         error_count++;
      end
   endtask

   initial begin

      tb.power_up(.clk_recipe_a(ClockRecipe::A1));

      #500ns;

      // Registers
      check_reg("ID",       REG_ID,      32'h5043_4632);
      check_reg("VERSION",  REG_VERSION, 32'h0001_0000);
      check_reg("CONTROL",  REG_CONTROL, 32'h0000_0001);
      check_reg("STATUS",   REG_STATUS,  32'h0000_0000);
      tb.poke_ocl(.addr(REG_SCRATCH), .data(32'hC0DE_1234));
      check_reg("SCRATCH",  REG_SCRATCH, 32'hC0DE_1234);

      // Load the program with the core in reset, and read it back
      tb.poke_ocl(.addr(REG_CONTROL), .data(32'h1));
      for (int i = 0; i < FIB_WORDS; i++)
         tb.poke_ocl(.addr(MEM + 4*i), .data(fib_image(i)));
      for (int i = 0; i < FIB_WORDS; i++)
         check_reg("program", MEM + 4*i, fib_image(i));

      // Run
      tb.poke_ocl(.addr(REG_CONTROL), .data(32'h2));
      rd    = 64'h0;
      polls = 0;
      while (rd[0] !== 1'b1 && polls < MAX_POLLS) begin
         tb.peek_ocl(.addr(REG_STATUS), .data(rd));
         polls++;
      end
      if (rd[0] !== 1'b1) begin
         $display("[%t] ***ERROR*** : no halt after %0d polls, STATUS %08h",
                  $realtime, polls, rd[31:0]);
         error_count++;
      end

      // Results
      check_reg("STATUS",   REG_STATUS,  32'h0000_0005);
      check_reg("A0",       REG_A0,      32'd359945);
      check_reg("PC",       REG_PC,      FIB_HALT);
      check_reg("RETIRED",  REG_RETIRED, FIB_RETIRED);
      check_reg("CYCLES",   REG_CYCLES,  FIB_CYCLES);
      check_reg("fib[10]",  MEM + FIB_ARRAY + 4*10, 32'd55);
      check_reg("fib[19]",  MEM + FIB_ARRAY + 4*19, 32'd4181);

      tb.peek_ocl(.addr(REG_A0), .data(rd));
      $display("[%t] : fib A0      = %0d", $realtime, rd[31:0]);
      tb.peek_ocl(.addr(REG_CYCLES), .data(rd));
      $display("[%t] : fib cycles  = %0d", $realtime, rd[31:0]);
      tb.peek_ocl(.addr(REG_RETIRED), .data(rd));
      $display("[%t] : fib retired = %0d", $realtime, rd[31:0]);

      tb.poke_ocl(.addr(REG_CONTROL), .data(32'h1));

      #500ns;
      tb.power_down();

      report_pass_fail_status();

      $finish;
   end
endmodule
