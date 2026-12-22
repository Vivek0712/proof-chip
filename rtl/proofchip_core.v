// proofchip_core: a small in-order RV32I core.
//
// Each instruction takes two phases:
//   FETCH  request the word at pc_q and latch it into insn_q
//   EXEC   decode, read registers, compute, access data memory, retire
// Any trap stops the core (HALT) until reset. There are no CSRs and no handler.
//
// See docs/design.md for the full description. Verilog-2005.

`default_nettype none

module proofchip_core #(
    parameter [31:0] RESET_PC = 32'h0000_0000   // must be 4-byte aligned
) (
    input  wire        clk,
    input  wire        rst,          // synchronous, active high

    // Instruction port: a transfer happens when valid && ready
    output wire        imem_valid,
    input  wire        imem_ready,
    output wire [31:0] imem_addr,
    input  wire [31:0] imem_rdata,

    // Data port: word address plus byte lanes; wmask == 0 means load
    output wire        dmem_valid,
    input  wire        dmem_ready,
    output wire [31:0] dmem_addr,
    output wire [3:0]  dmem_wmask,
    output wire [31:0] dmem_wdata,
    input  wire [31:0] dmem_rdata,

    output wire        halted

`ifdef RISCV_FORMAL
    ,
    output wire        rvfi_valid,
    output wire [63:0] rvfi_order,
    output wire [31:0] rvfi_insn,
    output wire        rvfi_trap,
    output wire        rvfi_halt,
    output wire        rvfi_intr,
    output wire [1:0]  rvfi_mode,
    output wire [1:0]  rvfi_ixl,
    output wire [4:0]  rvfi_rs1_addr,
    output wire [4:0]  rvfi_rs2_addr,
    output wire [31:0] rvfi_rs1_rdata,
    output wire [31:0] rvfi_rs2_rdata,
    output wire [4:0]  rvfi_rd_addr,
    output wire [31:0] rvfi_rd_wdata,
    output wire [31:0] rvfi_pc_rdata,
    output wire [31:0] rvfi_pc_wdata,
    output wire [31:0] rvfi_mem_addr,
    output wire [3:0]  rvfi_mem_rmask,
    output wire [3:0]  rvfi_mem_wmask,
    output wire [31:0] rvfi_mem_rdata,
    output wire [31:0] rvfi_mem_wdata
