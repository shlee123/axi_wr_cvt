SHELL := /bin/bash
.SHELLFLAGS := -eu -o pipefail -c
TOP ?= axi_wr_cvt
RTL ?= rtl/$(TOP).sv
BUILD := build
IVERILOG ?= iverilog
VERILATOR ?= verilator
YOSYS ?= yosys

.PHONY: all help versions check io_check lint sim synth gate_sim wave
all: check
help:
	@echo 'Specification draft: make check / make io_check / make lint (interface only)'
	@echo 'Functional sim, synth, gate_sim and wave are disabled pending implementation.'
versions:
	$(IVERILOG) -V | sed -n '1p'
	$(VERILATOR) --version
	$(YOSYS) -V
$(BUILD):
	mkdir -p $(BUILD)
check: versions io_check lint
io_check: | $(BUILD)
	$(IVERILOG) -g2012 -s $(TOP) -tnull $(RTL) 2>&1 | tee $(BUILD)/io_check.log
	$(IVERILOG) -g2012 -s $(TOP) -P$(TOP).AXI_DATA_WIDTH=8 -P$(TOP).DRAM_DATA_WIDTH=1024 -tnull $(RTL) 2>&1 | tee -a $(BUILD)/io_check.log
	$(IVERILOG) -g2012 -s $(TOP) -P$(TOP).AXI_DATA_WIDTH=1024 -P$(TOP).DRAM_DATA_WIDTH=8 -P$(TOP).TIME_TAG_WIDTH=7 -tnull $(RTL) 2>&1 | tee -a $(BUILD)/io_check.log
	@echo 'IO ELABORATION PASS (interface only)' | tee -a $(BUILD)/io_check.log
lint: | $(BUILD)
	$(VERILATOR) --lint-only --top-module $(TOP) -Wall -Wno-UNDRIVEN -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM $(RTL) 2>&1 | tee $(BUILD)/lint.log
sim synth gate_sim wave:
	@echo 'Not enabled: specification/functional RTL incomplete.' >&2
	@exit 1
