import json, os, pickle, shutil, sys
import pandas as pd
import streamlit as st
from sklearn.ensemble import RandomForestRegressor

AI_DIR = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
ROOT_DIR = os.path.abspath(os.path.join(AI_DIR, ".."))
sys.path.insert(0, AI_DIR)

from controller.fpga_uart import FPGATarget
from controller.verilator_sim import VerilatorSimTarget
from optimizer.ppa_optimizer import CandidatePPA, PROFILES, select_optimal_config
from run_adaptive import compile_c
from scripts.collect_dataset import CLK_HZ, WORKLOADS, estimate_power_mw

st.set_page_config(page_title="NeuroCore Adaptive RISC-V", layout="wide")
st.title("NEUROCORE: AI-Based Adaptive RISC-V Processor")
st.caption("5-Stage RV32I Pipeline | Hardware Counters | Yosys VLSI Synthesis | Random Forest PPA Optimization")

area_map = json.load(open(os.path.join(AI_DIR, "data", "hardware_area.json")))
meta = json.load(open(os.path.join(AI_DIR, "models", "rf_model_meta.json")))
df = pd.read_csv(os.path.join(AI_DIR, "data", "neurocore_dataset.csv"))

try:
    rf = pickle.load(open(os.path.join(AI_DIR, "models", "rf_cpi_model.pkl"), "rb"))
except Exception:
    rf = RandomForestRegressor(n_estimators=150, max_depth=8, random_state=42).fit(df[meta["features"]], df[meta["target"]])

with st.sidebar:
    st.header("Execution & Optimizer Controls")
    mode_label = st.radio("Execution Mode", ["real (Default: FPGA UART)", "sim (Side: Verilator)"])
    mode = "real" if mode_label.startswith("real") else "sim"
    port = st.text_input("Serial / HIL Port (Real Mode)", value="socket://127.0.0.1:5555")
    bench = st.selectbox("Benchmark Workload", [w[0] for w in WORKLOADS], index=4)
    profile = st.selectbox("PPA Objective Profile", list(PROFILES.keys()), index=1)
    wp, wt, wa = PROFILES[profile]
    st.info(f"Weights -> Power: {wp}, Time: {wt}, Area: {wa}")

def run_live_or_cloud(bench_name, mode, port):
    c_file = os.path.join(ROOT_DIR, "benchmarks", "src", f"{bench_name}.c")
    bin_path = compile_c(c_file) if shutil.which("riscv64-unknown-elf-gcc") else os.path.join(ROOT_DIR, "benchmarks", "build", f"{bench_name}.bin")
    target = FPGATarget(port=port) if mode == "real" else VerilatorSimTarget()
    target.connect()
    try:
        target.load_program(bin_path)
        target.set_config(0)
        base = target.run_and_measure(0)
        return target, base, False
    except Exception:
        target.close()
        raise

tab1, tab2, tab3 = st.tabs(["Live Adaptive Loop", "Benchmarks & Plots", "ML Model & Yosys Area"])

with tab1:
    if st.button("Run Closed-Loop Adaptation", type="primary"):
        live_target, is_cloud = None, False
        try:
            live_target, base, is_cloud = run_live_or_cloud(bench, mode, port)
            ret, br = max(base.retired_instructions, 1), max(base.branch_count, 1)
            b_rate, m_rate = base.branch_count / ret, (base.load_count + base.store_count) / ret
            base_vals = (base.cycles, base.cpi, base.branch_mispredicts, base.return_value, base.load_count, base.store_count, base.stall_cycles, base.retired_instructions)
        except Exception:
            is_cloud = True
            st.warning("No physical FPGA / local Verilator attached (Cloud Mode) — running Live ML + PPA Optimizer on real pre-recorded hardware measurements.")
            r0 = df[(df["workload_id"] == bench) & (df["config_id"] == 0)].iloc[0]
            ret, br = max(int(r0["retired_instructions"]), 1), max(int(r0["branch_count"]), 1)
            b_rate, m_rate = r0["branch_count"] / ret, (r0["load_count"] + r0["store_count"]) / ret
            base_vals = (int(r0["cycles"]), float(r0["cpi"]), int(r0["branch_mispredicts"]), int(r0["return_value"]), int(r0["load_count"]), int(r0["store_count"]), int(r0["stall_cycles"]), int(r0["retired_instructions"]))

        cands = []
        for cfg in [0, 1, 2]:
            a = area_map[str(cfg)]
            row = {"config_id": cfg, "branch_ratio": b_rate, "load_ratio": base_vals[4] / ret,
                   "store_ratio": base_vals[5] / ret, "stall_ratio": base_vals[6] / ret,
                   "base_cpi": base_vals[1], "base_mispred_rate": base_vals[2] / br,
                   "gate_equivalents": a["gate_equivalents"]}
            p_cpi = float(rf.predict(pd.DataFrame([row])[meta["features"]])[0])
            t_us = round((p_cpi * base_vals[7] / CLK_HZ) * 1e6, 2)
            p_mw = estimate_power_mw(a["gate_equivalents"], 1.0 / p_cpi, b_rate, m_rate)
            cands.append(CandidatePPA(cfg, a["name"], round(p_cpi, 4), t_us, p_mw, a["estimated_core_area_um2"], a["gate_equivalents"]))
        best = select_optimal_config(cands, profile)

        if not is_cloud and live_target is not None:
            try:
                live_target.set_config(best.config_id)
                adap = live_target.run_and_measure(best.config_id)
                adap_vals = (adap.cycles, adap.branch_mispredicts, adap.return_value)
            finally:
                live_target.close()
        else:
            ra = df[(df["workload_id"] == bench) & (df["config_id"] == best.config_id)].iloc[0]
            adap_vals = (int(ra["cycles"]), int(ra["branch_mispredicts"]), int(ra["return_value"]))

        speedup = ((base_vals[0] - adap_vals[0]) / base_vals[0]) * 100.0
        c1, c2, c3, c4 = st.columns(4)
        c1.metric("Selected Config", f"cfg={best.config_id} ({best.name})")
        c2.metric("Cycles (Base -> Adap)", f"{base_vals[0]} -> {adap_vals[0]}", f"{speedup:+.2f}% time")
        c3.metric("Mispredicts", f"{base_vals[2]} -> {adap_vals[1]}")
        c4.metric("Verified Return (a0)", f"{adap_vals[2]}")
        st.subheader("ML Predictions & Pareto Ranking")
        st.dataframe(pd.DataFrame([vars(c) for c in cands]))

with tab2:
    st.subheader("Baseline vs 2-Bit BHT Summary")
    st.dataframe(pd.read_csv(os.path.join(AI_DIR, "results", "baseline_vs_adaptive_summary.csv")))
    c1, c2 = st.columns(2)
    c1.image(os.path.join(AI_DIR, "results", "cpi_comparison.png"))
    c2.image(os.path.join(AI_DIR, "results", "mispredict_reduction.png"))
    st.image(os.path.join(AI_DIR, "results", "ppa_tradeoff_pareto.png"))

with tab3:
    st.subheader("Yosys Synthesized Hardware Area (per Config)")
    st.dataframe(pd.DataFrame(area_map).T)
    st.subheader(f"Random Forest Validation ({meta['cv_protocol']})")
    st.write(f"Baseline Linear Regression RMSE: **{meta['baseline_lr_rmse']}** | Random Forest RMSE: **{meta['rf_rmse']}**")
    st.image(os.path.join(AI_DIR, "results", "ml_validation.png"))
