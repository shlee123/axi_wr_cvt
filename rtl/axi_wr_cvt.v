`timescale 1ns/1ps
// AXI write to BL4/BL8 DRAM write conversion.
// burst_mode is static after initialization. Address space is 32 bits.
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
    input wire clk_i,
    input wire rst_n_i,
    input wire burst_mode,
    input wire aw_fifo_rd_valid_i,
    input wire [44+TIME_TAG_WIDTH:0] aw_fifo_rd_rdata_i,
    output wire aw_fifo_rd_ready_o,
    input wire w_fifo_rd_valid_i,
    input wire [AXI_DATA_WIDTH+(AXI_DATA_WIDTH/8):0] w_fifo_rd_rdata_i,
    output wire w_fifo_rd_ready_o,
    output wire b_fifo_wr_req_o,
    output wire [1:0] b_fifo_wr_wdata_o,
    input wire b_fifo_wr_ready_i,
    output wire waiting_w_cmd_o,
    output wire [TIME_TAG_WIDTH-1:0] wcvt_wr_order_o,
    output wire [DRAM_BURST_ADDR-1:0] wcvt_wr_saddr_o,
    output wire [DRAM_BURST_ADDR-1:0] wcvt_wr_eaddr_o,
    output wire wcvt_wr_last_o,
    output wire [DRAM_BURST_BYTES-1:0] wcvt_wr_strb_o,
    output wire [DRAM_BURST_WIDTH-1:0] wcvt_wr_data_o,
    output wire wcvt_buf_full,
    output wire wcvt_wr_valid_o,
    input wire wcvt_wr_ready_i
);
    localparam AXI_BYTES = AXI_DATA_WIDTH / 8;
    localparam BL_BYTES = DRAM_BURST_BYTES;
    localparam GROUP_BYTES = 2 * BL_BYTES;
    localparam GROUP_BITS = 2 * DRAM_BURST_WIDTH;
    localparam ENTRY_WIDTH = 1 + 2*DRAM_BURST_ADDR + TIME_TAG_WIDTH
                           + DRAM_BURST_BYTES + DRAM_BURST_WIDTH;
    localparam [2:0] IDLE=0, WAIT_W=1, BUILD=2, SEND=3, RESP=4, DRAIN=5;

    wire [31:0] in_addr = aw_fifo_rd_rdata_i[31:0];
    wire [7:0] in_len = aw_fifo_rd_rdata_i[39:32];
    wire [1:0] in_burst = aw_fifo_rd_rdata_i[41:40];
    wire [2:0] in_size = aw_fifo_rd_rdata_i[44:42];
    wire [TIME_TAG_WIDTH-1:0] in_order = aw_fifo_rd_rdata_i[44+TIME_TAG_WIDTH:45];
    wire in_wlast = w_fifo_rd_rdata_i[AXI_DATA_WIDTH];

    // Use 64-bit intermediates to detect address overflow as well as 4KB crossings.
    function [63:0] last_byte;
        input [31:0] addr;
        input [7:0] len;
        input [2:0] size;
        input [1:0] burst;
        reg [63:0] a, bytes_per_beat, total, mask, last_start;
        begin
            a = {32'b0,addr};
            bytes_per_beat = 64'd1 << size;
            total = ({56'b0,len} + 64'd1) << size;
            mask = total - 1;
            if (burst == 2'b10)
                last_start = (a & ~mask) | ((a + ({56'b0,len} << size)) & mask);
            else
                last_start = a & ~(bytes_per_beat-1);
            last_byte = (burst == 2'b10 ? last_start : last_start +
                        ({56'b0,len} << size)) + bytes_per_beat - 1;
        end
    endfunction

    function invalid_aw;
        input [31:0] addr;
        input [7:0] len;
        input [2:0] size;
        input [1:0] burst;
        reg [63:0] fin;
        reg [31:0] align_mask;
        begin
            fin = last_byte(addr,len,size,burst);
            align_mask = (32'd1 << size)-1;
            invalid_aw = (burst != 2'b01 && burst != 2'b10)
                      || ((32'd1 << size) > AXI_BYTES)
                      || (burst == 2'b10 &&
                          (!(len == 1 || len == 3 || len == 7 || len == 15)
                           || ((addr & align_mask) != 0)))
                      || (fin[63:32] != 0)
                      || (fin[31:12] != addr[31:12]);
        end
    endfunction

    function [31:0] next_addr;
        input [31:0] addr;
        input [31:0] start_addr;
        input [7:0] len;
        input [2:0] size;
        input [1:0] burst;
        reg [31:0] step, mask, aligned;
        begin
            step = 32'd1 << size;
            mask = (({24'b0,len}+32'd1) << size)-1;
            aligned = (addr & ~(step-1)) + step;
            if (burst == 2'b10)
                next_addr = (start_addr & ~mask) | (aligned & mask);
            else next_addr = aligned;
        end
    endfunction

    reg [2:0] state;
    reg [31:0] tx_start, next_waddr;
    reg [7:0] tx_len;
    reg [2:0] tx_size;
    reg [1:0] tx_burst;
    reg [TIME_TAG_WIDTH-1:0] tx_order;
    reg [DRAM_BURST_ADDR-1:0] tx_end;
    reg [8:0] beat_count;
    reg tx_bad, tx_error;

    // One AW may be accepted alongside the current transaction's final W beat.
    reg shadow_valid;
    reg [44+TIME_TAG_WIDTH:0] shadow_aw;
    wire [31:0] sh_addr = shadow_aw[31:0];
    wire [7:0] sh_len = shadow_aw[39:32];
    wire [1:0] sh_burst = shadow_aw[41:40];
    wire [2:0] sh_size = shadow_aw[44:42];
    wire [TIME_TAG_WIDTH-1:0] sh_order = shadow_aw[44+TIME_TAG_WIDTH:45];

    reg [AXI_DATA_WIDTH-1:0] beat_data;
    reg [AXI_BYTES-1:0] beat_strb;
    reg [31:0] beat_addr, beat_end, cursor;
    reg beat_last;
    reg group_valid, group_last, send_half, resume_build;
    reg [31:0] group_base;
    reg [GROUP_BITS-1:0] group_data;
    reg [GROUP_BYTES-1:0] group_strb;

    reg b_valid;
    reg [1:0] b_data;
    assign b_fifo_wr_req_o = rst_n_i && b_valid;
    assign b_fifo_wr_wdata_o = b_data;
    wire b_space = !b_valid || b_fifo_wr_ready_i;

    wire [31:0] group_mask = burst_mode ? (GROUP_BYTES-1) : (BL_BYTES-1);
    wire [31:0] cursor_base = cursor & ~group_mask;
    wire [32:0] group_end = {1'b0,cursor_base} + {1'b0,group_mask};
    wire [31:0] segment_end = ({1'b0,beat_end} < group_end) ? beat_end : group_end[31:0];
    wire same_group = !group_valid || (group_base == cursor_base);
    wire build_finishes_beat = same_group && (segment_end == beat_end);
    wire fifo_wr_ready;
    wire [31:0] following_addr = next_addr(beat_addr,tx_start,tx_len,tx_size,tx_burst);
    wire following_group_diff = ((following_addr & ~group_mask) != cursor_base);
    wire direct_needed = same_group &&
        ((segment_end != beat_end) || beat_last || following_group_diff);
    wire pipeline_ready = state == BUILD && !beat_last && build_finishes_beat &&
                          (!direct_needed || fifo_wr_ready);
    // While the second half of BL8 is pushed, assemble the next group
    // if this beat does not itself require a FIFO write.
    wire overlap_ready = state == SEND && burst_mode && send_half && resume_build &&
                         !group_last && fifo_wr_ready && !beat_last &&
                         segment_end == beat_end && !following_group_diff;
    wire aw_idle = (state == IDLE);
    wire aw_fire = aw_fifo_rd_valid_i && aw_fifo_rd_ready_o;
    wire w_fire = w_fifo_rd_valid_i && w_fifo_rd_ready_o;
    wire idle_start = aw_idle && aw_fire;
    wire promote = (state == RESP) && b_space && shadow_valid;
    wire start_tx = idle_start || promote;
    wire [31:0] start_addr = promote ? sh_addr : in_addr;
    wire [7:0] start_len = promote ? sh_len : in_len;
    wire [2:0] start_size = promote ? sh_size : in_size;
    wire [1:0] start_burst = promote ? sh_burst : in_burst;
    wire [TIME_TAG_WIDTH-1:0] start_order = promote ? sh_order : in_order;
    wire start_bad = invalid_aw(start_addr,start_len,start_size,start_burst);
    wire [63:0] start_last_byte = last_byte(start_addr,start_len,start_size,start_burst);
    wire [63:0] start_end_index = start_last_byte >> DRAM_BURST_BYTES_LOG2;
    wire [31:0] current_waddr = idle_start ? in_addr : next_waddr;
    wire [2:0] current_size = idle_start ? in_size : tx_size;
    wire [7:0] current_len = idle_start ? in_len : tx_len;
    wire [1:0] current_burst = idle_start ? in_burst : tx_burst;
    wire [31:0] current_start = idle_start ? in_addr : tx_start;
    wire current_bad = idle_start ? invalid_aw(in_addr,in_len,in_size,in_burst) : tx_bad;
    wire expected_last = idle_start ? (in_len == 0) : (beat_count == {1'b0,tx_len});
    wire incoming_last = in_wlast || expected_last;
    wire [31:0] step_mask = (32'd1 << current_size)-1;
    wire [31:0] incoming_end = (current_waddr & ~step_mask) + step_mask;

    wire can_take_w = (state == WAIT_W || state == DRAIN || pipeline_ready || overlap_ready);
    // A first W beat may handshake with AW in IDLE.
    assign w_fifo_rd_ready_o = rst_n_i &&
        (can_take_w || (aw_idle && aw_fifo_rd_valid_i && !shadow_valid));
    assign aw_fifo_rd_ready_o = rst_n_i && !shadow_valid &&
        ((state == IDLE) ||
         ((state == WAIT_W || pipeline_ready || overlap_ready || state == DRAIN) &&
          w_fifo_rd_valid_i && (in_wlast || beat_count == {1'b0,tx_len}) && b_space));
    assign waiting_w_cmd_o = rst_n_i && can_take_w && !w_fifo_rd_valid_i;

    // Assemble only the legal bytes of this beat in the current aligned group.
    reg [GROUP_BITS-1:0] merged_data;
    reg [GROUP_BYTES-1:0] merged_strb;
    integer lane;
    reg [32:0] lane_addr;
    reg [31:0] lane_base;
    reg [$clog2(GROUP_BYTES)-1:0] lane_offset;
    reg [32:0] lane_delta;
    always @* begin
        merged_data = (group_valid && state != SEND) ? group_data : {GROUP_BITS{1'b0}};
        merged_strb = (group_valid && state != SEND) ? group_strb : {GROUP_BYTES{1'b0}};
        lane_base = beat_addr & ~(AXI_BYTES-1);
        lane_addr = 0;
        lane_offset = 0;
        lane_delta = 0;
        for (lane=0; lane<AXI_BYTES; lane=lane+1) begin
            lane_addr = {1'b0,lane_base} + lane;
            lane_delta = lane_addr - {1'b0,cursor_base};
            lane_offset = lane_delta[$clog2(GROUP_BYTES)-1:0];
            if (lane_addr >= {1'b0,cursor} && lane_addr <= {1'b0,segment_end} &&
                lane_addr >= {1'b0,cursor_base} && lane_addr <= group_end) begin
                merged_data[lane_offset*8 +: 8] = beat_data[lane*8 +: 8];
                merged_strb[lane_offset] = beat_strb[lane];
            end
        end
    end

    wire [31:0] send_addr_full = (group_base >> DRAM_BURST_BYTES_LOG2) + {31'b0,send_half};
    wire [DRAM_BURST_ADDR-1:0] send_addr = send_addr_full[DRAM_BURST_ADDR-1:0];
    wire [DRAM_BURST_WIDTH-1:0] send_data = send_half ?
        group_data[GROUP_BITS-1:DRAM_BURST_WIDTH] : group_data[DRAM_BURST_WIDTH-1:0];
    wire [DRAM_BURST_BYTES-1:0] send_strb = send_half ?
        group_strb[GROUP_BYTES-1:DRAM_BURST_BYTES] : group_strb[DRAM_BURST_BYTES-1:0];
    wire final_half = !burst_mode || send_half;
    wire [31:0] direct_addr_full = cursor_base >> DRAM_BURST_BYTES_LOG2;
    wire direct_last = beat_last && (segment_end == beat_end);
    wire [ENTRY_WIDTH-1:0] direct_entry = {
        direct_last && !burst_mode, tx_end, direct_addr_full[DRAM_BURST_ADDR-1:0],
        tx_order, merged_strb[DRAM_BURST_BYTES-1:0], merged_data[DRAM_BURST_WIDTH-1:0]
    };
    wire [ENTRY_WIDTH-1:0] send_entry = {
        (group_last && final_half), tx_end, send_addr, tx_order, send_strb, send_data
    };
    wire direct_req = state == BUILD && direct_needed;
    wire [ENTRY_WIDTH-1:0] fifo_in = direct_req ? direct_entry : send_entry;
    wire fifo_wr_req = rst_n_i && (state == SEND || direct_req);
    wire fifo_push = fifo_wr_req && fifo_wr_ready;
    wire [ENTRY_WIDTH-1:0] fifo_out;
    assign {wcvt_wr_last_o,wcvt_wr_eaddr_o,wcvt_wr_saddr_o,wcvt_wr_order_o,
            wcvt_wr_strb_o,wcvt_wr_data_o} = fifo_out;

    axi_fifo #(.WIDTH(ENTRY_WIDTH), .DEPTH(2**W_BUF_ADDR_WIDTH)) u_wr_buffer (
        .clk_i(clk_i), .rst_n_i(rst_n_i),
        .wr_req_i(fifo_wr_req), .wr_wdata_i(fifo_in), .wr_ready_o(fifo_wr_ready),
        .rd_ready_i(wcvt_wr_ready_i), .rd_valid_o(wcvt_wr_valid_o),
        .rd_rdata_o(fifo_out), .full_o(wcvt_buf_full)
    );

    always @(posedge clk_i or negedge rst_n_i) begin
        if (!rst_n_i) begin
            state <= IDLE;
            tx_start <= 0; next_waddr <= 0; tx_len <= 0; tx_size <= 0;
            tx_burst <= 0; tx_order <= 0; tx_end <= 0; beat_count <= 0;
            tx_bad <= 0; tx_error <= 0;
            shadow_valid <= 0; shadow_aw <= 0;
            beat_data <= 0; beat_strb <= 0; beat_addr <= 0; beat_end <= 0;
            cursor <= 0; beat_last <= 0;
            group_valid <= 0; group_last <= 0; send_half <= 0; resume_build <= 0;
            group_base <= 0; group_data <= 0; group_strb <= 0;
            b_valid <= 0; b_data <= 0;
        end else begin
            if (b_valid && b_fifo_wr_ready_i) b_valid <= 0;
            if (aw_fire && !aw_idle) begin
                shadow_aw <= aw_fifo_rd_rdata_i;
                shadow_valid <= 1;
            end
            case (state)
                BUILD: begin
                    if (!same_group) begin
                        // Defensive flush before switching groups.
                        group_last <= 0;
                        send_half <= 0;
                        resume_build <= 1;
                        state <= SEND;
                    end else if (direct_needed) begin
                        if (fifo_wr_ready) begin
                            // First BL4 goes straight into the FIFO. Retain the
                            // second half for BL8 without rewriting the first.
                            group_base <= cursor_base;
                            group_data <= merged_data;
                            group_strb <= merged_strb;
                            group_last <= direct_last;
                            if (segment_end != beat_end)
                                cursor <= segment_end + 1'b1;
                            if (burst_mode) begin
                                group_valid <= 1;
                                send_half <= 1;
                                resume_build <= (segment_end != beat_end) || w_fire;
                                state <= SEND;
                            end else begin
                                group_valid <= 0;
                                if (direct_last) state <= RESP;
                                else if (segment_end != beat_end) state <= BUILD;
                                else state <= WAIT_W;
                            end
                        end
                    end else begin
                        group_valid <= 1;
                        group_base <= cursor_base;
                        group_data <= merged_data;
                        group_strb <= merged_strb;
                        state <= WAIT_W;
                    end
                end
                SEND: if (fifo_push) begin
                    if (!final_half) send_half <= 1;
                    else begin
                        group_valid <= 0;
                        send_half <= 0;
                        if (group_last) state <= RESP;
                        else if (resume_build) state <= BUILD;
                        else state <= WAIT_W;
                        if (overlap_ready) begin
                            group_valid <= 1;
                            group_base <= cursor_base;
                            group_data <= merged_data;
                            group_strb <= merged_strb;
                            state <= WAIT_W;
                        end
                    end
                end
                RESP: if (b_space) begin
                    b_valid <= 1;
                    b_data <= tx_error ? 2'b10 : 2'b00;
                    state <= IDLE;
                end
                default: begin end
            endcase

            if (start_tx) begin
                if (promote) shadow_valid <= 0;
                tx_start <= start_addr;
                next_waddr <= start_addr;
                tx_len <= start_len; tx_size <= start_size; tx_burst <= start_burst;
                tx_order <= start_order;
                tx_end <= start_end_index[DRAM_BURST_ADDR-1:0];
                beat_count <= 0;
                tx_bad <= start_bad;
                tx_error <= start_bad;
                group_valid <= 0;
                state <= start_bad ? DRAIN : WAIT_W;
            end
            if (w_fire) begin
                if (in_wlast != expected_last) tx_error <= 1;
                beat_count <= (idle_start ? 9'd0 : beat_count) + 1'b1;
                next_waddr <= next_addr(current_waddr,current_start,current_len,current_size,current_burst);
                if (current_bad) begin
                    state <= incoming_last ? RESP : DRAIN;
                end else begin
                    beat_data <= w_fifo_rd_rdata_i[AXI_DATA_WIDTH-1:0];
                    beat_strb <= w_fifo_rd_rdata_i[AXI_DATA_WIDTH+1 +: AXI_BYTES];
                    beat_addr <= current_waddr;
                    beat_end <= incoming_end;
                    cursor <= current_waddr;
                    beat_last <= incoming_last;
                    // The next beat can be captured while BL8's second
                    // half is being queued on the following cycle.
                    if (!(state == BUILD && direct_needed && burst_mode))
                        state <= BUILD;
                end
            end
        end
    end

`ifndef SYNTHESIS
    initial begin
        if (AXI_DATA_WIDTH < 8 || AXI_DATA_WIDTH > 1024 ||
            (AXI_DATA_WIDTH & (AXI_DATA_WIDTH-1)) != 0 ||
            DRAM_DATA_WIDTH < 8 || DRAM_DATA_WIDTH > 1024 ||
            (DRAM_DATA_WIDTH & (DRAM_DATA_WIDTH-1)) != 0 ||
            DRAM_CH != 1 || W_BUF_ADDR_WIDTH < 1 || TIME_TAG_WIDTH < 1 ||
            DRAM_BURST_WIDTH != DRAM_DATA_WIDTH*4 ||
            DRAM_BURST_BYTES*8 != DRAM_BURST_WIDTH ||
            DRAM_BURST_BYTES_LOG2 != $clog2(DRAM_BURST_BYTES) ||
            DRAM_BURST_ADDR != 32-DRAM_BURST_BYTES_LOG2) begin
            $display("ERROR axi_wr_cvt: inconsistent or unsupported parameters");
            $finish;
        end
    end
`endif
endmodule
