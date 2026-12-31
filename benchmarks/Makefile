CC      = riscv64-unknown-elf-gcc
OBJCOPY = riscv64-unknown-elf-objcopy
OBJDUMP = riscv64-unknown-elf-objdump
PYTHON  = python3

CFLAGS  = -march=rv32i -mabi=ilp32 -O2 -nostdlib -nostartfiles -ffreestanding -Wall
LDFLAGS = -T link.ld -lgcc

SRCS  = $(wildcard src/*.c)
ELFS  = $(patsubst src/%.c, build/%.elf, $(SRCS))
BINS  = $(patsubst src/%.c, build/%.bin, $(SRCS))
HEXS  = $(patsubst src/%.c, build/%.hex, $(SRCS))
DUMPS = $(patsubst src/%.c, build/%.dump, $(SRCS))

.PRECIOUS: build/%.elf build/%.bin

all: $(ELFS) $(BINS) $(HEXS) $(DUMPS)

build/%.elf: src/%.c start.S link.ld
	@mkdir -p build
	$(CC) $(CFLAGS) start.S $< -o $@ $(LDFLAGS)

build/%.bin: build/%.elf
	$(OBJCOPY) -O binary $< $@

build/%.hex: build/%.bin bin_to_hex.py
	$(PYTHON) bin_to_hex.py $< $@

build/%.dump: build/%.elf
	$(OBJDUMP) -d -M numeric,no-aliases $< > $@

clean:
	rm -rf build/*

.PHONY: all clean
