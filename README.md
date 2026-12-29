# axi_wr_cvt

Verilog write converter from AXI AW/W FIFO interfaces to a BL4-entry DRAM Scheduler FIFO. BL8 is represented by two BL4 entries. See [the specification](doc/SPEC_PROGRESS.md) for the agreed behavior and [validation notes](doc/VALIDATION.md) for tested configurations.

## Files

- `rtl/axi_wr_cvt.v` — AXI write conversion, address checking, grouping and response handling
- `rtl/axi_fifo.v` — AXI ready/valid FIFO wrapper, blocking writes while full
- `rtl/single_clock_fifo.v` — single-clock FIFO with extended pointers and registered head prefetch
- `tb/tb_axi_wr_cvt.v` — self-checking byte-addressed reference model, directed and seeded random tests
- `Makefile` — simulator targets and regression

## WSL 本機 Icarus Verilog

在 Ubuntu/Debian WSL 的專案目錄執行

```bash
cd /mnt/e/RTL_Projects/axi_wr_cvt
git status -sb
git pull --ff-only origin main
make check_iverilog
```

若缺少工具，執行下列安裝指令。若連 make 都尚未安裝，可先執行 `bash scripts/setup_iverilog.sh --install`。此指令會使用 apt-get 更新套件索引，並透過 sudo 安裝 iverilog 與 make。已安裝時不會重新安裝。

```bash
make setup_iverilog
make sim_iverilog
make regress_iverilog
```

`make sim` 等同 `make sim_iverilog`。指定測試參數與種子可執行 `make sim_iverilog AXI_WIDTH=32 DRAM_WIDTH=128 SEED=456`。回歸種子可用 `IVERILOG_SEEDS="123 456 777"` 覆寫。

```bash
make wave AXI_WIDTH=32 DRAM_WIDTH=128
# VCD: build/axi_wr_cvt.vcd
gtkwave build/axi_wr_cvt.vcd  # 若已安裝 GTKWave
```

若需 GTKWave，可自行執行 `sudo apt-get install gtkwave`。VS Code 可從 Run Task 選擇 Icarus simulation、wave 或 regression。

## Run

From the project directory

```bash
make sim_iverilog                # Icarus Verilog
make sim_fifo                    # FIFO unit test with Icarus
make sim_fifo_verilator          # FIFO unit test with Verilator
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
