# proofchip_core: M1 design

Status: implemented in `rtl/proofchip_core.v`. The gate `contracts/run-proofs.sh` passes 44/44 checks on this RTL, but one of them, `pc_bwd`, passes vacuously.
The proofs are bounded and leave gaps: see section 8, section 10 and [proofs.md](proofs.md). The independent review is in [review-m1.md](review-m1.md).
Statements about riscv-formal come from reading its sources at the pinned commit c992aa6.

## 1. Summary

- RV32I, one hart, in order, no CSRs, no compressed instructions, no interrupts.
- Two phases per instruction: **FETCH** latches the instruction word, **EXEC** does everything else and retires. Best case is one instruction every 2 cycles.
- Any trap halts the core until reset. There is no trap handler, because there are no CSRs to hold `mtvec`/`mepc`.
- Separate instruction and data ports, each with a valid/ready handshake.

Why two phases and not one: in EXEC, the PC, instruction and register operands are all held in registers. A stalled data request therefore stays stable even if the instruction memory changes its output, and there is no combinational path from instruction memory to data memory.

## 2. Files and owners

| File | Owner | Language |
|---|---|---|
| `rtl/proofchip_core.v` | RTL builder | Verilog-2005 |
| `proofs/wrapper.sv` | proof engineer | SystemVerilog |
| `docs/design.md` | architect | |

The port list in section 3 is the contract between the two. Agree any change on the board before making it.

## 3. Port list of `proofchip_core`

Parameter: `RESET_PC` (32 bits, default `32'h0000_0000`, must be 4-byte aligned).

| Port | Dir | Width | Meaning |
|---|---|---|---|
| `clk` | in | 1 | Clock, rising edge |
| `rst` | in | 1 | Synchronous reset, active high |
| `imem_valid` | out | 1 | Fetch request |
| `imem_ready` | in | 1 | `imem_rdata` is valid in this cycle |
| `imem_addr` | out | 32 | Fetch address, equal to the PC, 4-byte aligned |
| `imem_rdata` | in | 32 | Instruction word |
| `dmem_valid` | out | 1 | Data request |
| `dmem_ready` | in | 1 | Request completes in this cycle; for loads, `dmem_rdata` is valid |
| `dmem_addr` | out | 32 | Word address, bits [1:0] always 0 |
| `dmem_wmask` | out | 4 | Byte write enables; `0000` means load |
| `dmem_wdata` | out | 32 | Store data, already shifted into its byte lanes |
| `dmem_rdata` | in | 32 | Full aligned word |
| `halted` | out | 1 | Core has trapped and is stopped until reset |

With `RISCV_FORMAL` defined, the module also has the 21 `rvfi_*` outputs of section 6. Put both the ports and their logic inside `` `ifdef RISCV_FORMAL``. Use plain widths (NRET=1, XLEN=ILEN=32), so the RTL needs no riscv-formal macros.

Handshake rules, for both ports:

1. A transfer happens on a rising edge where `valid && ready`.
2. Once `valid` is high, `valid` and all request outputs stay stable until the transfer (or reset).
3. `valid` never depends on `ready`.
4. `ready` may be high in the same cycle as `valid`. `ready` without `valid` is ignored.
5. A load drives `dmem_wmask = 0`. Memory returns the whole word and the core extracts the bytes.

## 4. Microarchitecture

### 4.1 State

| Register | Width | Reset value |
|---|---|---|
| `state` | 2 | `FETCH` |
| `pc_q` | 32 | `RESET_PC` |
| `insn_q` | 32 | not reset |
| `regs[1:31]` | 31 x 32 | not reset |
| `order_q` (only under `RISCV_FORMAL`) | 64 | 0 |

A read of `x0` returns 0 through an explicit address check, and `x0` is never written.

### 4.2 State machine

| State | Outputs | Next state |
|---|---|---|
| `FETCH` | `imem_valid = !rst` | `imem_ready`: latch `insn_q`, go to `EXEC`; else stay |
| `EXEC` | `dmem_valid = !rst && mem_op` | `retire && !trap`: `FETCH`; `retire && trap`: `HALT`; else stay |
| `HALT` (and the unused encoding) | `halted = 1`, no requests | stay until `rst` |

```
mem_op = (is_load || is_store) && !trap
retire = !rst && state == EXEC && (!mem_op || dmem_ready)
```

On `retire && !trap`: write `rd` if `rd_we`, and set `pc_q <= next_pc`.
On `retire && trap`: change no register, make no memory request, and leave `pc_q` at the trapping instruction.

### 4.3 Decode

Decode all fields strictly. Anything not listed is illegal and traps.

| Instructions | opcode | Extra conditions |
|---|---|---|
| LUI | `0110111` | |
| AUIPC | `0010111` | |
| JAL | `1101111` | |
| JALR | `1100111` | funct3 = 000 |
| BEQ BNE BLT BGE BLTU BGEU | `1100011` | funct3 = 000 001 100 101 110 111 |
| LB LH LW LBU LHU | `0000011` | funct3 = 000 001 010 100 101 |
| SB SH SW | `0100011` | funct3 = 000 001 010 |
| ADDI SLTI SLTIU XORI ORI ANDI | `0010011` | funct3 = 000 010 011 100 110 111 |
| SLLI, SRLI | `0010011` | funct3 = 001, 101; funct7 = 0000000 |
| SRAI | `0010011` | funct3 = 101; funct7 = 0100000 |
| ADD SLL SLT SLTU XOR SRL OR AND | `0110011` | funct3 = 000 to 111 in order; funct7 = 0000000 |
| SUB, SRA | `0110011` | funct3 = 000, 101; funct7 = 0100000 |
| FENCE | `0001111` | funct3 = 000; executes as a no-op, other fields ignored |

FENCE.I and the whole SYSTEM opcode (ECALL, EBREAK, all CSR instructions) trap.

### 4.4 Execute

```
ea      = rs1 + imm            (I-immediate for loads, S-immediate for stores)
next_pc = JAL:          pc_q + immJ
          JALR:         (rs1 + immI) & ~1
          taken branch: pc_q + immB
          otherwise:    pc_q + 4
