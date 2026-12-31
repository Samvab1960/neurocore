import json, os, re, subprocess

YS_TEMPLATE = """
read_verilog -sv -Ineurocore_rtl \\
  eda/ram_macro.sv \\
  neurocore_rtl/top_neurocore.sv \\
  neurocore_rtl/register_file.sv \\
  neurocore_rtl/decoder.sv \\
  neurocore_rtl/alu.sv \\
  neurocore_rtl/branch_unit.sv \\
  neurocore_rtl/forwarding_unit.sv \\
  neurocore_rtl/hazard_unit.sv \\
  neurocore_rtl/performance_counters.sv \\
  neurocore_rtl/config_registers.sv

{chparam_cmd}
synth -top top_neurocore -flatten
abc -g AND,NAND,OR,NOR,XOR,XNOR,MUX
opt_clean
stat
"""

NAMES = {
    0: "Static Always-Not-Taken",
    1: "2-Bit Saturating BHT + BTB",
    2: "BTFN + BTB",
    -1: "Full Adaptive Core (Runtime 0/1/2)",
}

def parse_stat(log_text: str):
    marker = "=== top_neurocore ==="
    section = log_text.split(marker)[-1] if marker in log_text else log_text
    m_cells = re.search(r"Number of cells:\s+(\d+)", section)
    total_cells = int(m_cells.group(1)) if m_cells else 0
    ff_cells, comb_cells = 0, 0
    for line in section.splitlines():
        m = re.match(r"^\s+\$_([A-Z0-9_]+)_\s+(\d+)", line)
        if m:
            if "DFF" in m.group(1):
                ff_cells += int(m.group(2))
            else:
                comb_cells += int(m.group(2))
    ge = comb_cells + 4.5 * ff_cells
    return {
        "total_yosys_cells": total_cells,
        "comb_cells": comb_cells,
        "ff_cells": ff_cells,
        "gate_equivalents": round(ge, 1),
        "estimated_core_area_um2": round(ge * 3.7, 1),
    }

def main():
    os.makedirs("neurocore_ai/data", exist_ok=True)
    results = {}
    for cfg in [0, 1, 2, -1]:
        chp = "" if cfg == -1 else f"chparam -set FIXED_CFG {cfg} top_neurocore"
        ys = f"eda/_tmp_cfg_{cfg}.ys"
        open(ys, "w").write(YS_TEMPLATE.format(chparam_cmd=chp))
        print(f"Synthesizing FIXED_CFG={cfg} ({NAMES[cfg]})...")
        p = subprocess.run(["yosys", "-s", ys], capture_output=True, text=True)
        if p.returncode != 0:
            print(p.stderr); raise RuntimeError(f"Yosys failed on {cfg}")
        os.remove(ys)
        s = parse_stat(p.stdout); s["name"] = NAMES[cfg]; results[str(cfg)] = s
        print(f"  -> Comb={s['comb_cells']}, FFs={s['ff_cells']}, GE={s['gate_equivalents']}, Area={s['estimated_core_area_um2']} um^2")
    open("neurocore_ai/data/hardware_area.json", "w").write(json.dumps(results, indent=2))
    print("Saved neurocore_ai/data/hardware_area.json")

if __name__ == "__main__":
    main()
