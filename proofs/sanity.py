#!/usr/bin/env python3
"""Sanity checks on the proofs themselves. This is NOT the gate.

  proofs/sanity.py cover    Are the generated checks non-vacuous? Each check is
                            re-run in cover mode: its check cycle, and the
                            conditions guarding its assertions, must be reachable.
  proofs/sanity.py mutate   Does the gate notice bugs? Runs an unmodified copy of
                            contracts/run-proofs.sh on deliberately broken copies
                            of the core and lists the checks that fail.

Run contracts/run-proofs.sh first. Everything is written below build/sanity/.
"""
import os
import re
import shutil
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RVF = ROOT / "build/riscv-formal"
CHECKS = RVF / "cores/proofchip/checks"
OUT = ROOT / "build/sanity"
PARALLEL_MUTANTS = 4

# name: (original text, broken text, checks of which at least one must FAIL).
# An empty set means the gate is known not to see this bug (docs/proofs.md).
MUTANTS = {
    "sra_logical": ("$signed(rs1_val) >>> shamt", "rs1_val >> shamt",
                    {"insn_sra_ch0", "insn_srai_ch0"}),
    "bltu_signed": ("default: branch_cond = (rs1_val < rs2_val);",
                    "default: branch_cond = ($signed(rs1_val) < $signed(rs2_val));",
                    {"insn_bltu_ch0", "insn_bgeu_ch0"}),
    "lb_zero_extend": ("load_shifted[7]  && !funct3[2]", "1'b0", {"insn_lb_ch0"}),
    "jalr_keeps_bit0": ("{jalr_target[31:1], 1'b0}", "jalr_target", {"insn_jalr_ch0"}),
    "half_misalign_ok": ("(size_half && ea[0]) || ", "",
                         {"insn_lh_ch0", "insn_lhu_ch0", "insn_sh_ch0"}),
    "jump_misalign_ok": ("(next_pc[1:0] != 2'b00)", "1'b0",
                         {"insn_jal_ch0", "insn_jalr_ch0"}),
    # The next three are invisible in any single retirement.
    "x31_write_lost": ("if (retire && rd_we)", "if (retire && rd_we && rd_addr != 5'd31)",
                       {"reg_ch0"}),
    "pc_update_wrong": ("pc_q  <= next_pc;", "pc_q  <= next_pc ^ 32'd8;",
                        {"pc_fwd_ch0"}),
    "sticks_after_store": ("state <= FETCH;\n                            pc_q",
                           "state <= is_store ? 2'd3 : FETCH;\n                            pc_q",
                           {"liveness_ch0"}),
    "order_frozen": ("order_q <= order_q + 64'd1;", "order_q <= order_q;", {"unique_ch0"}),
    "order_swapped": ("= order_q;", "= order_q ^ 64'd1;", {"causal_ch0"}),
    "never_retires": ("wire retire = !rst &&", "wire retire = 1'b0 &&", {"cover"}),
    # Known gaps.
    "ecall_is_nop": ("wire legal  = ", "wire legal  = (insn_q == 32'h00000073) || ", set()),
    "fence_traps": ("is_store || is_fence ||", "is_store ||", set()),
    "imem_addr_wrong": ("assign imem_addr  = pc_q;", "assign imem_addr  = ~pc_q;", set()),
}


# pc_bwd only compares PCs when instruction N+1 retires BEFORE instruction N. An
# in-order core with one retirement per cycle never does that, so its pass says
# nothing about this core. pc_fwd proves the same PC link in the other direction.
KNOWN_VACUOUS = {"pc_bwd_ch0"}


def cover_one(sby):
    text = sby.read_text()
    is_insn = sby.stem.startswith("insn_")
    if "mode cover" not in text:
        text = text.replace("mode bmc", "mode cover")
        text = re.sub(r"^(expect|skip|append) .*\n", "", text, flags=re.M)
        # Instruction checks already contain covers for "this instruction retires
        # in the check cycle". They also hold assertions that cannot apply to
        # them (store asserts for ADD), so those are dropped, not converted.
        action = "-assert -remove" if is_insn else "-assert2cover"
        text = text.replace("chformal -early", f"chformal {action}\nchformal -early")
    work = OUT / "cover"
    (work / sby.name).write_text(text)
    subprocess.run(["sby", "-f", sby.name], cwd=work, capture_output=True)
    log = (work / sby.stem / "logfile.txt").read_text()
    status = (work / sby.stem / "status").read_text().split()[0]
    reached = len(re.findall(r"Reached cover statement", log))
    return sby.stem, status, reached, re.findall(r"Unreached cover statement.*", log)