`endif
);

    // ------------------------------------------------------------------
    // State
    // ------------------------------------------------------------------
    localparam [1:0] FETCH = 2'd0;
    localparam [1:0] EXEC  = 2'd1;
    localparam [1:0] HALT  = 2'd2;   // encoding 3 is unused and acts like HALT

    reg [1:0]  state;
    reg [31:0] pc_q;
    reg [31:0] insn_q;               // not reset
    reg [31:0] regs [1:31];          // not reset; x0 has no storage

    // ------------------------------------------------------------------
    // Instruction fields and immediates
    // ------------------------------------------------------------------
    wire [6:0] opcode   = insn_q[6:0];
    wire [4:0] rd_addr  = insn_q[11:7];
    wire [2:0] funct3   = insn_q[14:12];
    wire [4:0] rs1_addr = insn_q[19:15];
    wire [4:0] rs2_addr = insn_q[24:20];
    wire [6:0] funct7   = insn_q[31:25];

    wire [31:0] imm_i = {{20{insn_q[31]}}, insn_q[31:20]};
    wire [31:0] imm_s = {{20{insn_q[31]}}, insn_q[31:25], insn_q[11:7]};
    wire [31:0] imm_b = {{19{insn_q[31]}}, insn_q[31], insn_q[7],
                         insn_q[30:25], insn_q[11:8], 1'b0};
    wire [31:0] imm_u = {insn_q[31:12], 12'b0};
    wire [31:0] imm_j = {{11{insn_q[31]}}, insn_q[31], insn_q[19:12],
                         insn_q[20], insn_q[30:21], 1'b0};

    // ------------------------------------------------------------------
    // Decode: strict, so anything not matched here is illegal and traps
    // ------------------------------------------------------------------
    wire f7_zero = (funct7 == 7'b0000000);
    wire f7_alt  = (funct7 == 7'b0100000);

    wire is_lui    = (opcode == 7'b0110111);
    wire is_auipc  = (opcode == 7'b0010111);
    wire is_jal    = (opcode == 7'b1101111);
    wire is_jalr   = (opcode == 7'b1100111) && (funct3 == 3'b000);
    wire is_branch = (opcode == 7'b1100011) && (funct3[2:1] != 2'b01);
    wire is_load   = (opcode == 7'b0000011) &&
                     (funct3 != 3'b011) && (funct3[2:1] != 2'b11);
    wire is_store  = (opcode == 7'b0100011) && !funct3[2] && (funct3 != 3'b011);
    wire is_fence  = (opcode == 7'b0001111) && (funct3 == 3'b000);   // no-op

    // Only shifts constrain funct7 in the immediate form; elsewhere those bits
    // belong to the immediate.
    wire is_op_imm = (opcode == 7'b0010011) &&
                     ((funct3 == 3'b001) ? f7_zero :
                      (funct3 == 3'b101) ? (f7_zero || f7_alt) : 1'b1);
    wire is_op_reg = (opcode == 7'b0110011) &&
                     (f7_zero ||
                      (f7_alt && ((funct3 == 3'b000) || (funct3 == 3'b101))));

    wire legal  = is_lui || is_auipc || is_jal || is_jalr || is_branch ||
                  is_load || is_store || is_fence || is_op_imm || is_op_reg;
    wire has_rd = is_lui || is_auipc || is_jal || is_jalr ||
                  is_load || is_op_imm || is_op_reg;

    // ------------------------------------------------------------------
    // Register read
    // ------------------------------------------------------------------
    wire [31:0] rs1_val = (rs1_addr == 5'd0) ? 32'b0 : regs[rs1_addr];
    wire [31:0] rs2_val = (rs2_addr == 5'd0) ? 32'b0 : regs[rs2_addr];

    // ------------------------------------------------------------------
    // ALU (register-register and register-immediate)
    // ------------------------------------------------------------------
    wire [31:0] alu_b   = is_op_reg ? rs2_val : imm_i;
    wire        alu_sub = is_op_reg && f7_alt;   // for ADDI, bit 30 is immediate
    wire [4:0]  shamt   = alu_b[4:0];

    // A separate wire keeps >>> signed: inside a larger expression with
    // unsigned operands it would silently become a logical shift.
    wire signed [31:0] sra_result = $signed(rs1_val) >>> shamt;

    reg [31:0] alu_result;
    always @* begin
        case (funct3)
            3'b000:  alu_result = alu_sub ? (rs1_val - alu_b) : (rs1_val + alu_b);
            3'b001:  alu_result = rs1_val << shamt;
            3'b010:  alu_result = {31'b0, $signed(rs1_val) < $signed(alu_b)};
            3'b011:  alu_result = {31'b0, rs1_val < alu_b};
            3'b100:  alu_result = rs1_val ^ alu_b;
            3'b101:  alu_result = f7_alt ? sra_result : (rs1_val >> shamt);
            3'b110:  alu_result = rs1_val | alu_b;
            default: alu_result = rs1_val & alu_b;
        endcase
    end

    // ------------------------------------------------------------------
    // Next PC
    // ------------------------------------------------------------------
    reg branch_cond;
    always @* begin
        case (funct3[2:1])
            2'b00:   branch_cond = (rs1_val == rs2_val);
            2'b10:   branch_cond = ($signed(rs1_val) < $signed(rs2_val));
            default: branch_cond = (rs1_val < rs2_val);
        endcase
    end
    wire branch_taken = is_branch && (branch_cond ^ funct3[0]);

    wire [31:0] pc_plus4    = pc_q + 32'd4;
    wire [31:0] jalr_target = rs1_val + imm_i;
    wire [31:0] next_pc     = is_jal       ? (pc_q + imm_j) :
                              is_jalr      ? {jalr_target[31:1], 1'b0} :
                              branch_taken ? (pc_q + imm_b) :
                                             pc_plus4;

    // ------------------------------------------------------------------
    // Load/store address, byte lanes and data alignment
    // ------------------------------------------------------------------
    wire [31:0] ea         = rs1_val + (is_store ? imm_s : imm_i);
    wire [4:0]  lane_shift = {ea[1:0], 3'b000};   // 8 * ea[1:0]

    // funct3[1:0] is the access size: 00 byte, 01 half, 10 word
    wire size_half = (funct3[1:0] == 2'b01);
    wire size_word = (funct3[1:0] == 2'b10);

    wire [3:0] lanes = size_word ? 4'b1111 :
                       size_half ? (4'b0011 << ea[1:0]) :
                                   (4'b0001 << ea[1:0]);

    wire [31:0] load_shifted = dmem_rdata >> lane_shift;

    // funct3[2] selects zero extension (LBU, LHU)
    wire [31:0] load_result =
        size_word ? dmem_rdata :
        size_half ? {{16{load_shifted[15] && !funct3[2]}}, load_shifted[15:0]} :
                    {{24{load_shifted[7]  && !funct3[2]}}, load_shifted[7:0]};

    // ------------------------------------------------------------------
    // Traps and retirement
    // ------------------------------------------------------------------
    wire mem_misaligned = (is_load || is_store) &&
                          ((size_half && ea[0]) || (size_word && (ea[1:0] != 2'b00)));
    // pc_plus4 is always aligned, so this only fires for JAL, JALR and taken
    // branches.
    wire pc_misaligned  = (next_pc[1:0] != 2'b00);

    wire trap   = !legal || mem_misaligned || pc_misaligned;
    wire mem_op = (is_load || is_store) && !trap;
    wire retire = !rst && (state == EXEC) && (!mem_op || dmem_ready);

    // ------------------------------------------------------------------
    // Register write-back
    // ------------------------------------------------------------------
    wire        rd_we    = has_rd && !trap && (rd_addr != 5'd0);
    wire [31:0] rd_value = is_lui              ? imm_u :
                           is_auipc            ? (pc_q + imm_u) :
                           (is_jal || is_jalr) ? pc_plus4 :
                           is_load             ? load_result :
                                                 alu_result;

    // ------------------------------------------------------------------
    // Memory ports
    // ------------------------------------------------------------------
    // Requests are gated with rst because state is unknown before the first
    // reset edge. All request fields come from registers that only change when
    // the request completes, so they are stable while a request waits.
    assign imem_valid = !rst && (state == FETCH);
    assign imem_addr  = pc_q;

    assign dmem_valid = !rst && (state == EXEC) && mem_op;
    assign dmem_addr  = {ea[31:2], 2'b00};
    assign dmem_wmask = (is_store && !trap) ? lanes : 4'b0000;
    assign dmem_wdata = rs2_val << lane_shift;

    assign halted = (state != FETCH) && (state != EXEC);

    // ------------------------------------------------------------------
    // Sequential logic
    // ------------------------------------------------------------------
    always @(posedge clk) begin
        if (rst) begin
            state <= FETCH;
            pc_q  <= RESET_PC;
        end else begin
            case (state)
                FETCH: begin
                    if (imem_ready) begin
                        insn_q <= imem_rdata;
                        state  <= EXEC;
                    end
                end
                EXEC: begin
                    if (retire) begin
                        if (trap) begin
                            state <= HALT;   // pc_q stays at the trapping insn
                        end else begin
                            state <= FETCH;
                            pc_q  <= next_pc;
                        end
                    end
                end
                default: state <= HALT;
            endcase
        end
    end

    // retire is already 0 during reset; rd_we is already 0 on a trap.
    always @(posedge clk) begin
        if (retire && rd_we)
            regs[rd_addr] <= rd_value;
    end

    // ------------------------------------------------------------------
    // RISC-V Formal Interface
    // ------------------------------------------------------------------
`ifdef RISCV_FORMAL
    // RVFI timing: every output is combinational and describes the instruction
    // in EXEC during the cycle it retires. In that cycle pc_q and the register
    // file still hold the values from BEFORE the instruction (they update on
    // the following edge), while rd_value and next_pc are the values about to
    // be written. dmem_rdata is sampled in the same cycle, since a memory
    // instruction retires exactly when dmem_ready is high.
    //
    // These are the datapath's own wires, not a recomputation, so the proofs
    // cover the logic that the core really uses.
    reg [63:0] order_q;
    always @(posedge clk) begin
        if (rst)
            order_q <= 64'd0;
        else if (retire)
            order_q <= order_q + 64'd1;
    end

    assign rvfi_valid     = retire;
    assign rvfi_order     = order_q;
    assign rvfi_insn      = insn_q;
    assign rvfi_trap      = trap;
    assign rvfi_halt      = trap;        // every trap stops the core
    assign rvfi_intr      = 1'b0;
    assign rvfi_mode      = 2'd3;        // M-mode
    assign rvfi_ixl       = 2'd1;        // XLEN = 32

    // Raw fields even for formats without rs1/rs2: the data still matches the
    // named register, so this is legal and lets the reg check see more reads.
    assign rvfi_rs1_addr  = rs1_addr;
    assign rvfi_rs2_addr  = rs2_addr;
    assign rvfi_rs1_rdata = rs1_val;
    assign rvfi_rs2_rdata = rs2_val;

    assign rvfi_rd_addr   = rd_we ? rd_addr  : 5'd0;
    assign rvfi_rd_wdata  = rd_we ? rd_value : 32'd0;

    assign rvfi_pc_rdata  = pc_q;
    assign rvfi_pc_wdata  = trap ? pc_q : next_pc;

    assign rvfi_mem_addr  = dmem_addr;
    assign rvfi_mem_rmask = (is_load && !trap) ? lanes : 4'b0000;
    assign rvfi_mem_wmask = dmem_wmask;
    assign rvfi_mem_rdata = dmem_rdata;
    assign rvfi_mem_wdata = dmem_wdata;
`endif

endmodule

`default_nettype wire
