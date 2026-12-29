# 驗證紀錄

## FIFO 更新

Verilator 5.054 的 RTL lint 與 `make sim_fifo_verilator` 通過。FIFO 測試涵蓋滿載禁止寫入、讀寫交錯、指標回繞及空載寫入轉送。

`make regress` 使用 seeds 123、456，六組 AXI/DRAM 位寬共 12/12 通過。此結果使用滿載禁止寫入的行為。更新後的 Icarus 與 VCS 尚待在對應環境執行。

## 已執行

使用 Verilator 5.054 進行 RTL lint 與功能模擬。RTL lint 通過。測試平台以 Verilog-2001 撰寫，使用 $clog2 等常見擴充。

Verilator 回歸使用 seeds 123、456，以下各組均通過。

| AXI_DATA_WIDTH | DRAM_DATA_WIDTH |
|---:|---:|
| 32 | 128 |
| 1024 | 128 |
| 1024 | 8 |
| 8 | 1024 |
| 8 | 8 |
| 512 | 128 |

測試涵蓋 INCR、WRAP、Narrow、非對齊、BL4、BL8、跨區塊、WSTRB 遮罩、全零 Strobe、256 beats、4KB 跨界、非法 AW、提早與缺少 WLAST、B 與 Scheduler 背壓、FIFO 滿載讀寫、Reset 清空及連續 W beat 吞吐量。測試平台比對位址、順序、Last、Strobe、有效資料及 B Response。

另使用 seed 777 對 32/128、512/128、1024/128 執行含同 cycle 下一筆 AW 與 Reset 清空的定向測試。

## 本機 Icarus 設定

已新增 setup/check、Icarus 回歸、選用 VCD 與 VS Code 任務。Shell 語法、Makefile dry-run、工具存在／缺少檢查及 PASS／FAIL 流程已驗證。更新後的 Testbench 以 Verilator 5.054 執行 32/128、seed 777 通過。

本次雲端環境沒有 Icarus，套件索引連線失敗，無法在此執行真正的 Icarus 模擬。請在 WSL 安裝後執行 `make sim_iverilog` 與 `make regress_iverilog` 確認。

## 限制

VCS 與 Icarus Verilog 的執行環境在本次工作中不可用。Makefile 已提供對應目標，仍需在你的 WSL 或 EDA 伺服器實際編譯與模擬。未執行目標製程合成、STA 或 formal verification。RTL 使用寬資料的組合式 byte steering，需依目標時脈與面積評估。

## WSL Icarus regression (2026-12-29)

Verified on Tony's local Ubuntu-24.04 WSL with Icarus Verilog 12.0:
- make regress_iverilog: PASS for all six AXI/DRAM width pairs (32/128, 1024/128, 1024/8, 8/1024, 8/8, 512/128), seeds 123 and 456 (12/12).
- Windows Git checkout had converted scripts/setup_iverilog.sh to CRLF, causing Bash set: pipefail failure. .gitattributes now preserves LF for Makefile, shell scripts and Verilog sources. Local regression reran successfully after normalization. RTL functionality unchanged.
- This does not establish VCS results, code coverage, target synthesis, or STA.