def cover():
    work = OUT / "cover"
    shutil.rmtree(work, ignore_errors=True)
    work.mkdir(parents=True)
    files = sorted(CHECKS.glob("*.sby"))
    if not files:
        sys.exit("no generated checks: run contracts/run-proofs.sh first")
    bad = vacuous = 0
    with ThreadPoolExecutor(8) as pool:
        for name, status, reached, missed in pool.map(cover_one, files):
            good = status == "PASS" and reached > 0
            known = name in KNOWN_VACUOUS and status == "FAIL" and reached == 0
            vacuous += not good
            bad += good if name in KNOWN_VACUOUS else not good
            print(f"{name:18} {status:8} reached {reached}",
                  "(known, see KNOWN_VACUOUS)" if known else "", *missed)
    print(f"non-vacuous: {len(files) - vacuous}/{len(files)}, unexpected: {bad}")
    return bad == 0


def mutate_one(job):
    """Run the gate on one mutant; return (as expected?, report line)."""
    name, (old, new, expected) = job
    source = (ROOT / "rtl/proofchip_core.v").read_text()
    if old and source.count(old) != 1:
        return False, f"{name:20} ERROR pattern matches {source.count(old)} times"
    tree = OUT / "mutant" / name
    shutil.rmtree(tree, ignore_errors=True)
    (tree / "build").mkdir(parents=True)
    shutil.copytree(ROOT / "contracts", tree / "contracts")
    shutil.copytree(ROOT / "rtl", tree / "rtl")
    (tree / "proofs").mkdir()
    shutil.copy(ROOT / "proofs/wrapper.sv", tree / "proofs")
    subprocess.run(["git", "clone", "-q", "--no-checkout", str(RVF),
                    str(tree / "build/riscv-formal")], check=True)
    if old:
        (tree / "rtl/proofchip_core.v").write_text(source.replace(old, new))
    # Share the CPUs between the mutants instead of oversubscribing them.
    jobs = max(1, (os.cpu_count() or 1) // PARALLEL_MUTANTS)
    subprocess.run(["contracts/run-proofs.sh", str(jobs), "bitwuzla"], cwd=tree,
                   capture_output=True)
    status = tree / "build/proof-status.txt"
    rows = [r.split() for r in status.read_text().splitlines()] if status.exists() else []
    failed = {n for n, s in rows if s == "FAIL"}
    # ERROR is a legitimate result when a mutant makes a check's assumptions
    # unsatisfiable, but only counts if an expected check really FAILs too.
    broken = {n for n, s in rows if s not in ("PASS", "FAIL")}
    if not rows or (broken and not (expected and failed & expected)):
        verdict, ok = f"ERROR {len(rows)} checks, no verdict from {sorted(broken)}", False
    elif expected is None:
        verdict, ok = ("control passes", True) if not failed else ("CONTROL FAILS", False)
    elif expected:
        ok = bool(failed & expected)
        verdict = "caught" if ok else "MISSED"
    else:
        ok = not failed
        verdict = "not caught (known gap)" if ok else "caught (gap closed, update docs)"
    line = f"{name:20} {verdict}: {len(failed)} FAIL {sorted(failed)}"
    return ok, line + (f", {len(broken)} ERROR" if broken else "")


def mutate():
    # "none" is the control: an unmodified copy must pass everything.
    jobs = {"none": ("", "", None), **MUTANTS}
    good = True
    with ThreadPoolExecutor(PARALLEL_MUTANTS) as pool:
        for ok, line in pool.map(mutate_one, jobs.items()):
            good &= ok
            print(line, flush=True)
    return good


if __name__ == "__main__":
    modes = {"cover": cover, "mutate": mutate}
    if len(sys.argv) != 2 or sys.argv[1] not in modes:
        sys.exit(__doc__)
    sys.exit(0 if modes[sys.argv[1]]() else 1)
