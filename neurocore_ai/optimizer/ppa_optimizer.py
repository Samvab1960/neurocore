from dataclasses import dataclass
from typing import Dict, List, Optional

PROFILES: Dict[str, tuple] = {
    "balanced":    (0.34, 0.33, 0.33), # (w_power, w_time, w_area)
    "performance": (0.10, 0.80, 0.10),
    "low_power":   (0.75, 0.15, 0.10),
    "low_area":    (0.15, 0.15, 0.70),
}

@dataclass
class CandidatePPA:
    config_id: int
    name: str
    pred_cpi: float
    pred_time_us: float
    est_power_mw: float
    area_um2: float
    gate_equivalents: float
    score: float = 0.0
    feasible: bool = True
    pareto_optimal: bool = False

def _norm(vals: List[float]) -> List[float]:
    lo, hi = min(vals), max(vals)
    if hi - lo < 1e-12:
        return [0.0 for _ in vals]
    return [(v - lo) / (hi - lo) for v in vals]

def select_optimal_config(
    candidates: List[CandidatePPA],
    profile: str = "balanced",
    max_time_us: Optional[float] = None,
    max_area_um2: Optional[float] = None,
) -> CandidatePPA:
    wp, wt, wa = PROFILES[profile]
    p_norm = _norm([c.est_power_mw for c in candidates])
    t_norm = _norm([c.pred_time_us for c in candidates])
    a_norm = _norm([c.area_um2 for c in candidates])

    for i, c in enumerate(candidates):
        c.score = round(wp * p_norm[i] + wt * t_norm[i] + wa * a_norm[i], 4)
        c.feasible = True
        if max_time_us is not None and c.pred_time_us > max_time_us:
            c.feasible = False
        if max_area_um2 is not None and c.area_um2 > max_area_um2:
            c.feasible = False

        # Pareto dominance check across (est_power_mw, pred_time_us, area_um2)
        dominated = False
        for o in candidates:
            if o.config_id == c.config_id:
                continue
            le_all = (o.est_power_mw <= c.est_power_mw and o.pred_time_us <= c.pred_time_us and o.area_um2 <= c.area_um2)
            lt_one = (o.est_power_mw < c.est_power_mw or o.pred_time_us < c.pred_time_us or o.area_um2 < c.area_um2)
            if le_all and lt_one:
                dominated = True
                break
        c.pareto_optimal = not dominated

    feasible = [c for c in candidates if c.feasible]
    if not feasible:
        raise RuntimeError("No candidate configuration satisfies the specified timing/area constraints!")
    return min(feasible, key=lambda c: c.score)
