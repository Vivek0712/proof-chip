// End-to-end proof of one rvcc program (docs/e2e.md).
//
// The core runs, from reset, the machine code rvcc wrote for one expression, unchanged.
// For every value of the expression's inputs (free constants x_k), it must:
//   a_halts      halt within 2*RETIRED + 1 cycles (memory always ready, STALL = 0)
//   a_at_ebreak  halt on the EBREAK at HALT_PC
//   a_result     store to RESULT (0x10000010) exactly once, and the value is the
//                expression's value `want`, computed from the source text by gen.py
//   a_done       store 1 to DONE (0x1000000C) exactly once
//   a_clean      make no other store, and no load outside the image
//   a_fetches    fetch exactly RETIRED instructions
// With STALL = 1 both ready signals are free in every cycle: then a_halts is dropped, and the
// other assertions must hold whenever the core halts within the depth, for every stall pattern.
//
// The core is `CORE`: proofchip_core (the RTL) or gate (the Gowin netlist of the core that ran
// on the board, as extracted by proofs/equiv-gowin/equiv-core.sh). Nothing is assumed about the
// initial register or memory state of the core except that rst is high in cycle 0.
// The code is straight-line and HALT is final, so the depth covers the whole run.

`default_nettype none
`ifndef CORE
`define CORE proofchip_core
`endif

module e2e #(parameter STALL = 0) (input wire clk);
`include "case.vh"

    reg [11:0] cyc = 0;
    always @(posedge clk) if (cyc != 12'hfff) cyc <= cyc + 1;
    wire rst = (cyc == 0);

    function [31:0] mem(input [31:0] addr);
        if (addr[31:2] >= IMG_WORDS)                    mem = 32'ha5a5a5a5;
        else if (addr[31:2] >= 256 && addr[31:2] < 512) mem = input_word(addr[9:2]);
        else                                            mem = code_word(addr[31:2]);
    endfunction

    wire        imem_valid, dmem_valid, halted;
    wire [31:0] imem_addr, dmem_addr, dmem_wdata;
    wire [3:0]  dmem_wmask;
    wire        imem_ready, dmem_ready;
    generate if (STALL) begin : g_stall
        (* anyseq *) reg ir, dr;
        assign imem_ready = ir;
        assign dmem_ready = dr;
    end else begin : g_ready
        assign imem_ready = 1'b1;
        assign dmem_ready = 1'b1;
    end endgenerate

    `CORE core (
        .clk(clk), .rst(rst),
        .imem_valid(imem_valid), .imem_ready(imem_ready), .imem_addr(imem_addr), .imem_rdata(mem(imem_addr)),
        .dmem_valid(dmem_valid), .dmem_ready(dmem_ready), .dmem_addr(dmem_addr), .dmem_wmask(dmem_wmask),
        .dmem_wdata(dmem_wdata), .dmem_rdata(mem(dmem_addr)), .halted(halted));

    reg [31:0] result, done;
    reg [1:0]  n_result = 0, n_done = 0;
    reg        bad = 0;
    reg [11:0] fetches = 0;
    always @(posedge clk) if (!rst) begin
        if (imem_valid && imem_ready) fetches <= fetches + 1;
        if (dmem_valid && dmem_ready) begin
            if (dmem_wmask == 4'h0) begin
                if (dmem_addr[31:2] >= IMG_WORDS) bad <= 1;
            end else if (dmem_addr == 32'h10000010 && dmem_wmask == 4'hf) begin
                result <= dmem_wdata;
                if (n_result != 3) n_result <= n_result + 1;
            end else if (dmem_addr == 32'h1000000c && dmem_wmask == 4'hf) begin
                done <= dmem_wdata;
                if (n_done != 3) n_done <= n_done + 1;
            end else begin
                bad <= 1;
            end
        end
    end

    always @(posedge clk) begin
        if (!STALL && cyc >= 2 * RETIRED + 1)
            a_halts:     assert (halted);
        if (!rst && halted) begin
            a_at_ebreak: assert (imem_addr == HALT_PC);
            a_result:    assert (n_result == 1 && result == want);
            a_done:      assert (n_done == 1 && done == 32'h1);
            a_clean:     assert (!bad);
            a_fetches:   assert (fetches == RETIRED);
        end
    end
    always @(posedge clk) if (!rst && halted) c_halts: cover (1);

`ifndef FORMAL
    // Simulation check of the case file: with the image's own inputs, want is eval.py's value.
    initial #1 if (want !== EXPECT_A0) begin
        $display("SPEC MISMATCH want %h, eval.py %h", want, EXPECT_A0); $finish;
    end else $display("SPEC OK %h", want);
`endif
endmodule

`default_nettype wire
