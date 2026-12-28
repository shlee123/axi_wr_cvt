# axi_wr_cvt

Verilog write converter from AXI AW/W FIFO interfaces to a BL4-entry DRAM Scheduler FIFO. BL8 is represented by two BL4 entries. See [the specification](doc/SPEC_PROGRESS.md) for the agreed behavior and [validation notes](doc/VALIDATION.md) for tested configurations.

## Files

- `rtl/axi_wr_cvt.v` — AXI write conversion, address checking, grouping and response handling
- `rtl/axi_fifo.v` — synchronous FIFO with full simultaneous push/pop support
- `tb/tb_axi_wr_cvt.v` — self-checking byte-addressed reference model, directed and seeded random tests
- `Makefile` — simulator targets and regression

## Run

From the project directory

```bash
make sim                         # Icarus Verilog
make sim_vcs                     # Synopsys VCS
make sim_verilator               # Verilator 5 with C++20 compiler
make sim AXI_WIDTH=32 DRAM_WIDTH=128 SEED=456
make lint                        # Verilator RTL lint
make regress                     # Verilator width/seed matrix
```

The targets require the corresponding simulator on PATH. A test passes only when its log contains `PASS axi_wr_cvt`. Generated files go under `build/`.

## Integration

AW and W payload formats are in the specification. `burst_mode` must remain constant after initialization. `DRAM_CH=1` is the supported configuration. Derived parameters may be overridden only with mutually consistent values. The converter emits BL4 entries in address order within each BL8 group. The Scheduler must use `wcvt_wr_last_o` to identify the last entry, including when the final BL8 padding makes `saddr` greater than `eaddr`.

The RTL has not been timing-closed or synthesized for a target library. Wide byte steering uses combinational logic and should be reviewed for timing and area in the target process.
