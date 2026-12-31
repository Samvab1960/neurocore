import argparse, json, os, pickle, subprocess, sys
import pandas as pd

AI_DIR = os.path.abspath(os.path.dirname(__file__))
ROOT_DIR = os.path.abspath(os.path.join(AI_DIR, ".."))
sys.path.insert(0, AI_DIR)

from controller.fpga_uart import FPGATarget
from controller.verilator_sim import VerilatorSimTarget
from optimizer.ppa_optimizer import CandidatePPA, PROFILES, select_optimal_config
from scripts.collect_dataset import CLK_HZ, estimate_power_mw

def compile_c(c_path: str) -> str:
    name = os.path.splitext(os.path.basename(c_path))[0]
    subprocess.run(["make", "-C", os.path.join(ROOT_DIR, "benchmarks"), f"build/{name}.bin", f"build/{name}.hex"], check=True)
    return os.path.join(ROOT_DIR, "benchmarks", "build", f"{name}.bin")

def main():
    p = argparse.ArgumentParser(description="NeuroCore End-to-End Closed-Loop Adaptive Execution")
    p.add_argument("--benchmark", required=True)
    p.add_argument("--mode", choices=["real", "sim"], default="real")
    p.add_argument("--port", default="COM3")
    p.add_argument("--baud", type=int, default=115200)
    p.add_argument("--profile", choices=list(PROFILES.keys()), default="performance")
    p.add_argument("--max_time_us", type=float, default=None)
    p.add_argument("--max_area_um2", type=float, default=None)
    args = p.parse_args()

    bin_path = compile_c(args.benchmark)
    area_map = json.load(open(os.path.join(AI_DIR, "data", "hardware_area.json")))
    rf = pickle.load(open(os.path.join(AI_DIR, "models", "rf_cpi_model.pkl"), "rb"))
    meta = json.load(open(os.path.join(AI_DIR, "models", "rf_model_meta.json")))

    target = FPGATarget(port=args.port, baud=args.baud) if args.mode == "real" else VerilatorSimTarget()
    target.connect()
    try:
        target.load_program(bin_path)
        target.set_config(0)
        base = target.run_and_measure(0)
        ret = max(base.retired_instructions, 1)
        br = max(base.branch_count, 1)
        b_rate, m_rate = base.branch_count / ret, (base.load_count + base.store_count) / ret

        cands = []
        for cfg in [0, 1, 2]:
            a = area_map[str(cfg)]
            row = {
                "config_id": cfg, "branch_ratio": b_rate,
                "load_ratio": base.load_count / ret, "store_ratio": base.store_count / ret,
                "stall_ratio": base.stall_cycles / ret, "base_cpi": base.cpi,
                "base_mispred_rate": base.branch_mispredicts / br,
                "gate_equivalents": a["gate_equivalents"],
            }
            pred_cpi = float(rf.predict(pd.DataFrame([row])[meta["features"]])[0])
            pred_cycles = pred_cpi * base.retired_instructions
            pred_time_us = round((pred_cycles / CLK_HZ) * 1e6, 2)
            est_pwr = estimate_power_mw(a["gate_equivalents"], 1.0 / pred_cpi, b_rate, m_rate)
            cands.append(CandidatePPA(cfg, a["name"], round(pred_cpi, 4), pred_time_us, est_pwr, a["estimated_core_area_um2"], a["gate_equivalents"]))

        best = select_optimal_config(cands, args.profile, args.max_time_us, args.max_area_um2)
        print(f"\n=== ML PPA Predictions & Optimizer ({args.profile.upper()}) ===")
        for c in cands:
            tag = " <-- SELECTED" if c.config_id == best.config_id else ""
            par = " [Pareto]" if c.pareto_optimal else ""
            print(f"  cfg={c.config_id} ({c.name:26s}) | pred_CPI={c.pred_cpi:.3f} | T={c.pred_time_us:6.1f}us | P={c.est_power_mw:5.2f}mW | Area={c.area_um2:7.1f}um2 | J={c.score:.3f}{par}{tag}")

        target.set_config(best.config_id)
        adap = target.run_and_measure(best.config_id)
        t_base = (base.cycles / CLK_HZ) * 1e6
        t_adap = (adap.cycles / CLK_HZ) * 1e6
        speedup_pct = ((t_base - t_adap) / t_base) * 100.0

        print(f"\n=== Measured Hardware Comparison ({args.mode.upper()} MODE) ===")
        print(f"  Baseline (cfg=0) : cycles={base.cycles:6d} | CPI={base.cpi:.3f} | time={t_base:7.2f}us | mispred={base.branch_mispredicts:4d} | ret={base.return_value}")
        print(f"  Adaptive (cfg={best.config_id}) : cycles={adap.cycles:6d} | CPI={adap.cpi:.3f} | time={t_adap:7.2f}us | mispred={adap.branch_mispredicts:4d} | ret={adap.return_value}")
        print(f"  Execution-Time Reduction : {speedup_pct:+.2f}%")
    finally:
        target.close()

if __name__ == "__main__":
    main()
