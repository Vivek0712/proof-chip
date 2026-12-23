// proofchip_core runs sort4 from reset. For every input, and every initial register state, it halts
// at _halt within 2*N cycles, and the outputs meet the specification in sort4_spec.svh.
//
//   N        number of instructions, including the EBREAK
//   i0..i3   the inputs: constant, but free
//   v        a free constant, so "the counts of v are equal" holds for every v
//
// Assumption: both memory ports are always ready. There are no `assume` statements.
// run.sh checks up to cycle 2*N + 4. HALT is a final state, so this covers the complete run.

`default_nettype none

module sort4_props #(parameter N = 39) (input wire clk);
`include "sort4_spec.svh"

    localparam [31:0] HALT_PC = 4 * (N - 1);

    reg [7:0] cyc = 0;                  // reset is high in cycle 0 only
    always @(posedge clk) if (cyc != 255) cyc <= cyc + 1;
    wire rst = (cyc == 0);

    (* anyconst *) reg [31:0] i0, i1, i2, i3, v;

    wire        imem_valid, dmem_valid, halted;
    wire [31:0] imem_addr, imem_rdata, dmem_addr, dmem_wdata;
    wire [3:0]  dmem_wmask;

    // Data memory. The inputs cannot change: a store there sets bad_access.
    wire [31:0] dmem_rdata = dmem_addr[3:2] == 0 ? i0 : dmem_addr[3:2] == 1 ? i1 :
                             dmem_addr[3:2] == 2 ? i2 : i3;
    wire is_input  = (dmem_addr[31:4] == 28'h10);
    wire is_output = (dmem_addr[31:4] == 28'h11);

    rom rom (.addr(imem_addr), .data(imem_rdata));

    proofchip_core core (
        .clk(clk), .rst(rst),
        .imem_valid(imem_valid), .imem_ready(1'b1), .imem_addr(imem_addr), .imem_rdata(imem_rdata),
        .dmem_valid(dmem_valid), .dmem_ready(1'b1), .dmem_addr(dmem_addr), .dmem_wmask(dmem_wmask),
        .dmem_wdata(dmem_wdata), .dmem_rdata(dmem_rdata), .halted(halted));

    reg [31:0] o0, o1, o2, o3;          // not initialised: free until stored
    reg [3:0]  written = 0;
    reg        bad_access = 0;          // a load outside the inputs, or a store outside the outputs
    always @(posedge clk) if (dmem_valid) begin
        if (dmem_wmask == 0) begin
            if (!is_input) bad_access <= 1;
        end else if (!is_output || dmem_wmask != 4'hf) begin
            bad_access <= 1;
        end else begin
            case (dmem_addr[3:2])
                0: o0 <= dmem_wdata;
                1: o1 <= dmem_wdata;
                2: o2 <= dmem_wdata;
                3: o3 <= dmem_wdata;
            endcase
            written[dmem_addr[3:2]] <= 1;
        end
    end

    // `halted` means nothing while rst is high: the state is free before the first clock edge.
    always @(posedge clk) begin
        if (cyc >= 2 * N + 1)
            a_halts:     assert (halted);
        if (!rst && halted) begin
            a_at_ebreak: assert (imem_addr == HALT_PC);
            a_accesses:  assert (written == 4'hf && !bad_access);
            a_ascending: assert (ascending(o0, o1, o2, o3));
            a_same:      assert (count(v, i0, i1, i2, i3) == count(v, o0, o1, o2, o3));
        end
    end

    // Not vacuous: the run ends, for inputs that need sorting.
    always @(posedge clk) if (!rst && halted) begin
        c_reversed: cover (i0 > i1 && i1 > i2 && i2 > i3 && o0 < o1 && o1 < o2 && o2 < o3);
        c_sign:     cover (!i0[31] && i1[31] && !i2[31] && i3[31] && o1 < o2);
        c_twice:    cover (count(v, o0, o1, o2, o3) == 2 && o0 < o3 && i0 == i3 && i0 > i1);
    end
endmodule

`default_nettype wire
