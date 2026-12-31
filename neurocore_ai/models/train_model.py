import json, os, pickle, sys
import numpy as np
import pandas as pd
from sklearn.ensemble import RandomForestRegressor
from sklearn.linear_model import LinearRegression
from sklearn.metrics import mean_absolute_error, root_mean_squared_error
from sklearn.model_selection import GroupKFold

AI_DIR = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
FEATURES = [
    "config_id", "branch_ratio", "load_ratio", "store_ratio",
    "stall_ratio", "base_cpi", "base_mispred_rate", "gate_equivalents"
]
TARGET = "cpi"

def eval_group_cv(model, X, y, groups):
    gkf = GroupKFold(n_splits=min(5, len(np.unique(groups))))
    preds = np.zeros_like(y, dtype=float)
    for tr, te in gkf.split(X, y, groups):
        model.fit(X.iloc[tr], y.iloc[tr])
        preds[te] = model.predict(X.iloc[te])
    mae = mean_absolute_error(y, preds)
    rmse = root_mean_squared_error(y, preds)
    return mae, rmse

def main():
    csv_path = os.path.join(AI_DIR, "data", "neurocore_dataset.csv")
    df = pd.read_csv(csv_path)
    X, y, groups = df[FEATURES], df[TARGET], df["workload_family"]

    lr_mae, lr_rmse = eval_group_cv(LinearRegression(), X, y, groups)
    rf = RandomForestRegressor(n_estimators=150, max_depth=8, random_state=42)
    rf_mae, rf_rmse = eval_group_cv(rf, X, y, groups)

    print("=== GroupKFold Held-Out Workload Evaluation (Zero Data Leakage) ===")
    print(f"Linear Regression Baseline : MAE = {lr_mae:.4f} CPI | RMSE = {lr_rmse:.4f} CPI")
    print(f"Random Forest Regressor    : MAE = {rf_mae:.4f} CPI | RMSE = {rf_rmse:.4f} CPI")

    rf.fit(X, y)
    model_path = os.path.join(AI_DIR, "models", "rf_cpi_model.pkl")
    with open(model_path, "wb") as f:
        pickle.dump(rf, f)

    meta = {
        "features": FEATURES,
        "target": TARGET,
        "num_rows": len(df),
        "cv_protocol": "GroupKFold(workload_family)",
        "baseline_lr_mae": round(lr_mae, 5),
        "baseline_lr_rmse": round(lr_rmse, 5),
        "rf_mae": round(rf_mae, 5),
        "rf_rmse": round(rf_rmse, 5),
        "feature_importances": {k: round(float(v), 4) for k, v in zip(FEATURES, rf.feature_importances_)},
    }
    meta_path = os.path.join(AI_DIR, "models", "rf_model_meta.json")
    json.dump(meta, open(meta_path, "w"), indent=2)
    print(f"Saved trained model to {model_path}")
    print("Feature importances:", meta["feature_importances"])

if __name__ == "__main__":
    main()
