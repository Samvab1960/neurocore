import argparse, json, os, subprocess, sys
import pandas as pd

AI_DIR = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
ROOT_DIR = os.path.abspath(os.path.join(AI_DIR, ".."))
sys.path.insert(0, AI_DIR)

from controller.fpga_uart import FPGATarget
from controller.verilator_sim import VerilatorSimTarget

WORKLOADS = [
    ("matmul",       "arithmetic"),
    ("alu_chain",    "arithmetic"),
    ("dot_product",  "arithmetic"),
    ("branch_heavy", "control"),
    ("quicksort",    "sorting"),
    ("bubble_sort",  "sorting"),
    ("mem_walk",     "memory"),
    ("crc_loop",     "embedded"),
]
CLK_HZ = 27_000_000.0

def estimate_power_mw(gate_equiv: float, ipc: float, branch_rate: float, mem_rate: float) -> float:
    # Activity-weighted dynamic + static proxy from real Yosys GE and hardware counters (27 MHz, 1.2V)
    alpha_eff = 0.12 + 0.18 * ipc + 0.08 * branch_rate + 0.10 * mem_rate
    p_dyn_mw = 0.00018 * gate_equiv * alpha_eff * (CLK_HZ / 1e6)
    p_stat_mw = 0.00004 * gate_equiv
    return round(p_dyn_mw + p_stat_mw, 3)

def main():
    p = argparse.ArgumentParser(description="Collect NeuroCore Real Benchmark Dataset")
    p.add_argument("--mode", choices=["real", "sim"], default="real")
    p.add_argument("--port", default="COM3")
    p.add_argument("--baud", type=int, default=115200)
    args = p.parse_args()

    subprocess.run(["make", "-C", os.path.join(ROOT_DIR, "benchmarks")], check=True)
    area_map = json.load(open(os.path.join(AI_DIR, "data", "hardware_area.json")))

    target = FPGATarget(port=args.port, baud=args.baud) if args.mode == "real" else VerilatorSimTarget()
    target.connect()
    rows = []
    try:
        for wname, wfam in WORKLOADS:
            bin_path = os.path.join(ROOT_DIR, "benchmarks", "build", f"{wname}.bin")
            target.load_program(bin_path)
            base = None
            for cfg in [0, 1, 2]:
                target.set_config(cfg)
                m = target.run_and_measure(cfg)
                a = area_map[str(cfg)]
                ret = max(m.retired_instructions, 1)
                br = max(m.branch_count, 1)
                b_rate = m.branch_count / ret
                m_rate = (m.load_count + m.store_count) / ret
                p_mw = estimate_power_mw(a["gate_equivalents"], m.ipc, b_rate, m_rate)
                t_us = round((m.cycles / CLK_HZ) * 1e6, 2)
                if cfg == 0:
                    base = {
                        "base_cpi": round(m.cpi, 5),
                        "branch_ratio": round(b_rate, 5),
                        "load_ratio": round(m.load_count / ret, 5),
                        "store_ratio": round(m.store_count / ret, 5),
                        "stall_ratio": round(m.stall_cycles / ret, 5),
                        "base_mispred_rate": round(m.branch_mispredicts / br, 5),
                    }
                row = {
                    "workload_id": wname, "workload_family": wfam, "config_id": cfg,
                    "cycles": m.cycles, "retired_instructions": m.retired_instructions,
                    "stall_cycles": m.stall_cycles, "branch_count": m.branch_count,
                    "branch_mispredicts": m.branch_mispredicts,
                    "load_count": m.load_count, "store_count": m.store_count,
                    "cpi": round(m.cpi, 5), "ipc": round(m.ipc, 5),
                    "exec_time_us": t_us, "comb_cells": a["comb_cells"],
                    "ff_cells": a["ff_cells"], "gate_equivalents": a["gate_equivalents"],
                    "area_um2": a["estimated_core_area_um2"], "estimated_power_mw": p_mw,
                    "return_value": m.return_value, **base
                }
                rows.append(row)
                print(f"[{wname:12s} | cfg={cfg}] cycles={m.cycles:6d} cpi={m.cpi:.3f} mispred={m.branch_mispredicts:4d} ret={m.return_value}")
    finally:
        target.close()

    out_csv = os.path.join(AI_DIR, "data", "neurocore_dataset.csv")
    pd.DataFrame(rows).to_csv(out_csv, index=False)
    print(f"\nSaved {len(rows)} real experimental rows to {out_csv}")

if __name__ == "__main__":
    main()
