import argparse
import os
import subprocess
import sys
from controller.fpga_uart import FPGATarget
from controller.verilator_sim import VerilatorSimTarget

def compile_benchmark(c_file: str) -> str:
    name = os.path.splitext(os.path.basename(c_file))[0]
    subprocess.run(["make", "-C", "benchmarks", f"build/{name}.bin", f"build/{name}.hex"], check=True)
    return os.path.abspath(f"benchmarks/build/{name}.bin")

def main():
    parser = argparse.ArgumentParser(description="NeuroCore Adaptive RISC-V Runner")
    parser.add_argument("--benchmark", required=True, help="Path to C benchmark (e.g. benchmarks/src/matmul.c)")
    parser.add_argument(
        "--mode",
        choices=["real", "sim"],
        default="real",
        help="Execution mode: 'real' (default FPGA hardware) or 'sim' (Verilator side mode)",
    )
    parser.add_argument("--port", default="COM3", help="Serial port for Real Mode (e.g. COM3 or /dev/ttyUSB0)")
    parser.add_argument("--baud", type=int, default=115200, help="UART baud rate for Real Mode")
    parser.add_argument("--config", type=int, default=0, help="Hardware config ID (0=Static, 1=2-bit BHT, 2=BTFN)")
    parser.add_argument("--trace", action="store_true", help="Enable VCD waveform dump in --mode sim")
    args = parser.parse_args()

    print(f"[1/3] Compiling real RISC-V binary: {args.benchmark}")
    bin_path = compile_benchmark(args.benchmark)

    print(f"[2/3] Initializing target in '{args.mode.upper()}' mode...")
    if args.mode == "real":
        target = FPGATarget(port=args.port, baud=args.baud)
    else:
        target = VerilatorSimTarget(trace=args.trace)

    try:
        target.connect()
        target.load_program(bin_path)
        target.set_config(args.config)
        print(f"[3/3] Executing on target (config_id={args.config})...")
        metrics = target.run_and_measure(args.config)
        print("\n=== Execution Results ===")
        print(f"Mode                 : {metrics.mode}")
        print(f"Config ID            : {metrics.config_id}")
        print(f"Return Value (a0)    : {metrics.return_value}")
        print(f"Cycles               : {metrics.cycles}")
        print(f"Retired Instructions : {metrics.retired_instructions}")
        print(f"CPI / IPC            : {metrics.cpi:.3f} / {metrics.ipc:.3f}")
        print(f"Stall Cycles         : {metrics.stall_cycles}")
        print(f"Branches / Mispred   : {metrics.branch_count} / {metrics.branch_mispredicts}")
    except Exception as err:
        print(f"\n{err}", file=sys.stderr)
        sys.exit(1)
    finally:
        target.close()

if __name__ == "__main__":
    main()