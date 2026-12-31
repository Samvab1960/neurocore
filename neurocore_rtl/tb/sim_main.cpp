#include <iostream>
#include <fstream>
#include <string>
#include <vector>
#include <cstdint>
#include "Vtop_neurocore.h"
#include "verilated.h"
#include "verilated_vcd_c.h"

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);

    std::string hex_path;
    int cfg_id = 0;
    bool trace_en = false;

    for (int i = 1; i < argc; i++) {
        std::string arg = argv[i];
        if (arg.rfind("+HEX=", 0) == 0) hex_path = arg.substr(5);
        else if (arg.rfind("+CFG=", 0) == 0) cfg_id = std::stoi(arg.substr(5));
        else if (arg == "+TRACE=1") trace_en = true;
    }

    if (hex_path.empty()) {
        std::cerr << "Error: +HEX=<path> is required.\n";
        return 1;
    }

    std::vector<uint32_t> program;
    std::ifstream infile(hex_path);
    if (!infile.is_open()) {
        std::cerr << "Error: Cannot open hex file: " << hex_path << "\n";
        return 1;
    }
    std::string line;
    while (std::getline(infile, line)) {
        if (!line.empty()) {
            program.push_back(static_cast<uint32_t>(std::stoul(line, nullptr, 16)));
        }
    }

    auto* top = new Vtop_neurocore;
    VerilatedVcdC* tfp = nullptr;
    vluint64_t sim_time = 0;

    if (trace_en) {
        Verilated::traceEverOn(true);
        tfp = new VerilatedVcdC;
        top->trace(tfp, 99);
        tfp->open("neurocore_sim.vcd");
    }

    auto tick = [&]() {
        top->clk = 0;
        top->eval();
        if (tfp) tfp->dump(sim_time++);
        top->clk = 1;
        top->eval();
        if (tfp) tfp->dump(sim_time++);
    };

    top->rst_n = 0;
    top->host_halt = 1;
    top->host_mem_we = 0;
    top->host_cfg_we = 0;
    tick();
    tick();
    top->rst_n = 1;

    for (size_t i = 0; i < program.size(); i++) {
        top->host_mem_we = 1;
        top->host_mem_addr = static_cast<uint32_t>(i * 4);
        top->host_mem_wdata = program[i];
        tick();
    }
    top->host_mem_we = 0;

    top->host_cfg_we = 1;
    top->host_cfg_wdata = cfg_id & 0x3;
    tick();
    top->host_cfg_we = 0;

    top->host_halt = 0;
    const uint64_t MAX_CYCLES = 2000000;
    uint64_t iter = 0;
    while (!top->program_done && iter < MAX_CYCLES) {
        tick();
        iter++;
    }
    tick();

    if (!top->program_done) {
        std::cerr << "Timeout after " << MAX_CYCLES << " cycles!\n";
        if (tfp) { tfp->close(); delete tfp; }
        delete top;
        return 2;
    }

    std::cout << "{"
              << "\"cycles\":" << top->cnt_cycles << ","
              << "\"retired_instructions\":" << top->cnt_retired << ","
              << "\"stall_cycles\":" << top->cnt_stalls << ","
              << "\"branch_count\":" << top->cnt_branches << ","
              << "\"branch_mispredicts\":" << top->cnt_mispredicts << ","
              << "\"load_count\":" << top->cnt_loads << ","
              << "\"store_count\":" << top->cnt_stores << ","
              << "\"return_value\":" << static_cast<int32_t>(top->result_reg)
              << "}\n";

    if (tfp) { tfp->close(); delete tfp; }
    delete top;
    return 0;
}