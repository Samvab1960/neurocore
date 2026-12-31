import json, os
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np
import pandas as pd
from sklearn.ensemble import RandomForestRegressor
from sklearn.model_selection import GroupKFold

AI_DIR = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
RES_DIR = os.path.join(AI_DIR, "results")
os.makedirs(RES_DIR, exist_ok=True)

df = pd.read_csv(os.path.join(AI_DIR, "data", "neurocore_dataset.csv"))
meta = json.load(open(os.path.join(AI_DIR, "models", "rf_model_meta.json")))
df["mispred_rate_pct"] = 100.0 * df["branch_mispredicts"] / df["branch_count"].clip(lower=1)

# 1. Summary Table: Baseline (cfg=0) vs 2-Bit BHT (cfg=1)
b0 = df[df["config_id"] == 0].set_index("workload_id")
b1 = df[df["config_id"] == 1].set_index("workload_id")
summary = pd.DataFrame({
    "workload_family": b0["workload_family"],
    "retired_inst": b0["retired_instructions"],
    "base_cycles": b0["cycles"],
    "bht_cycles": b1["cycles"],
    "base_cpi": b0["cpi"],
    "bht_cpi": b1["cpi"],
    "time_reduction_pct": ((b0["exec_time_us"] - b1["exec_time_us"]) / b0["exec_time_us"] * 100.0).round(2),
    "mispred_reduction_pct": ((b0["branch_mispredicts"] - b1["branch_mispredicts"]) / b0["branch_mispredicts"].clip(lower=1) * 100.0).round(2),
})
summary.to_csv(os.path.join(RES_DIR, "baseline_vs_adaptive_summary.csv"))
print("=== Baseline (cfg=0) vs 2-Bit BHT (cfg=1) Summary ===")
print(summary.to_string())

# 2. CPI Comparison Bar Chart
piv_cpi = df.pivot(index="workload_id", columns="config_id", values="cpi")
ax = piv_cpi.plot(kind="bar", figsize=(10, 4.5), width=0.75)
ax.set_title("RV32I Pipeline CPI Across Configurations (Measured)")
ax.set_ylabel("Cycles Per Instruction (CPI)")
ax.set_xlabel("Benchmark Workload")
ax.legend(["0: Static NT", "1: 2-Bit BHT + BTB", "2: BTFN + BTB"])
plt.xticks(rotation=25, ha="right"); plt.grid(axis="y", alpha=0.3); plt.tight_layout()
plt.savefig(os.path.join(RES_DIR, "cpi_comparison.png"), dpi=200); plt.close()

# 3. Misprediction Rate Bar Chart
piv_mp = df.pivot(index="workload_id", columns="config_id", values="mispred_rate_pct")
ax = piv_mp.plot(kind="bar", figsize=(10, 4.5), width=0.75)
ax.set_title("Branch Misprediction Rate (%) Across Configurations")
ax.set_ylabel("Misprediction Rate (%)")
ax.set_xlabel("Benchmark Workload")
ax.legend(["0: Static NT", "1: 2-Bit BHT + BTB", "2: BTFN + BTB"])
plt.xticks(rotation=25, ha="right"); plt.grid(axis="y", alpha=0.3); plt.tight_layout()
plt.savefig(os.path.join(RES_DIR, "mispredict_reduction.png"), dpi=200); plt.close()

# 4. PPA Trade-off Plot (Area vs Execution Time for Branch & Sorting Workloads)
fig, ax = plt.subplots(figsize=(7, 4.5))
for wname, marker in [("branch_heavy", "o"), ("quicksort", "s"), ("dot_product", "^")]:
    sub = df[df["workload_id"] == wname].sort_values("area_um2")
    ax.plot(sub["area_um2"] / 1000.0, sub["exec_time_us"], marker=marker, label=wname, linewidth=2)
    for _, r in sub.iterrows():
        ax.annotate(f"cfg={int(r['config_id'])}", (r["area_um2"]/1000.0, r["exec_time_us"]), textcoords="offset points", xytext=(5, 4), fontsize=8)
ax.set_title("PPA Trade-Off: Yosys Core Area vs. Execution Time (27 MHz)")
ax.set_xlabel("Synthesized Core Area (x1000 um^2)")
ax.set_ylabel("Execution Time (us)")
ax.legend(); ax.grid(True, alpha=0.3); plt.tight_layout()
plt.savefig(os.path.join(RES_DIR, "ppa_tradeoff_pareto.png"), dpi=200); plt.close()

# 5. Held-Out GroupKFold ML Validation & Feature Importances
X, y, groups = df[meta["features"]], df["cpi"], df["workload_family"]
gkf = GroupKFold(n_splits=min(5, len(np.unique(groups))))
oof = np.zeros_like(y, dtype=float)
for tr, te in gkf.split(X, y, groups):
    m = RandomForestRegressor(n_estimators=150, max_depth=8, random_state=42).fit(X.iloc[tr], y.iloc[tr])
    oof[te] = m.predict(X.iloc[te])

fig, (ax1, ax2) = plt.subplots(1, 2, figsize=(11, 4.2))
ax1.scatter(y, oof, c=df["config_id"], cmap="viridis", s=60, edgecolors="k")
lims = [min(y.min(), oof.min()) - 0.03, max(y.max(), oof.max()) + 0.03]
ax1.plot(lims, lims, "r--", label="Ideal (y=x)")
ax1.set_title(f"Held-Out GroupKFold CPI (RMSE={meta['rf_rmse']:.4f})")
ax1.set_xlabel("Measured CPI"); ax1.set_ylabel("Predicted CPI"); ax1.legend(); ax1.grid(True, alpha=0.3)

imp = pd.Series(meta["feature_importances"]).sort_values()
imp.plot(kind="barh", ax=ax2, color="#2b6cb0")
ax2.set_title("Random Forest Feature Importances")
ax2.set_xlabel("Importance"); ax2.grid(axis="x", alpha=0.3)
plt.tight_layout(); plt.savefig(os.path.join(RES_DIR, "ml_validation.png"), dpi=200); plt.close()
print(f"\nSaved 4 PNG plots and summary CSV to {RES_DIR}")
