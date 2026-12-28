# axi_wr_cvt 規格與開發進度

## 目前狀態

已完成第 1～54 題規格確認。下一次從第 55 題繼續。RTL 目前只有介面宣告，尚未實作轉換邏輯、FIFO 或驗證環境。此版介面已加入 burst_mode，並調整 BL4 衍生參數預設值。

## 已確認規格

### 功能與參數

- 將 AXI Write Data 轉換成 DRAM Burst Data 與 Strobe，輸出至 Scheduler。
- 支援 INCR、WRAP、Narrow Transfer，以及 INCR 起始位址未對齊 AWSIZE。
- AXI_DATA_WIDTH 與 DRAM_DATA_WIDTH 各支援 8～1024 bits，為 2 的次方。兩者與 DRAM_BURST_WIDTH 的大小關係均須支援。
- DRAM_CH 僅支援單 Channel，保留參數供未來擴充。
- 所有衍生參數使用可由外部覆寫的 parameter 預設值。
- DRAM_BURST_WIDTH = DRAM_DATA_WIDTH * 4，代表 BL4。
- DRAM_BURST_BYTES = DRAM_BURST_WIDTH / 8。
- DRAM_BURST_BYTES_LOG2 = $clog2(DRAM_BURST_BYTES)。
- DRAM_BURST_ADDR = 32 - $clog2(DRAM_BURST_BYTES)。
- 預設 DRAM_DATA_WIDTH = 128，BL4 = 512 bits / 64 bytes，位址寬度 26 bits。
- burst_mode 為新增 input，0 為 BL4，1 為 BL8。初始化後固定。
- clk_i 上升緣觸發，rst_n_i 為非同步低有效 Reset。

### AW / W FIFO

AW FIFO 格式

| Bits | 欄位 |
|---|---|
| [31:0] | AWADDR |
| [39:32] | AWLEN |
| [41:40] | AWBURST |
| [44:42] | AWSIZE |
| [44+TIME_TAG_WIDTH:45] | AWORDER |

W FIFO 格式

| Bits | 欄位 |
|---|---|
| [AXI_DATA_WIDTH-1:0] | WDATA |
| [AXI_DATA_WIDTH] | WLAST |
| [AXI_DATA_WIDTH+AXI_DATA_WIDTH/8:AXI_DATA_WIDTH+1] | WSTRB |

- AW 握手成功後才接收對應 W Data。
- 依 Byte Address 將 WDATA 與 WSTRB 對應至 BL4 的 Byte Lane。
- WSTRB 超出合法 Byte Lane 範圍時遮罩該部分。
- Strobe 為 0 的 Byte 保留原始 WDATA，不強制清零。
- 全 0 Strobe 的資料仍寫入 wr_buffer。

### wr_buffer 與 Scheduler

- 每筆 entry 為 BL4 Data、Strobe、Last、saddr、eaddr、Order。
- BL4 模式每個 BL4 區塊輸出一筆。BL8 模式對齊 BL8 邊界，每個區塊輸出兩筆 BL4，即使部分或全部 Strobe 為 0。
- W_BUF_ADDR_WIDTH 預設 3，FIFO 深度為 2**W_BUF_ADDR_WIDTH，預設 8 筆 BL4。
- FIFO 滿載時允許同 cycle 讀寫。wcvt_buf_full 僅反映 FIFO 是否滿載，不預留兩筆空間。
- Scheduler valid/ready 握手。valid 為 1 且 ready 為 0 時，保持 valid 與全部輸出欄位穩定。
- saddr 為目前輸出 BL4 的位址，單位為 BL4。eaddr 為整筆 AXI Transaction 的結束位址，單位亦為 BL4。
- 已確認的 BL8 部分寫入範例中，eaddr 包含對齊後 BL8 的第二筆 BL4。BL8 WRAP 範例則選擇以 AXI 最後有效 byte 所屬 BL4 為 eaddr。兩種情境的差異需在實作前再確認。
- WRAP 在同一區塊內合併資料。跨 BL8 區塊時依傳輸順序，每次切換區塊輸出兩筆 BL4，允許重複位址。
- wcvt_wr_last_o 僅在整筆 AXI Transaction 的最後一筆 entry 為 1。
- 每筆 wcvt_wr_order_o 均使用原始 AWORDER。

### B Response 與錯誤處理

- 最後一筆 DRAM Burst 成功寫入 wr_buffer 後產生 B Response。
- B FIFO 未 Ready 時保持 Request 與 Response Data 穩定直到握手。
- 最多保留一筆待送出的 B Response。可同時處理下一筆 AW，必要時在完成前暫停。
- 同時最多處理一筆尚未完成的 AW。
- 使用 AWLEN 計數並檢查 WLAST。WLAST 提早時結束交易並回傳 SLVERR。到第 AWLEN+1 個 beat 仍未收到 WLAST 時，也結束交易並回傳 SLVERR。
- 已寫入 wr_buffer 的資料保留，不回滾。
- 跨越 4KB 邊界時接收完 W Data，禁止寫入 wr_buffer，回傳 SLVERR。
- 非法 AW 參數採相同方式處理，包括 FIXED 或 RESERVED、AWSIZE 超過 AXI Data Width、WRAP 長度非法或 AWADDR 未對齊 AWSIZE。

## 下一題

第 55 題：waiting_w_cmd_o 定義

- A. 已接收 AW，目前等待 W FIFO 的資料。
- B. W FIFO 有資料，但尚未接收對應的 AW。
- C. 其他條件。

尚未選擇。後續仍需確認實作細節、補齊測試案例並驗證 RTL。
