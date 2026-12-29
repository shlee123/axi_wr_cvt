# axi_wr_cvt 規格

第 1～86 題已確認，第 87 題選擇開始實作。RTL 與測試環境已建立，模擬結果見 VALIDATION.md。

## 介面與參數

- 支援 AXI INCR、WRAP、Narrow Transfer 與 INCR 未對齊 AWSIZE。
- AXI_DATA_WIDTH、DRAM_DATA_WIDTH 各支援 8～1024 bits，為 2 的次方。支援 AXI 寬度大於、等於或小於 BL4。
- DRAM_CH 僅支援 1。衍生參數以 parameter 預設計算，外部可覆寫，覆寫值須一致。
- DRAM_BURST_WIDTH = DRAM_DATA_WIDTH * 4，DRAM_BURST_BYTES = DRAM_BURST_WIDTH / 8，DRAM_BURST_BYTES_LOG2 = $clog2(DRAM_BURST_BYTES)，DRAM_BURST_ADDR = 32 - DRAM_BURST_BYTES_LOG2。
- burst_mode 為 0 時 BL4，為 1 時 BL8。初始化後固定。
- Verilog-2001 RTL 使用 $clog2（常見模擬器支援的 Verilog-2005 系統函式）。
- clk_i 上升緣，rst_n_i 為非同步低有效。Reset 清除交易、Response 與 FIFO，握手訊號及 full、waiting 在 Reset 期間為 0。

## AW 與 W FIFO

| AW bits | 欄位 |
|---|---|
| [31:0] | AWADDR |
| [39:32] | AWLEN |
| [41:40] | AWBURST |
| [44:42] | AWSIZE |
| [44+TIME_TAG_WIDTH:45] | AWORDER |

| W bits | 欄位 |
|---|---|
| [AXI_DATA_WIDTH-1:0] | WDATA |
| [AXI_DATA_WIDTH] | WLAST |
| [AXI_DATA_WIDTH+AXI_DATA_WIDTH/8:AXI_DATA_WIDTH+1] | WSTRB |

- AW 與第一個 W 可同 cycle 握手。最後一個 W 與下一筆 AW 也可同 cycle 握手。
- 寬 W beat 先暫存，再逐筆輸出 BL4。AXI 寬度不大於 BL4 時，在無背壓的連續傳輸中以每 cycle 一個 W beat 為目標。
- WDATA 依 byte address 對應 BL4 lane。遮罩不合法的 WSTRB。已提供的合法 byte 即使 strobe 為 0 仍保留 WDATA。未提供的 byte 數值不限制，strobe 為 0。
- waiting_w_cmd_o 在可接收下一個 W beat 且 W valid 為 0 時拉高。W valid 為 1 但因背壓無法握手時為 0。

## wr_buffer 與 Scheduler

- 每筆 FIFO entry 包含一個 BL4 的 data、strobe、saddr、eaddr、order、last。
- BL8 對齊 BL8 邊界，輸出兩筆 BL4，未寫入 byte 的 strobe 為 0。兩筆可分不同 cycle 寫入。
- saddr 是目前 BL4 位址。eaddr 是依 AWADDR、AWLEN、AWSIZE、AWBURST 算出的最後一個 transfer 的最後 byte 所屬 BL4 位址，與 WSTRB 無關。INCR 首 beat 未對齊時，後續 beat 從對齊位址遞增。
- BL8 補齊的第二筆可能 saddr > eaddr。last 在整筆交易最後輸出的 entry 為 1。
- 同一 BL4/BL8 區塊內的 WRAP 資料合併。切換區塊時依傳輸順序輸出，允許之後再次輸出相同區塊。
- order 維持原始 AWORDER。全零 strobe 的 entry 仍輸出。
- axi_fifo 的 DEPTH 為 2 的次方，至少 2。W_BUF_ADDR_WIDTH >= 1，預設 3，深度 8。
- full_o 反映目前佔用量。FIFO 滿載時禁止寫入，即使同 cycle 讀取也須等 full 解除。Empty 時無同 cycle 旁路，寫入後下一 cycle 才能讀取。讀取無效時資料不限制。axi_fifo 使用 single_clock_fifo，讀取端需提供隊首資料。
- Scheduler valid/ready 停等期間保持全部輸出穩定。

## Response 與錯誤

- 最後一筆 BL4 寫入 FIFO 後產生 B Response。OKAY=00，SLVERR=10。
- B FIFO 停等時保持 request 與 data。最多一筆待送 Response，下一筆交易可先完成並保留完成狀態；此時停止接收第三筆 AW。
- AWLEN 計數並檢查 WLAST。提早 WLAST 或第 AWLEN+1 個 beat 缺少 WLAST 時結束並回傳 SLVERR。已寫入資料保留，提早結束僅輸出實際接收資料涵蓋的區塊。eaddr 維持原始 AW 推算值。
- INCR 最長 256 beats。4KB 跨界、FIXED/RESERVED、AWSIZE 超過 bus 寬度、非法 WRAP 長度或未對齊 AWSIZE 均回傳 SLVERR，接收 W 期間不寫 wr_buffer。
- WRAP 支援 2、4、8、16 beats。
