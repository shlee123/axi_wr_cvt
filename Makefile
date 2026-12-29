SHELL := /bin/bash
.SHELLFLAGS := -eu -o pipefail -c
TOP := tb_axi_wr_cvt
RTL := rtl/single_clock_fifo.v rtl/axi_fifo.v rtl/axi_wr_cvt.v
TB := tb/tb_axi_wr_cvt.v
BUILD ?= build
AXI_WIDTH ?= 1024
DRAM_WIDTH ?= 128
SEED ?= 123
IVERILOG_SEEDS ?= 123 456
DUMP_VCD ?= 0
SIM_ARGS ?=
IVERILOG ?= iverilog
VVP ?= vvp
VCS ?= vcs
VERILATOR ?= verilator
.PHONY: all sim sim_iverilog check_iverilog setup_iverilog regress_iverilog wave sim_vcs sim_verilator sim_fifo sim_fifo_verilator lint regress clean help
all: sim
help:
	@echo 'make check_iverilog, setup_iverilog, sim_iverilog (or sim), wave, regress_iverilog'
	@echo 'FIFO unit test: sim_fifo (Icarus), sim_fifo_verilator'
	@echo 'Other targets: sim_vcs, sim_verilator, lint, regress, clean'
	@echo 'Overrides: AXI_WIDTH=1024 DRAM_WIDTH=128 SEED=123'
$(BUILD):
	mkdir -p $@
check_iverilog:
	IVERILOG="$(IVERILOG)" VVP="$(VVP)" bash scripts/setup_iverilog.sh --check
setup_iverilog:
	bash scripts/setup_iverilog.sh --install
sim: sim_iverilog
sim_iverilog: check_iverilog | $(BUILD)
	$(IVERILOG) -g2005 -s $(TOP) -P$(TOP).AXI_DATA_WIDTH=$(AXI_WIDTH) -P$(TOP).DRAM_DATA_WIDTH=$(DRAM_WIDTH) -o $(BUILD)/icarus_sim $(RTL) $(TB)
	$(VVP) $(BUILD)/icarus_sim +SEED=$(SEED) $(SIM_ARGS) $(if $(filter 1,$(DUMP_VCD)),+VCD=$(BUILD)/axi_wr_cvt.vcd,) | tee $(BUILD)/icarus.log
	grep -q 'PASS axi_wr_cvt' $(BUILD)/icarus.log
	! grep -q 'FAIL' $(BUILD)/icarus.log
wave:
	$(MAKE) sim_iverilog DUMP_VCD=1
	@echo 'VCD: $(BUILD)/axi_wr_cvt.vcd'
regress_iverilog:
	@for pair in 32:128 1024:128 1024:8 8:1024 8:8 512:128; do \
	  a=$$(echo $$pair | cut -d: -f1); d=$$(echo $$pair | cut -d: -f2); \
	  for seed in $(IVERILOG_SEEDS); do \
	    $(MAKE) sim_iverilog AXI_WIDTH=$$a DRAM_WIDTH=$$d SEED=$$seed BUILD=$(BUILD)/icarus/$$a-$$d-seed-$$seed; \
	  done; \
	done
sim_vcs: | $(BUILD)
	mkdir -p $(BUILD)/vcs
	$(VCS) -full64 +v2k -top $(TOP) -pvalue+$(TOP).AXI_DATA_WIDTH=$(AXI_WIDTH) -pvalue+$(TOP).DRAM_DATA_WIDTH=$(DRAM_WIDTH) -Mdir=$(BUILD)/vcs/csrc -o $(BUILD)/vcs/simv $(RTL) $(TB)
	$(BUILD)/vcs/simv +SEED=$(SEED) | tee $(BUILD)/vcs.log
	grep -q 'PASS axi_wr_cvt' $(BUILD)/vcs.log
sim_verilator: | $(BUILD)
	$(VERILATOR) --binary --timing --language 1364-2005 --top-module $(TOP) -GAXI_DATA_WIDTH=$(AXI_WIDTH) -GDRAM_DATA_WIDTH=$(DRAM_WIDTH) -CFLAGS -std=c++20 --Mdir $(BUILD)/verilator -Wno-fatal $(RTL) $(TB)
	$(BUILD)/verilator/V$(TOP) +SEED=$(SEED) | tee $(BUILD)/verilator.log
	grep -q 'PASS axi_wr_cvt' $(BUILD)/verilator.log
lint:
	$(VERILATOR) --lint-only --language 1364-2005 --top-module axi_wr_cvt $(RTL)
sim_fifo: check_iverilog | $(BUILD)
	$(IVERILOG) -g2005 -s tb_single_clock_fifo -o $(BUILD)/fifo_sim rtl/single_clock_fifo.v rtl/axi_fifo.v tb/tb_single_clock_fifo.v
	$(VVP) $(BUILD)/fifo_sim | tee $(BUILD)/fifo.log
	grep -q 'PASS single_clock_fifo' $(BUILD)/fifo.log
	! grep -q 'FAIL' $(BUILD)/fifo.log
sim_fifo_verilator: | $(BUILD)
	$(VERILATOR) --binary --timing --language 1364-2005 --top-module tb_single_clock_fifo -CFLAGS -std=c++20 --Mdir $(BUILD)/fifo_verilator -Wno-fatal rtl/single_clock_fifo.v rtl/axi_fifo.v tb/tb_single_clock_fifo.v
	$(BUILD)/fifo_verilator/Vtb_single_clock_fifo | tee $(BUILD)/fifo.log
	grep -q 'PASS single_clock_fifo' $(BUILD)/fifo.log
	! grep -q 'FAIL' $(BUILD)/fifo.log
regress:
	@for pair in 32:128 1024:128 1024:8 8:1024 8:8 512:128; do \
	  a=$$(echo $$pair | cut -d: -f1); d=$$(echo $$pair | cut -d: -f2); \
	  for seed in 123 456; do \
	    $(MAKE) sim_verilator AXI_WIDTH=$$a DRAM_WIDTH=$$d SEED=$$seed BUILD=$(BUILD)/$$a-$$d; \
	  done; \
	done
clean:
	rm -rf $(BUILD)
