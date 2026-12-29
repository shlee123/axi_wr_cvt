`timescale 1ns/1ps
// Single-clock FIFO with a registered read port.
// ADDR_WIDTH must be at least 1.
module single_clock_fifo #(
    parameter ADDR_WIDTH = 3,
    parameter DATA_WIDTH = 32
) (
    input wire clk_i,
    input wire rst_n_i,
    input wire wr_en_i,
    input wire [DATA_WIDTH-1:0] wr_data_i,
    input wire rd_en_i,
    output reg [DATA_WIDTH-1:0] rd_data_o,
    output wire full_o,
    output wire empty_o
);
    reg [ADDR_WIDTH:0] wr_addr_e, wr_addr_w;
    reg [ADDR_WIDTH:0] rd_addr_e, rd_addr_w;
    wire [ADDR_WIDTH-1:0] wr_addr = wr_addr_e[ADDR_WIDTH-1:0];
    wire [ADDR_WIDTH-1:0] rd_addr = rd_addr_e[ADDR_WIDTH-1:0];
    wire [ADDR_WIDTH-1:0] rd_next_addr = rd_addr_w[ADDR_WIDTH-1:0];
    wire push = rst_n_i && wr_en_i && !full_o;
    wire rd_en = !(push && (rd_next_addr == wr_addr));
    reg [DATA_WIDTH-1:0] mem [(1<<ADDR_WIDTH)-1:0];
    wire [DATA_WIDTH-1:0] rd_data_p = mem[rd_next_addr];

    // The extra address bit distinguishes full from empty.
    assign full_o = (wr_addr == rd_addr) &&
                    (wr_addr_e[ADDR_WIDTH] != rd_addr_e[ADDR_WIDTH]);
    assign empty_o = (wr_addr_e == rd_addr_e);

    always @* begin
        wr_addr_w = wr_addr_e;
        if (push) wr_addr_w = wr_addr_e + 1'b1;
    end
    always @* begin
        rd_addr_w = rd_addr_e;
        if (rd_en_i && !empty_o) rd_addr_w = rd_addr_e + 1'b1;
    end
    always @(posedge clk_i or negedge rst_n_i) begin
        if (!rst_n_i) begin
            wr_addr_e <= 0;
            rd_addr_e <= 0;
        end else begin
            wr_addr_e <= wr_addr_w;
            rd_addr_e <= rd_addr_w;
        end
    end

    // Forward a write that matches the next read address.
    always @(posedge clk_i) begin
        if (push && (wr_addr == rd_next_addr))
            rd_data_o <= wr_data_i;
        else if (rd_en)
            rd_data_o <= rd_data_p;
    end
    // Inferred single-clock memory.
    always @(posedge clk_i) begin
        if (push) mem[wr_addr] <= wr_data_i;
    end
endmodule
