`timescale 1ns/1ps
// Single-clock FIFO. DEPTH must be a power of two and at least 2.
module axi_fifo #(
    parameter WIDTH = 32,
    parameter DEPTH = 8,
    parameter PTR_WIDTH = $clog2(DEPTH)
) (
    input  wire clk_i,
    input  wire rst_n_i,
    input  wire wr_req_i,
    input  wire [WIDTH-1:0] wr_wdata_i,
    output wire wr_ready_o,
    input  wire rd_ready_i,
    output wire rd_valid_o,
    output wire [WIDTH-1:0] rd_rdata_o,
    output wire full_o
);
    reg [WIDTH-1:0] mem [0:DEPTH-1];
    reg [PTR_WIDTH-1:0] wr_ptr, rd_ptr;
    reg [PTR_WIDTH:0] count;
    wire pop = rd_valid_o && rd_ready_i;
    wire push = wr_req_i && wr_ready_o;

    assign full_o = rst_n_i && (count == DEPTH[PTR_WIDTH:0]);
    assign rd_valid_o = rst_n_i && (count != 0);
    assign wr_ready_o = rst_n_i && (!full_o || pop);
    assign rd_rdata_o = mem[rd_ptr];

    always @(posedge clk_i or negedge rst_n_i) begin
        if (!rst_n_i) begin
            wr_ptr <= 0;
            rd_ptr <= 0;
            count <= 0;
        end else begin
            if (push) wr_ptr <= wr_ptr + 1'b1;
            if (pop) rd_ptr <= rd_ptr + 1'b1;
            case ({push, pop})
                2'b10: count <= count + 1'b1;
                2'b01: count <= count - 1'b1;
                default: count <= count;
            endcase
        end
    end
    always @(posedge clk_i) begin
        if (push) mem[wr_ptr] <= wr_wdata_i;
    end
`ifndef SYNTHESIS
    initial begin
        if (DEPTH < 2 || (DEPTH & (DEPTH-1)) != 0 || PTR_WIDTH != $clog2(DEPTH)) begin
            $display("ERROR axi_fifo: DEPTH must be a power of two >= 2");
            $finish;
        end
    end
`endif
endmodule
