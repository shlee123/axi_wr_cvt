`timescale 1ns/1ps
module tb_single_clock_fifo;
    localparam AW = 2;
    localparam DEPTH = 2**AW;
    reg clk = 0;
    always #5 clk = ~clk;
    reg rst_n = 0, wr_en = 0, rd_en = 0;
    reg [15:0] wr_data = 0;
    wire [15:0] rd_data;
    wire full, wr_ready, rd_valid;
    axi_fifo #(.WIDTH(16), .DEPTH(DEPTH)) dut (
        .clk_i(clk), .rst_n_i(rst_n), .wr_req_i(wr_en), .wr_wdata_i(wr_data),
        .wr_ready_o(wr_ready), .rd_ready_i(rd_en), .rd_valid_o(rd_valid),
        .rd_rdata_o(rd_data), .full_o(full)
    );
    reg [15:0] model [0:DEPTH-1];
    integer head = 0, tail = 0, used = 0;
    integer n;
    reg take_read, take_write;
    reg [15:0] lfsr = 16'hb173;
    task step;
        input we;
        input re;
        input [15:0] data;
        begin
            @(negedge clk);
            wr_en = we;
            rd_en = re;
            wr_data = data;
            take_read = re && used != 0;
            take_write = we && used < DEPTH;
            #1;
            if (wr_ready !== (used < DEPTH) || rd_valid !== (used != 0)) begin
                $display("FAIL axi_fifo handshake used=%0d", used);
                $finish;
            end
            @(posedge clk);
            if (take_read) begin
                head = (head + 1) % DEPTH;
                used = used - 1;
            end
            if (take_write) begin
                model[tail] = data;
                tail = (tail + 1) % DEPTH;
                used = used + 1;
            end
            #1;
            if (full !== (used == DEPTH) || rd_valid !== (used != 0) ||
                (used != 0 && rd_data !== model[head])) begin
                $display("FAIL single_clock_fifo used=%0d head=%0d got=%h expected=%h", used, head, rd_data, model[head]);
                $finish;
            end
        end
    endtask
    initial begin
        repeat (2) @(negedge clk);
        rst_n = 1;
        for (n = 0; n < DEPTH; n = n + 1) step(1, 0, n);
        step(1, 0, 16'hffff);
        for (n = 0; n < 3*DEPTH; n = n + 1) step(1, 1, 16'h1000 + n);
        for (n = 0; n < DEPTH+1; n = n + 1) step(0, 1, 0);
        step(1, 1, 16'h4321);
        step(1, 1, 16'h8765);
        for (n = 0; n < 300; n = n + 1) begin
            lfsr = {lfsr[14:0], lfsr[15] ^ lfsr[13] ^ lfsr[12] ^ lfsr[10]};
            step(lfsr[0], lfsr[4], lfsr);
        end
        $display("PASS single_clock_fifo");
        $finish;
    end
endmodule