```

Memory lanes, with `a = ea[1:0]`:

| Access | lane mask | store data | load result |
|---|---|---|---|
| byte | `0001 << a` | `rs2 << 8*a` | `dmem_rdata >> 8*a`, low 8 bits, sign- or zero-extended |
| half | `0011 << a` | `rs2 << 8*a` | `dmem_rdata >> 8*a`, low 16 bits, sign- or zero-extended |
| word | `1111` | `rs2` | `dmem_rdata` |

### 4.5 Traps

`trap` is the OR of:

1. illegal instruction, including ECALL, EBREAK and CSR instructions;
2. halfword access with `ea[0] != 0`, or word access with `ea[1:0] != 0`;
3. `next_pc[1:0] != 0` for JAL, JALR or a **taken** branch. A branch that is not taken never traps.

A misaligned JAL or JALR must not write its link register.

## 5. Reset

- `rst` is synchronous. The first rising edge with `rst` high puts the core in its reset state; one cycle is enough.
- While `rst` is high, `imem_valid`, `dmem_valid` and `rvfi_valid` are gated to 0, because `state` is still unknown before the first edge.
- `insn_q` and `regs` are not reset. Software must not rely on register values after reset.
- Do not use `initial` blocks in the RTL.
- riscv-formal's testbench holds reset high in cycle 0 only. The first fetch is therefore in cycle 1 and the earliest retirement in cycle 2.

## 6. RVFI mapping

RVFI outputs are combinational and describe the instruction in EXEC during its `retire` cycle. Other cycles are don't-care. `rs1_val`, `rs2_val` are the register-file read values, and `lanes` is the mask from section 4.4.

| Signal | Width | Value |
|---|---|---|
| `rvfi_valid` | 1 | `retire` |
| `rvfi_order` | 64 | `order_q`, which increments on every `retire`, including a trap |
| `rvfi_insn` | 32 | `insn_q` |
| `rvfi_trap` | 1 | `trap` |
| `rvfi_halt` | 1 | `trap`, because every trap stops the core |
| `rvfi_intr` | 1 | `0`, there are no handlers |
| `rvfi_mode` | 2 | `3` (M-mode) |
| `rvfi_ixl` | 2 | `1` (XLEN 32) |
| `rvfi_rs1_addr` | 5 | `insn_q[19:15]`, always |
| `rvfi_rs2_addr` | 5 | `insn_q[24:20]`, always |
| `rvfi_rs1_rdata` | 32 | `rs1_val` (0 for x0) |
| `rvfi_rs2_rdata` | 32 | `rs2_val` (0 for x0) |
| `rvfi_rd_addr` | 5 | `insn_q[11:7]` if the instruction writes `rd` and `!trap`, else 0 |
| `rvfi_rd_wdata` | 32 | value written to `rd`; 0 if `rvfi_rd_addr == 0` |
| `rvfi_pc_rdata` | 32 | `pc_q` |
| `rvfi_pc_wdata` | 32 | `trap ? pc_q : next_pc` |
| `rvfi_mem_addr` | 32 | `{ea[31:2], 2'b00}`, same value as `dmem_addr` |
| `rvfi_mem_rmask` | 4 | `lanes` for a load with `!trap`, else 0 |
| `rvfi_mem_wmask` | 4 | `lanes` for a store with `!trap`, else 0; same value as `dmem_wmask` |
| `rvfi_mem_rdata` | 32 | `dmem_rdata`, the raw unshifted word |
| `rvfi_mem_wdata` | 32 | `dmem_wdata`, the shifted store data |

Notes:

- The register addresses are the raw instruction fields even for formats without `rs1`/`rs2`. RVFI allows this as long as the data matches the register, which it does here, and the `reg` check then covers more reads.
- The address is word-aligned because `checks.cfg` defines `RISCV_FORMAL_ALIGNED_MEM`.
- Drive RVFI from the same wires the datapath uses. Do not recompute results for RVFI, or the proof would cover the copy and not the core.

## 7. Wrapper: `proofs/wrapper.sv`

Module `rvfi_wrapper` with ports `clock`, `reset` and `` `RVFI_OUTPUTS``. It instantiates `proofchip_core`, connecting `clk` to `clock`, `rst` to `reset`, and the RVFI ports with `` `RVFI_CONN``.

- Drive `imem_ready`, `imem_rdata`, `dmem_ready` and `dmem_rdata` from separate `` `rvformal_rand_reg`` signals, so the solver picks them freely each cycle.
- Add no assumptions about data, addresses or instruction words. Free memory contents cover every real memory.
- Only under `` `ifdef RISCV_FORMAL_FAIRNESS`` (the generator defines it for `liveness`), assume bounded waiting on each port: at most 3 consecutive cycles with `valid && !ready`.

Liveness arithmetic: the trigger is a retirement in cycle 10. FETCH and EXEC then take at most 4 cycles each, so the next retirement is in cycle 18 at the latest. The check is in cycle 30.

**Do not tie `ready` high.** Retirements would then happen only in even cycles, while the `reg` check assumes one in cycle 25. That check would pass vacuously.

## 8. What the gate checks

With the frozen `checks.cfg`, the generator is configured for 44 checks: 37 `insn_*` plus `reg`, `pc_fwd`, `pc_bwd`, `liveness`, `unique`, `causal` and `cover`.

### Current result

44/44 PASS on the RTL from commit b999bc7. [proofs.md](proofs.md) records the tool versions, the assumptions, the vacuity and mutation tests, and how to reproduce the result. Any change to `rtl/` or `proofs/wrapper.sv` makes it out of date, and the gate must be run again.

- `pc_bwd` is vacuous for this core. It needs instruction N+1 to retire before instruction N, which never happens here. `pc_fwd` checks the same link between consecutive PCs and is not vacuous.
- The gate does not detect a wrong fetch address, a SYSTEM or illegal instruction that executes, or a FENCE that traps. The reviewer's extra checks in `tests/review/` cover these, but they are not part of the gate or CI.

History: the gate could not run at first, because `checks.cfg` had a `cover` depth but no `[cover]` section. Commit c9fad9b added the section.

## 9. Work split

RTL builder, `rtl/proofchip_core.v`:

1. Write the core from sections 3 to 6. Original code only.
2. Lint with and without `RISCV_FORMAL` defined (`verilator --lint-only`, plus a Yosys read).
3. Post when the port list compiles, so that the wrapper can be connected.

Proof engineer, `proofs/wrapper.sv`:

1. Write the wrapper from section 7. This needs only the port list, so it can start now.
2. Run single checks first: `insn_addi`, `insn_lb`, `insn_sb`, `insn_jalr`, `insn_beq`, `reg`, `liveness`. Then run the rest.
3. Confirm the checks are not vacuous: retirement must be reachable in the check cycles (15, 20, 25, 30) and in the trigger cycle (10).
4. Post failures with the check name and the trace. The RTL builder fixes the RTL. Never add an assumption to make a check pass.

## 10. Known limits

- The gate's proofs are bounded model checks from reset (15 to 30 cycles), not unbounded proofs.
- Not covered by any configured check: illegal-instruction trapping (`ill` has no depth), FENCE, ECALL, EBREAK, CSR trapping, reserved encodings, and agreement between RVFI and the actual memory ports (`bus_*`). The `insn_*` checks do cover misaligned-access and misaligned-jump traps. The rest is covered outside the gate, by `sim/tb_core.v` (directed tests) and by the reviewer's checks in `tests/review/`.
- Handshake rule 2 (stable requests) is not checked by riscv-formal either.
- `rvfi_mode` and `rvfi_ixl` are not checked by the configured checks.
- No interrupts, trap handler, bus-error input or byte read enables. A device with read side effects sees whole-word reads.
- At most one instruction every 2 cycles.
