# 跨電腦開發交接

版本庫為 [shlee123/axi_wr_cvt](https://github.com/shlee123/axi_wr_cvt)，主要分支為 main。下列測試對應 [95d2289](https://github.com/shlee123/axi_wr_cvt/commit/95d2289abce4c3bef8ac93259cc469d14f5bfaac)。本次交接僅新增文件，未修改 RTL、測試平台或 Makefile。

## 已驗證的基準

Windows 透過 WSL 執行 Icarus Verilog 12.0。預設 `make sim` 通過，AXI 1024、DRAM 128、seed 123，共 478 entries、126 responses、475 checks、1931 cycles。

`make regress_iverilog` 結束碼為 0。逐一核對 12 份 log，全部含對應位寬的 PASS，沒有 FAIL。

| AXI bits | DRAM bits | seed 123 | seed 456 |
|---:|---:|:---:|:---:|
| 32 | 128 | PASS | PASS |
| 1024 | 128 | PASS | PASS |
| 1024 | 8 | PASS | PASS |
| 8 | 1024 | PASS | PASS |
| 8 | 8 | PASS | PASS |
| 512 | 128 | PASS | PASS |

[歷史驗證紀錄](VALIDATION.md) 另有 Verilator 5.054 結果。本次未重跑 Verilator，也未驗證 VCS、覆蓋率、合成或 STA。

## 在另一台 Windows 電腦接續

先備妥 Git、Ubuntu 或 Debian WSL 及 GitHub 存取權。在 PowerShell 首次取得專案時執行

```powershell
git clone https://github.com/shlee123/axi_wr_cvt.git
cd axi_wr_cvt
```

已有專案時，先在專案根目錄確認 `git status -sb`。若 main 工作目錄乾淨且沒有本機待推送提交，可用 `git pull --ff-only origin main` 更新。

```powershell
wsl make check_iverilog
wsl make sim
wsl make regress_iverilog
```

若缺少 make 或 Icarus，執行 `wsl bash scripts/setup_iverilog.sh --install` 後重試。若出現 pipefail 錯誤，檢查腳本是否保持 LF。回歸 log 位於本機 `build/icarus/<AXI>-<DRAM>-seed-<SEED>/icarus.log`，不隨 Git 同步。

若要重現 32/128、seed 456 並產生波形，可執行 `wsl make wave AXI_WIDTH=32 DRAM_WIDTH=128 SEED=456`，查看 `build/axi_wr_cvt.vcd`。

在 Codex 開啟專案根目錄後，可直接要求「請讀取 AGENTS.md 和 doc/PROGRESS.md，確認分支及回歸結果，再依 doc/TODO.md 討論下一步」。更多指令見 [README](../README.md)。

## FIFO 結構更新

axi_fifo 改為包裝 single_clock_fifo。依提供的圖片採用延伸讀寫指標、RAM、隊首預取與同位址寫入轉送。依確認結果，滿載時禁止寫入，並保留 full_o。驗證結果見 [VALIDATION](VALIDATION.md)。
