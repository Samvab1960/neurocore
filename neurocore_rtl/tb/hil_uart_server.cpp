#include <iostream>
#include <queue>
#include <cstring>
#include <unistd.h>
#include <fcntl.h>
#include <arpa/inet.h>
#include <sys/socket.h>
#include "Vfpga_top.h"
#include "verilated.h"

static constexpr int CLK_HZ = 27000000;
static constexpr int BAUD   = 115200;
static constexpr int BIT_CLKS = CLK_HZ / BAUD; // ~234 cycles per UART bit

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    int port = 5555;
    if (argc > 1) port = std::stoi(argv[1]);

    int srv = socket(AF_INET, SOCK_STREAM, 0);
    int opt = 1;
    setsockopt(srv, SOL_SOCKET, SO_REUSEADDR, &opt, sizeof(opt));

    sockaddr_in addr{};
    addr.sin_family = AF_INET;
    addr.sin_addr.s_addr = inet_addr("127.0.0.1");
    addr.sin_port = htons(port);
    if (bind(srv, reinterpret_cast<sockaddr*>(&addr), sizeof(addr)) < 0) {
        perror("bind");
        return 1;
    }
    listen(srv, 1);
    std::cout << "[HIL UART Server] Listening on 127.0.0.1:" << port << " (27MHz / 115200 baud)\n" << std::flush;

    auto* top = new Vfpga_top;
    auto step_clk = [&]() {
        top->clk = 0; top->eval();
        top->clk = 1; top->eval();
    };

    top->rst_n = 0; top->uart_rx = 1;
    for (int i = 0; i < 10; i++) step_clk();
    top->rst_n = 1;

    while (true) {
        int cli = accept(srv, nullptr, nullptr);
        if (cli < 0) break;
        fcntl(cli, F_SETFL, O_NONBLOCK);

        std::queue<uint8_t> rx_q;
        int rx_busy = 0, rx_bit_pos = 0, rx_clk = 0;
        uint8_t rx_shift = 0;

        int tx_state = 0, tx_clk = 0, tx_bit = 0;
        uint8_t tx_shift = 0;

        while (true) {
            uint8_t buf[256];
            ssize_t n = recv(cli, buf, sizeof(buf), 0);
            if (n == 0) break; // client disconnected
            if (n > 0) {
                for (ssize_t i = 0; i < n; i++) rx_q.push(buf[i]);
            }

            // Drive host->FPGA uart_rx pin at 115200 baud
            if (!rx_busy && !rx_q.empty()) {
                rx_shift = rx_q.front(); rx_q.pop();
                rx_busy = 1; rx_bit_pos = 0; rx_clk = 0;
            }
            if (rx_busy) {
                if (rx_bit_pos == 0) top->uart_rx = 0;
                else if (rx_bit_pos <= 8) top->uart_rx = (rx_shift >> (rx_bit_pos - 1)) & 1;
                else top->uart_rx = 1;
                if (++rx_clk >= BIT_CLKS) {
                    rx_clk = 0;
                    if (++rx_bit_pos > 9) rx_busy = 0;
                }
            } else {
                top->uart_rx = 1;
            }

            step_clk();

            // Sample FPGA->host uart_tx pin at 115200 baud
            if (tx_state == 0) {
                if (top->uart_tx == 0) { tx_state = 1; tx_clk = 0; }
            } else if (tx_state == 1) {
                if (++tx_clk >= BIT_CLKS / 2) {
                    tx_state = (top->uart_tx == 0) ? 2 : 0;
                    tx_clk = 0; tx_bit = 0; tx_shift = 0;
                }
            } else if (tx_state == 2) {
                if (++tx_clk >= BIT_CLKS) {
                    tx_clk = 0;
                    tx_shift |= (top->uart_tx & 1) << tx_bit;
                    if (++tx_bit == 8) tx_state = 3;
                }
            } else if (tx_state == 3) {
                if (++tx_clk >= BIT_CLKS) {
                    tx_state = 0;
                    send(cli, &tx_shift, 1, 0);
                }
            }
        }
        close(cli);
    }
    delete top;
    close(srv);
    return 0;
}
