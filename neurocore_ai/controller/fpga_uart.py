import struct
import time
import serial
from .base_target import BaseNeuroCoreTarget, RunMetrics

# UART MMIO Bridge Protocol Commands (matches Step 2/3 RTL uart_mmio_bridge.sv)
CMD_HALT         = 0x01
CMD_WRITE_MEM    = 0x02
CMD_SET_CONFIG   = 0x03
CMD_RUN          = 0x04
CMD_READ_COUNTERS = 0x05

class FPGATarget(BaseNeuroCoreTarget):
    """REAL MODE (Default): Communicates with physical FPGA hardware over UART."""

    def __init__(self, port: str = "COM3", baud: int = 115200, timeout: float = 2.0):
        self.port = port
        self.baud = baud
        self.timeout = timeout
        self.ser = None

    def connect(self) -> None:
        try:
            self.ser = serial.serial_for_url(self.port, baudrate=self.baud, timeout=self.timeout)
            time.sleep(0.1)
            self.ser.reset_input_buffer()
            self.ser.write(bytes([CMD_HALT]))
        except serial.SerialException as e:
            raise RuntimeError(
                f"[REAL MODE ERROR] Cannot open physical FPGA on '{self.port}'.\n"
                f" -> Connect your FPGA board (or specify --port COMx / /dev/ttyUSB0),\n"
                f" -> Or run explicitly in side simulation mode with: --mode sim\n"
                f"Original error: {e}"
            )

    def load_program(self, bin_path: str) -> None:
        with open(bin_path, "rb") as f:
            firmware = f.read()

        if len(firmware) % 4 != 0:
            firmware += b"\x00" * (4 - (len(firmware) % 4))

        # Send HALT -> WRITE_MEM header (4-byte length) -> raw RV32I binary
        self.ser.write(bytes([CMD_HALT]))
        self.ser.write(bytes([CMD_WRITE_MEM]) + struct.pack("<I", len(firmware)))
        self.ser.write(firmware)
        ack = self.ser.read(1)
        if ack != b"\xAA":
            raise RuntimeError(f"FPGA memory upload failed (ACK={ack!r}).")

    def set_config(self, config_id: int) -> None:
        if config_id not in (0, 1, 2):
            raise ValueError(f"Unsupported config_id={config_id}. Supported: 0, 1, 2.")
        self.ser.write(bytes([CMD_HALT]))
        self.ser.write(bytes([CMD_SET_CONFIG, config_id & 0xFF]))
        ack = self.ser.read(1)
        if ack != b"\xAA":
            raise RuntimeError(f"FPGA config update failed (ACK={ack!r}).")

    def run_and_measure(self, config_id: int) -> RunMetrics:
        self.ser.write(bytes([CMD_RUN]))
        done = self.ser.read(1)
        if done != b"\x55":
            raise TimeoutError("FPGA execution did not signal completion (0x55).")

        self.ser.write(bytes([CMD_READ_COUNTERS]))
        raw = self.ser.read(32)  # 8 x 32-bit little-endian unsigned/signed words
        if len(raw) != 32:
            raise RuntimeError(f"Expected 32 counter bytes from FPGA, got {len(raw)}.")

        cycles, retired, stalls, branches, mispred, loads, stores = struct.unpack("<7I", raw[:28])
        (ret_val,) = struct.unpack("<i", raw[28:32])

        return RunMetrics(
            mode="real",
            config_id=config_id,
            cycles=cycles,
            retired_instructions=retired,
            stall_cycles=stalls,
            branch_count=branches,
            branch_mispredicts=mispred,
            load_count=loads,
            store_count=stores,
            return_value=ret_val,
        )

    def close(self) -> None:
        if self.ser and self.ser.is_open:
            self.ser.close()