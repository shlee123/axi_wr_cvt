# axi_wr_cvt

## Development status (2026-12-28)

- Specification Q1-Q54 confirmed; resume Q55 (waiting_w_cmd_o).
- See [SPEC_PROGRESS](doc/SPEC_PROGRESS.md) for confirmed requirements and the next question.
- [RTL interface](rtl/axi_wr_cvt.sv) is imported byte-for-byte from the progress ZIP. Internal conversion logic is not implemented.
- No functional testbench, synthesis, or timing result yet. The original generator counter and testbench are preserved under doc/starter_counter for reference only.

## WSL usage

Run in /mnt/e/RTL_Projects/axi_wr_cvt:
- make check: tool versions and interface elaboration only.
- make io_check: Icarus elaboration, default and width overrides; no functional simulation.
- make lint: Verilator interface lint (undriven/unused signals and parameters waived for the skeleton).
- make sim, make synth, make gate_sim, make wave: intentionally disabled until the behavior is specified and implemented.
- code .: open the project in VS Code WSL.
- The original progress archive and generated output files are excluded from Git.
