`timescale 1ns/1ps
// AXI ready/valid wrapper for the single-clock FIFO.
module axi_fifo #(
    parameter WIDTH = 57,
    parameter DEPTH = 8
) (
    input wire clk_i,
    input wire rst_n_i,
    input wire wr_req_i,
    input wire [WIDTH-1:0] wr_wdata_i,
    output wire wr_ready_o,
    input wire rd_ready_i,
    output wire rd_valid_o,
    output wire [WIDTH-1:0] rd_rdata_o,
    output wire full_o
);
    wire fifo_full;
    wire fifo_empty;

    // A full FIFO does not accept a write, even when a read occurs.
    assign rd_valid_o = rst_n_i && !fifo_empty;
    assign wr_ready_o = rst_n_i && !fifo_full;
    assign full_o = rst_n_i && fifo_full;

    single_clock_fifo #(
        .ADDR_WIDTH($clog2(DEPTH)),
        .DATA_WIDTH(WIDTH)
    ) u_fifo (
        .clk_i(clk_i),
        .rst_n_i(rst_n_i),
        .wr_en_i(wr_req_i && wr_ready_o),
        .wr_data_i(wr_wdata_i),
        .rd_en_i(rd_ready_i && rd_valid_o),
        .rd_data_o(rd_rdata_o),
        .full_o(fifo_full),
        .empty_o(fifo_empty)
    );
`ifndef SYNTHESIS
    initial begin
        if (DEPTH < 2 || (DEPTH & (DEPTH-1)) != 0) begin
            $display("ERROR axi_fifo: DEPTH must be a power of two >= 2");
            $finish;
        end
    end
`endif
endmodule
