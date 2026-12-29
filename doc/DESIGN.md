# AXI 寫入轉換器設計導覽

[完整規格與 FIFO 位元配置](SPEC_PROGRESS.md) · [驗證紀錄](VALIDATION.md) · [開發進度](PROGRESS.md)

## 資料流

```text
AW FIFO ──► 地址與長度檢查 ──┐
                            ├─► BL4/BL8 分組 ─► wr_buffer ─► DRAM Scheduler
 W FIFO ──► WDATA / WSTRB ───┘         │
                         交易完成或錯誤 └─► B Response ─► B FIFO
```

[axi_wr_cvt.v](../rtl/axi_wr_cvt.v) 使用 32 位元 byte address，支援單一 DRAM channel。AXI 與 DRAM 資料寬度可各自選擇 8 至 1024 bits 的 2 次方。時序使用 clk_i 上升緣與非同步低有效 rst_n_i。burst_mode 初始化後固定。

1. **接收命令**。AW 可與第一個 W 同時握手，也能在目前交易最後一個 W 握手時暫存下一筆 AW。INCR 支援未對齊起點，後續 beat 從對齊位址遞增。WRAP 支援 2、4、8、16 beats。
2. **組合資料**。依 byte address 將 WDATA 放入對應 lane，遮掉非法 WSTRB。寬 beat 可拆成多筆輸出，同一區塊內的窄 beat 可合併。WRAP 跨區塊時依傳輸順序輸出。
3. **送入 FIFO**。每筆 entry 固定為一個 BL4，欄位包含 data、strobe、saddr、eaddr、order、last。BL8 固定送出兩筆 BL4，全零 strobe 也要送。saddr 指目前 BL4，eaddr 由 AW 推算，last 僅標記最後輸出的 entry。
4. **回覆**。正常交易最後一筆 entry 寫入 wr_buffer 後即可回覆 OKAY，無須等待 Scheduler 讀走。B FIFO 停等時保持 request 與 data。若第二筆交易也已完成且第一筆回覆仍在等待，暫停接收第三筆 AW。

以預設 AXI 1024、DRAM 128 為例，一個 BL4 是 64 bytes。對齊 128 bytes 的單一滿寬 W beat 有 128 bytes，因此會輸出兩筆 BL4。BL8 模式若只寫前半部，第二筆仍須送出，strobe 全為零，saddr 可能大於 eaddr。

## 除錯重點

- 非法 AW（例如跨 4 KB 或非法 WRAP）仍接收 W，禁止寫入 wr_buffer，回覆 SLVERR。WLAST 提早或缺失同樣回覆 SLVERR，但保留已寫資料，eaddr 仍依原 AW 計算。
- [axi_fifo.v](../rtl/axi_fifo.v) 包裝 [single_clock_fifo.v](../rtl/single_clock_fifo.v)，轉換器預設配置 8 筆。滿載時禁止寫入，即使同週期讀取也要等 full 解除。包裝模組保留 full_o。Scheduler 停等時輸出保持穩定。
- 底層 FIFO 使用多一位的讀寫指標判斷滿空。讀取端在時脈邊緣預取下一個隊首，寫入位址與預取位址相同時直接轉送寫入資料。RAM 與讀取路徑依提供的圖片實作，寫入時額外以 full 保護 RAM。
- [測試平台](../tb/tb_axi_wr_cvt.v) 的 plan 和 flush_group 建立預期資料，run_tx 和 back_to_back 驅動交易。比對錯誤時先確認位寬、seed、burst_mode 和握手時序。
