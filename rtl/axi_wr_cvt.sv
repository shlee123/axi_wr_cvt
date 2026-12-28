module axi_wr_cvt #(
    parameter AXI_DATA_WIDTH       = 1024,
    parameter DRAM_CH              = 1,
    parameter DRAM_DATA_WIDTH      = 128,
    parameter DRAM_BURST_ADDR      = 32 - $clog2(DRAM_BURST_BYTES),
    parameter W_BUF_ADDR_WIDTH     = 3,
    parameter DRAM_BURST_WIDTH     = DRAM_DATA_WIDTH * 4,
    parameter DRAM_BURST_BYTES     = DRAM_BURST_WIDTH / 8,
    parameter DRAM_BURST_BYTES_LOG2 = $clog2(DRAM_BURST_BYTES),
    parameter TIME_TAG_WIDTH       = 5
) (
    input  wire clk_i,
    input  wire rst_n_i,
    input  wire burst_mode,  // 0: BL4, 1: BL8

    input  wire aw_fifo_rd_valid_i,
    input  wire [44+TIME_TAG_WIDTH:0] aw_fifo_rd_rdata_i,
    output reg  aw_fifo_rd_ready_o,

    input  wire w_fifo_rd_valid_i,
    input  wire [AXI_DATA_WIDTH+(AXI_DATA_WIDTH/8):0] w_fifo_rd_rdata_i,
    output wire w_fifo_rd_ready_o,

    output wire b_fifo_wr_req_o,
    output reg  [1:0] b_fifo_wr_wdata_o,
    input  wire b_fifo_wr_ready_i,
    output wire waiting_w_cmd_o,

    output wire [TIME_TAG_WIDTH-1:0] wcvt_wr_order_o,
    output wire [DRAM_BURST_ADDR-1:0] wcvt_wr_saddr_o,
    output wire [DRAM_BURST_ADDR-1:0] wcvt_wr_eaddr_o,
    output wire wcvt_wr_last_o,

    output wire [DRAM_BURST_BYTES-1:0] wcvt_wr_strb_o,
    output wire [DRAM_BURST_WIDTH-1:0] wcvt_wr_data_o,

    output wire wcvt_buf_full,
    output wire wcvt_wr_valid_o,
    input  wire wcvt_wr_ready_i
);

    // Internal logic to be implemented.

endmodule
