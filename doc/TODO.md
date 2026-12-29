# 後續工作

目前基準為 [Icarus 12/12 通過](PROGRESS.md)。以下為建議事項，尚未排定開發順序或指定目標製程。

## 換機時

- [ ] 比對本機 main 與 origin/main，確認開發起點。記錄新環境的 Icarus 版本。
- [ ] 依 [交接流程](PROGRESS.md) 重跑預設模擬及 12 組回歸。若結果不同，保留失敗的位寬、seed、log 與波形，先定位第一筆差異。

## 驗證與整合

- [ ] 在 WSL 執行 `make sim_fifo` 與 `make regress_iverilog`，確認更新後的 FIFO 在 Icarus 上通過。

- [ ] 依 [規格](SPEC_PROGRESS.md) 對照現有測試，整理 BL8 補齊、WRAP 回繞、WLAST 異常及 B 與 Scheduler 同時停等的覆蓋情形。針對缺口加入可重現的案例。
- [ ] 在有授權的 VCS 環境執行 `make sim_vcs`，記錄版本、參數與結果至 [VALIDATION.md](VALIDATION.md)。
- [ ] 確認目標製程、時脈與約束後執行合成及 STA，檢查寬資料 byte 選擇邏輯的面積與最長路徑。

完成項目後勾選並更新 [PROGRESS.md](PROGRESS.md)，標明實際測試的提交與尚未驗證的範圍。
