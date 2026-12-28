# axi_wr_cvt 開發指引

## 接手專案

1. 先讀 [目前進度](doc/PROGRESS.md) 和 [待辦事項](doc/TODO.md)，再依任務查閱 [設計導覽](doc/DESIGN.md)。
2. 執行 `git status -sb`、`git remote -v` 和 `git log -1 --oneline`。需要比對遠端時先執行 `git fetch origin`。保留本機未提交的工作，若分支已分歧，先釐清差異。
3. 以 [確認過的規格](doc/SPEC_PROGRESS.md) 為行為依據。若 RTL、測試與規格不一致，記下重現方式，釐清預期行為後再改。待辦清單是建議，依使用者當次需求選擇工作。

## 修改與驗證

- 維持現有 Verilog 語法及 Icarus `-g2005` 相容性。Makefile、Shell 與 Verilog 檔依 .gitattributes 保留 LF。
- 修改 RTL 時，同步檢查 tb/tb_axi_wr_cvt.v 的參考模型與測試。修正缺陷時，盡量先加入能重現問題的案例。
- 在專案根目錄的 WSL Bash 執行 `make sim` 快速檢查。修改 RTL、測試平台或模擬流程後執行 `make regress_iverilog`。PowerShell 請在指令前加 `wsl`。
- 回報模擬器版本、位寬、seed、結果與未驗證項目。失敗時保留 log，使用相同參數重跑。純文件修改檢查連結與 `git diff --cached --check`。
- 交接前更新 [PROGRESS](doc/PROGRESS.md) 和 [TODO](doc/TODO.md)，設計變動時更新 [DESIGN](doc/DESIGN.md)。提交前檢查暫存差異，不納入 build/、波形及無關變更。
