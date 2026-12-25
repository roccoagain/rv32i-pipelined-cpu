# Assemble a RISC-V program and run it on the simulated CPU.
#   make run PROG=path/to/program.S
# Trace goes to out.log, waveforms to simulation_results.vcd.

TOOLCHAIN_PREFIX ?= riscv64-unknown-elf-

.PHONY: all run clean

all: system_tb.out

system_tb.out: $(wildcard *.sv) file_list.txt
	iverilog -g2012 -o $@ -c file_list.txt

run: system_tb.out
	$(if $(PROG),,$(error Usage: make run PROG=path/to/program.S))
	mkdir -p build
	$(TOOLCHAIN_PREFIX)as -march=rv32i -mabi=ilp32 -o build/prog.o $(PROG)
	$(TOOLCHAIN_PREFIX)ld -m elf32lriscv -Ttext=0 -o build/prog.elf build/prog.o
	$(TOOLCHAIN_PREFIX)objcopy -O binary build/prog.elf build/prog.bin
	hexdump -v -e '1/4 "%08x\n"' build/prog.bin > init.mem
	./system_tb.out > out.log

clean:
	rm -rf build system_tb.out out.log init.mem simulation_results.vcd
