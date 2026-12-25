# RV32I Pipelined CPU

A 5-stage pipelined RISC-V (RV32I) processor in SystemVerilog: fetch, decode, execute, memory and writeback.

## Design

- **Forwarding:** results are forwarded from the memory and writeback stages to both execute operands, including store data.
- **Load-use hazards:** decode detects them and stalls the pipeline for one cycle.
- **Branches and jumps:** predicted not taken and resolved in the memory stage. A taken branch flushes the three younger instructions.
- **Loads and stores:** byte, half-word and word, with sign or zero extension. Accesses must be aligned.

`ecall` and `ebreak` are decoded for tracing only. There are no CSRs, traps or interrupts.

## Running a program

Requires Icarus Verilog and a RISC-V GNU toolchain.

```
make run PROG=path/to/program.S
```

Programs start at address 0 and can be up to 1 KB, with 2 KB of separate data memory. The testbench runs for 100 clock cycles, writes a trace to `out.log` and saves waveforms to `simulation_results.vcd`. If your toolchain has a different prefix, add e.g. `TOOLCHAIN_PREFIX=riscv64-elf-`.

## Credits

My work is the logic in the five pipeline stages: `fetch.sv`, `decode.sv`, `execute.sv`, `mem.sv` and `writeback.sv`, which grew from provided skeletons. The register file, memories, top-level wiring (`cpu.sv`, `system.sv`), enum and instruction-name packages, and testbench were provided.
