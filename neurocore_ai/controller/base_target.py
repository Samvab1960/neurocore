from abc import ABC, abstractmethod
from dataclasses import dataclass

@dataclass
class RunMetrics:
    mode: str
    config_id: int
    cycles: int
    retired_instructions: int
    stall_cycles: int
    branch_count: int
    branch_mispredicts: int
    load_count: int
    store_count: int
    return_value: int

    @property
    def cpi(self) -> float:
        return self.cycles / self.retired_instructions if self.retired_instructions else 0.0

    @property
    def ipc(self) -> float:
        return self.retired_instructions / self.cycles if self.cycles else 0.0


class BaseNeuroCoreTarget(ABC):
    @abstractmethod
    def connect(self) -> None:
        pass

    @abstractmethod
    def load_program(self, bin_path: str) -> None:
        pass

    @abstractmethod
    def set_config(self, config_id: int) -> None:
        pass

    @abstractmethod
    def run_and_measure(self, config_id: int) -> RunMetrics:
        pass

    @abstractmethod
    def close(self) -> None:
        pass