VERILATOR = verilator
VFLAGS = --cc --exe --build -j 0 -Wall --Wno-DECLFILENAME --Wno-UNUSEDSIGNAL --trace -I.
TOP = top_neurocore
SRCS = top_neurocore.sv unified_ram.sv register_file.sv decoder.sv alu.sv branch_unit.sv forwarding_unit.sv hazard_unit.sv performance_counters.sv config_registers.sv tb/sim_main.cpp

all: obj_dir/V$(TOP)

obj_dir/V$(TOP): $(SRCS) neurocore_defs.svh
	$(VERILATOR) $(VFLAGS) $(SRCS) --top-module $(TOP)

clean:
	rm -rf obj_dir neurocore_sim.vcd

.PHONY: all clean
