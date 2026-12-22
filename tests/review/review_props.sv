// Reviewer's independent properties for proofchip_core. NOT part of the gate.
// They cover what the gate's 44 checks do not: which encodings trap, the memory
// ports agreeing with RVFI, stable requests, FENCE, and reset at any time.
// Legality is written as an encoding list from the RV32I spec, not from the RTL.
module review_props (
    input clk, input rst,
    input imem_ready, input [31:0] imem_rdata,
    input dmem_ready, input [31:0] dmem_rdata
);
    localparam [31:0] RESET_PC = 32'h8000_0100;

    wire        iv, dv, halted, v, trap, halt, intr;
    wire [31:0] ia, da, dwd, insn, rs1d, rs2d, rdd, pc, npc, ma, mrd, mwd;
    wire [3:0]  dwm, rm, wm;
    wire [63:0] order;
    wire [1:0]  mode, ixl;
    wire [4:0]  rs1, rs2, rd;

    proofchip_core #(.RESET_PC(RESET_PC)) uut (
        .clk(clk), .rst(rst),
        .imem_valid(iv), .imem_ready(imem_ready), .imem_addr(ia), .imem_rdata(imem_rdata),
        .dmem_valid(dv), .dmem_ready(dmem_ready), .dmem_addr(da), .dmem_wmask(dwm),
        .dmem_wdata(dwd), .dmem_rdata(dmem_rdata), .halted(halted),
        .rvfi_valid(v), .rvfi_order(order), .rvfi_insn(insn), .rvfi_trap(trap),
        .rvfi_halt(halt), .rvfi_intr(intr), .rvfi_mode(mode), .rvfi_ixl(ixl),
        .rvfi_rs1_addr(rs1), .rvfi_rs2_addr(rs2), .rvfi_rs1_rdata(rs1d), .rvfi_rs2_rdata(rs2d),
        .rvfi_rd_addr(rd), .rvfi_rd_wdata(rdd), .rvfi_pc_rdata(pc), .rvfi_pc_wdata(npc),
        .rvfi_mem_addr(ma), .rvfi_mem_rmask(rm), .rvfi_mem_wmask(wm),
        .rvfi_mem_rdata(mrd), .rvfi_mem_wdata(mwd));

    // ---- Which encodings RV32I defines (ECALL/EBREAK/CSR trap by design) ----
    reg known;
    always @* casez (insn)
        32'b???????_?????_?????_???_?????_0110111, 32'b???????_?????_?????_???_?????_0010111,
        32'b???????_?????_?????_???_?????_1101111, 32'b???????_?????_?????_000_?????_1100111,
        32'b???????_?????_?????_000_?????_1100011, 32'b???????_?????_?????_001_?????_1100011,
        32'b???????_?????_?????_100_?????_1100011, 32'b???????_?????_?????_101_?????_1100011,
        32'b???????_?????_?????_110_?????_1100011, 32'b???????_?????_?????_111_?????_1100011,
        32'b???????_?????_?????_000_?????_0000011, 32'b???????_?????_?????_001_?????_0000011,
        32'b???????_?????_?????_010_?????_0000011, 32'b???????_?????_?????_100_?????_0000011,
        32'b???????_?????_?????_101_?????_0000011,
        32'b???????_?????_?????_000_?????_0100011, 32'b???????_?????_?????_001_?????_0100011,
        32'b???????_?????_?????_010_?????_0100011,
        32'b???????_?????_?????_000_?????_0010011, 32'b???????_?????_?????_010_?????_0010011,
        32'b???????_?????_?????_011_?????_0010011, 32'b???????_?????_?????_100_?????_0010011,
        32'b???????_?????_?????_110_?????_0010011, 32'b???????_?????_?????_111_?????_0010011,
        32'b0000000_?????_?????_001_?????_0010011, 32'b0000000_?????_?????_101_?????_0010011,
        32'b0100000_?????_?????_101_?????_0010011,
        32'b0000000_?????_?????_???_?????_0110011,
        32'b0100000_?????_?????_000_?????_0110011, 32'b0100000_?????_?????_101_?????_0110011,
        32'b???????_?????_?????_000_?????_0001111: known = 1;
        default: known = 0;
    endcase

    wire load  = insn[6:0] == 7'h03, store = insn[6:0] == 7'h23, fence = insn[6:0] == 7'h0f;
    wire jump  = insn[6:0] == 7'h6f || insn[6:0] == 7'h67 || insn[6:0] == 7'h63;
    wire [31:0] off = store ? {{20{insn[31]}}, insn[31:25], insn[11:7]} : {{20{insn[31]}}, insn[31:20]};
    wire [31:0] ea  = rs1d + off;
    wire bad_ea = (load || store) && ((insn[13:12] == 1 && ea[0]) || (insn[13:12] == 2 && ea[1:0] != 0));

    // ---- Shadow state, driven only by the bus and RVFI ----
    reg        init = 1;
    reg [1:0]  phase;        // 0 fetching, 1 executing, 2 halted
    reg [31:0] s_pc, s_insn;
    reg [63:0] s_order;
    reg        p_iv = 0, p_dv = 0;
    reg [31:0] p_ia, p_da, p_dwd;
    reg [3:0]  p_dwm;
    always @(posedge clk) begin
        init <= 0;
        p_iv <= !rst && iv && !imem_ready;  p_ia <= ia;
        p_dv <= !rst && dv && !dmem_ready;  p_da <= da; p_dwd <= dwd; p_dwm <= dwm;
        if (rst) begin phase <= 0; s_pc <= RESET_PC; s_order <= 0; end
        else begin
            if (iv && imem_ready) begin phase <= 1; s_insn <= imem_rdata; end
            if (v) begin phase <= trap ? 2 : 0; s_pc <= npc; s_order <= s_order + 1; end
        end
    end

    always @* if (init) assume (rst);   // rst is free in every later cycle

    always @* begin
        if (rst) assert (!iv && !dv && !v);
        if (!init && !rst) begin
            a_phase: assert (phase != 3 && iv == (phase == 0) && halted == (phase == 2));
            a_pc:    assert (ia == s_pc && s_pc[1:0] == 0);
            a_order: assert (order == s_order);
            if (phase == 1) a_insn: assert (insn == s_insn);
            if (p_iv) a_istable: assert (iv && ia == p_ia);
            if (p_dv) a_dstable: assert (dv && da == p_da && dwm == p_dwm && dwd == p_dwd);
            a_bus:   assert ((dv && dmem_ready) == (v && (rm | wm) != 0));
            if (dv)  a_dalign: assert (phase == 1 && da[1:0] == 0);
            if (v) begin
                a_vphase:  assert (phase == 1 && pc == s_pc);
                a_illegal: assert (known || trap);
                a_ea:      assert (!bad_ea || trap);
                a_notrap:  assert (!trap || !known || bad_ea || jump);
                a_const:   assert (halt == trap && !intr && mode == 3 && ixl == 1);
                a_x0:      assert ((rs1 != 0 || rs1d == 0) && (rs2 != 0 || rs2d == 0) && (rd != 0 || rdd == 0));
                if (trap) a_trapfx: assert (rd == 0 && rm == 0 && wm == 0 && !dv && npc == pc);
                if (!trap && load)  a_load:  assert (rm != 0 && wm == 0 && dwm == 0);
                if (!trap && store) a_store: assert (rm == 0 && wm != 0 && rd == 0);
                if (!load && !store) a_nomem: assert (rm == 0 && wm == 0 && !dv);
                if (dv) a_busdata: assert (ma == da && wm == dwm && mrd == dmem_rdata && mwd == dwd);
                if (fence && known) a_fence: assert (!trap && rd == 0 && npc == pc + 4);
            end
        end
    end

`ifdef REGS
    // One arbitrary register, followed through any number of resets.
    (* anyconst *) reg [4:0] r;
    reg known_r = 0;
    reg [31:0] s_r;
    always @(posedge clk) if (v && rd == r && r != 0) begin known_r <= 1; s_r <= rdd; end
    always @* if (v && known_r) begin
        if (rs1 == r) a_rs1: assert (rs1d == s_r);
        if (rs2 == r) a_rs2: assert (rs2d == s_r);
    end
    reg was_rst = 0;
    always @(posedge clk) if (rst && known_r) was_rst <= 1;
    always @* c_reg_reset: cover (v && known_r && was_rst && rs1 == r);
`endif

    always @* if (!init && !rst) begin
        c_illegal: cover (v && !known);
        c_fence:   cover (v && fence && known);
        c_bad_ea:  cover (v && known && bad_ea);
        c_stall:   cover (p_dv && dwm != 0);
        c_x0load:  cover (v && load && !trap && insn[11:7] == 0);
    end
    reg stalled_store_reset = 0;
    always @(posedge clk) stalled_store_reset <= rst && p_dv;
    always @* c_rst: cover (stalled_store_reset);
endmodule
