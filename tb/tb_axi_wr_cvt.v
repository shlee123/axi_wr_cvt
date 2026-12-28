`timescale 1ns/1ps
// Byte-addressed reference model and randomized ready stalls.
module tb_axi_wr_cvt;
    parameter AXI_DATA_WIDTH = 1024;
    parameter DRAM_DATA_WIDTH = 128;
    localparam AXI_BYTES = AXI_DATA_WIDTH/8;
    localparam BL_BITS = DRAM_DATA_WIDTH*4;
    localparam BL_BYTES = BL_BITS/8;
    localparam GR_BYTES = 2*BL_BYTES;
    localparam ADDR_BITS = 32-$clog2(BL_BYTES);
    localparam TAG_BITS = 5;
    // Optional VCD dumping for Icarus/GTKWave or other VCD viewers.
    reg [8*512-1:0] vcd_path;
    initial begin
        if ($value$plusargs("VCD=%s", vcd_path)) begin
            $dumpfile(vcd_path);
            $dumpvars(0, tb_axi_wr_cvt);
        end
    end
    reg clk=0;
    always #5 clk=~clk;
    reg rst_n=0, mode=0;
    reg aw_valid=0, w_valid=0;
    reg [44+TAG_BITS:0] aw_payload=0;
    reg [AXI_DATA_WIDTH+AXI_BYTES:0] w_payload=0;
    wire aw_ready, w_ready, b_req, waiting_w, full, out_valid;
    wire [1:0] b_data;
    reg b_ready=0, out_ready=0;
    reg force_ready=0, block_outputs=0, rate_check=0, rate_started=0;
    wire [TAG_BITS-1:0] out_order;
    wire [ADDR_BITS-1:0] out_saddr, out_eaddr;
    wire out_last;
    wire [BL_BYTES-1:0] out_strb;
    wire [BL_BITS-1:0] out_data;

    axi_wr_cvt #(.AXI_DATA_WIDTH(AXI_DATA_WIDTH), .DRAM_DATA_WIDTH(DRAM_DATA_WIDTH),
                 .W_BUF_ADDR_WIDTH(2)) dut (
        .clk_i(clk), .rst_n_i(rst_n), .burst_mode(mode),
        .aw_fifo_rd_valid_i(aw_valid), .aw_fifo_rd_rdata_i(aw_payload),
        .aw_fifo_rd_ready_o(aw_ready), .w_fifo_rd_valid_i(w_valid),
        .w_fifo_rd_rdata_i(w_payload), .w_fifo_rd_ready_o(w_ready),
        .b_fifo_wr_req_o(b_req), .b_fifo_wr_wdata_o(b_data), .b_fifo_wr_ready_i(b_ready),
        .waiting_w_cmd_o(waiting_w), .wcvt_wr_order_o(out_order),
        .wcvt_wr_saddr_o(out_saddr), .wcvt_wr_eaddr_o(out_eaddr),
        .wcvt_wr_last_o(out_last), .wcvt_wr_strb_o(out_strb), .wcvt_wr_data_o(out_data),
        .wcvt_buf_full(full), .wcvt_wr_valid_o(out_valid), .wcvt_wr_ready_i(out_ready)
    );

    task fail;
        begin $display("TEST FAILED"); $finish; end
    endtask

    reg [AXI_DATA_WIDTH-1:0] wd [0:255];
    reg [AXI_BYTES-1:0] ws [0:255];
    reg wl [0:255];
    localparam MAX_ENTRIES=65536, MAX_TX=2048;
    reg [BL_BITS-1:0] exp_data [0:MAX_ENTRIES-1];
    reg [BL_BYTES-1:0] exp_strb [0:MAX_ENTRIES-1], exp_known [0:MAX_ENTRIES-1];
    reg [ADDR_BITS-1:0] exp_s [0:MAX_ENTRIES-1], exp_e [0:MAX_ENTRIES-1];
    reg [TAG_BITS-1:0] exp_tag [0:MAX_ENTRIES-1];
    reg exp_last [0:MAX_ENTRIES-1];
    reg [1:0] exp_b [0:MAX_TX-1];
    integer head=0, tail=0, b_head=0, b_tail=0, cycles=0, checks=0;
    reg [31:0] rng=32'h31415926, ready_rng=32'h12345678;
    function [31:0] advance;
        input [31:0] x;
        begin advance = x*32'd1664525 + 32'd1013904223; end
    endfunction
    reg [2*BL_BITS-1:0] model_data;
    reg [2*BL_BYTES-1:0] model_strb, model_known;
    integer model_base, model_group, model_active, model_end, model_tag;
    integer k;
    task flush_group;
        input is_last;
        integer halves, h;
        begin
            if (model_active) begin
                halves = mode ? 2 : 1;
                for (h=0; h<halves; h=h+1) begin
                    if (tail >= MAX_ENTRIES) begin $display("FAIL scoreboard overflow"); fail; end
                    exp_data[tail] = model_data[h*BL_BITS +: BL_BITS];
                    exp_strb[tail] = model_strb[h*BL_BYTES +: BL_BYTES];
                    exp_known[tail] = model_known[h*BL_BYTES +: BL_BYTES];
                    exp_s[tail] = (model_base / BL_BYTES) + h;
                    exp_e[tail] = model_end;
                    exp_tag[tail] = model_tag;
                    exp_last[tail] = is_last && (h == halves-1);
                    tail=tail+1;
                end
                model_active=0;
            end
        end
    endtask

    function integer addr_at;
        input integer addr, idx, n, size, burst;
        integer bytes, span, base, aligned;
        begin
            bytes=1<<size; span=n*bytes;
            aligned=(addr/bytes)*bytes;
            if (burst==2) begin
                base=(addr/span)*span;
                addr_at=base+((addr-base+idx*bytes)%span);
            end else if (idx==0) addr_at=addr;
            else addr_at=aligned+idx*bytes;
        end
    endfunction

    // fault 0 normal, 1 early WLAST, 2 missing final WLAST.
    task plan;
        input integer addr, len, size, burst, tag, fault;
        output integer actual;
        integer n, bytes, final_a, final_b, bad, i, j, a, end_a, bus_base;
        integer byte_a, base, off, span;
        begin
            n=len+1; bytes=1<<size; span=n*bytes;
            final_a=addr_at(addr,n-1,n,size,burst);
            final_b=(final_a/bytes)*bytes+bytes-1;
            bad=(burst!=1 && burst!=2) || bytes>AXI_BYTES ||
                (burst==2 && (!(n==2 || n==4 || n==8 || n==16) || addr%bytes!=0)) ||
                (final_b/4096 != addr/4096);
            actual=n;
            if (fault==1 && n>1) actual=(n+1)/2;
            if (b_tail >= MAX_TX) begin $display("FAIL response overflow"); fail; end
            exp_b[b_tail] = (bad || fault!=0) ? 2'b10 : 2'b00;
            b_tail=b_tail+1;
            model_active=0;
            model_group=mode ? GR_BYTES : BL_BYTES;
            model_end=final_b/BL_BYTES;
            model_tag=tag;
            for (i=0; i<actual; i=i+1) begin
                wl[i] = (i==actual-1) && fault!=2;
                for (j=0; j<AXI_BYTES; j=j+1) begin
                    rng=advance(rng); wd[i][j*8 +: 8]=rng[31:24];
                    rng=advance(rng);
                    // Include zero-strobe beats and illegal lanes to test masking.
                    ws[i][j] = (i%7 != 3) && (rng[31:29] != 0);
                end
                if (!bad) begin
                    a=addr_at(addr,i,n,size,burst);
                    end_a=(a/bytes)*bytes+bytes-1;
                    bus_base=(a/AXI_BYTES)*AXI_BYTES;
                    for (j=0; j<AXI_BYTES; j=j+1) begin
                        byte_a=bus_base+j;
                        if (byte_a>=a && byte_a<=end_a) begin
                            base=(byte_a/model_group)*model_group;
                            if (model_active && base!=model_base) flush_group(0);
                            if (!model_active) begin
                                model_active=1; model_base=base;
                                model_data=0; model_strb=0; model_known=0;
                            end
                            off=byte_a-base;
                            model_data[off*8 +: 8]=wd[i][j*8 +: 8];
                            model_strb[off]=ws[i][j];
                            model_known[off]=1;
                        end
                    end
                end
            end
            if (!bad) flush_group(1);
        end
    endtask

    reg hold_out=0, hold_b=0;
    reg [1+2*ADDR_BITS+TAG_BITS+BL_BYTES+BL_BITS-1:0] saved_out;
    reg [1:0] saved_b;
    wire [1+2*ADDR_BITS+TAG_BITS+BL_BYTES+BL_BITS-1:0] out_payload =
        {out_last,out_eaddr,out_saddr,out_order,out_strb,out_data};
    integer byte_idx;
    always @(posedge clk) begin
        cycles=cycles+1;
        if (cycles>300000) begin $display("FAIL timeout head=%0d/%0d b=%0d/%0d",head,tail,b_head,b_tail); fail; end
        if (!rst_n) begin
            hold_out=0; hold_b=0; rate_started=0;
            if (aw_ready || w_ready || b_req || out_valid || full || waiting_w) begin
                $display("FAIL reset handshake"); fail;
            end
        end else begin
            if (!rate_check) rate_started=0;
            else if (w_valid && w_ready) begin
                rate_started=1;
                if (w_payload[AXI_DATA_WIDTH]) rate_started=0;
            end else if (rate_started && w_valid && !w_ready) begin
                $display("FAIL throughput bubble"); fail;
            end
            if (hold_out && (!out_valid || out_payload !== saved_out)) begin
                $display("FAIL scheduler changed while stalled"); fail;
            end
            if (hold_b && (!b_req || b_data !== saved_b)) begin
                $display("FAIL B changed while stalled"); fail;
            end
            hold_out=out_valid && !out_ready; saved_out=out_payload;
            hold_b=b_req && !b_ready; saved_b=b_data;
            if (out_valid && out_ready) begin
                if (head>=tail) begin $display("FAIL unexpected entry"); fail; end
                if (out_saddr !== exp_s[head] || out_eaddr !== exp_e[head] ||
                    out_order !== exp_tag[head] || out_last !== exp_last[head] ||
                    out_strb !== exp_strb[head]) begin
                    $display("FAIL entry %0d got s=%h e=%h tag=%h last=%b strb=%h expected s=%h e=%h tag=%h last=%b strb=%h",
                        head,out_saddr,out_eaddr,out_order,out_last,out_strb,
                        exp_s[head],exp_e[head],exp_tag[head],exp_last[head],exp_strb[head]); fail;
                end
                for (byte_idx=0; byte_idx<BL_BYTES; byte_idx=byte_idx+1)
                    if (exp_known[head][byte_idx] &&
                        out_data[byte_idx*8 +: 8] !== exp_data[head][byte_idx*8 +: 8]) begin
                        $display("FAIL data entry=%0d byte=%0d",head,byte_idx); fail;
                    end
                head=head+1; checks=checks+1;
            end
            if (b_req && b_ready) begin
                if (b_head>=b_tail || b_data !== exp_b[b_head]) begin
                    $display("FAIL B response index=%0d got=%b expected=%b",b_head,b_data,exp_b[b_head]); fail;
                end
                b_head=b_head+1;
            end
        end
    end
    always @(negedge clk) begin
        ready_rng=advance(ready_rng);
        out_ready=rst_n && !block_outputs && (force_ready || ready_rng[31:30]!=0);
        b_ready=rst_n && !block_outputs && (force_ready || ready_rng[27:26]==0);
    end

    // Drive AW and the first W together, then hold each channel until accepted.
    task run_tx;
        input integer addr, len, size, burst, tag, fault;
        integer actual, i, aw_done, w_done;
        begin
            plan(addr,len,size,burst,tag,fault,actual);
            @(negedge clk);
            aw_payload={tag[TAG_BITS-1:0],size[2:0],burst[1:0],len[7:0],addr[31:0]};
            aw_valid=1;
            for (i=0; i<actual; i=i+1) begin
                w_payload={ws[i],wl[i],wd[i]};
                w_valid=1; aw_done=0; w_done=0;
                while (!w_done) begin
                    @(posedge clk);
                    if (aw_valid && aw_ready) aw_done=1;
                    if (w_valid && w_ready) w_done=1;
                    @(negedge clk);
                    if (aw_done) aw_valid=0;
                end
                w_valid=0;
            end
            if (aw_valid) begin $display("FAIL AW not accepted with W"); fail; end
        end
    endtask
    // Present the next AW on the previous transaction's final W handshake.
    task back_to_back;
        integer actual, done_aw, done_w;
        reg [AXI_DATA_WIDTH+AXI_BYTES:0] first_w, last_w, next_w;
        reg [44+TAG_BITS:0] next_aw;
        begin
            plan('h6000,1,0,1,3,0,actual);
            first_w={ws[0],wl[0],wd[0]};
            last_w={ws[1],wl[1],wd[1]};
            plan('h6040,0,0,1,4,0,actual);
            next_w={ws[0],wl[0],wd[0]};
            next_aw={5'd4,3'd0,2'd1,8'd0,32'h6040};
            @(negedge clk);
            aw_payload={5'd3,3'd0,2'd1,8'd1,32'h6000};
            w_payload=first_w; aw_valid=1; w_valid=1;
            done_aw=0; done_w=0;
            while (!done_aw || !done_w) begin
                @(posedge clk);
                if (aw_valid && aw_ready) done_aw=1;
                if (w_valid && w_ready) done_w=1;
                @(negedge clk);
                if (done_aw) aw_valid=0;
                if (done_w) w_valid=0;
            end
            aw_payload=next_aw; w_payload=last_w; aw_valid=1; w_valid=1;
            @(posedge clk);
            if (!(aw_ready && w_ready)) begin
                $display("FAIL simultaneous next AW and final W"); fail;
            end
            @(negedge clk);
            aw_valid=0; w_valid=0;
            w_payload=next_w; w_valid=1;
            done_w=0;
            while (!done_w) begin
                @(posedge clk);
                if (w_ready) done_w=1;
                @(negedge clk);
            end
            w_valid=0;
        end
    endtask

    task drain;
        begin
            while (head!=tail || b_head!=b_tail) @(negedge clk);
            repeat (3) @(negedge clk);
            if (out_valid || b_req) begin $display("FAIL unexpected pending output"); fail; end
        end
    endtask

    integer m, t, sz, n, a, b, fault;
    initial begin
        if (!$value$plusargs("SEED=%d",rng)) rng=32'h31415926;
        ready_rng=rng ^ 32'h12345678;
        repeat (3) @(negedge clk);
        rst_n=1;
        for (m=0; m<2; m=m+1) begin
            mode=m;
            run_tx('h1000,7,0,1,1,0);
            run_tx('h1003,7,((AXI_BYTES>=4)?2:0),1,2,0);
            sz=($clog2(AXI_BYTES)>5)?5:$clog2(AXI_BYTES);
            run_tx('h1080+((sz>0)?(1<<sz):0),7,sz,2,3,0);
            run_tx('h1000,15,((AXI_BYTES>=16)?4:0),1,4,1);
            run_tx('h1000,7,0,1,5,2);
            run_tx('h1fff,3,0,1,6,0);
            run_tx('h1000,3,0,0,7,0);
            run_tx('h1000,2,0,2,8,0);
            if (AXI_BYTES>1) run_tx('h1001,3,1,2,9,0);
            run_tx('h2000,255,0,1,10,0);
            for (t=0; t<50; t=t+1) begin
                rng=advance(rng); sz=(rng[31:24] % ($clog2(AXI_BYTES)+1));
                rng=advance(rng); n=1+(rng[31:24]%16);
                rng=advance(rng); b=(rng[31] && (n==2 || n==4 || n==8 || n==16))?2:1;
                rng=advance(rng); a='h3000+(rng[31:16]%2048);
                if (b==2) a=(a/(1<<sz))*(1<<sz);
                rng=advance(rng); fault=(rng[31:29]==0 && n>1)?1:0;
                run_tx(a,n-1,sz,b,t+11,fault);
            end
            drain;
            if (AXI_BYTES<=BL_BYTES) begin
                force_ready=1; rate_check=1;
                run_tx('h4000,31,$clog2(AXI_BYTES),1,1,0);
                rate_check=0;
                drain;
                force_ready=0;
            end
            force_ready=1;
            back_to_back;
            drain;
            force_ready=0;
            // Reset with a queued entry and a stalled response.
            block_outputs=1;
            run_tx('h5000,0,0,1,2,0);
            while (!out_valid || !b_req) @(negedge clk);
            rst_n=0;
            head=tail; b_head=b_tail;
            repeat (3) @(negedge clk);
            block_outputs=0;
            if (m==0) mode=1;
            rst_n=1;
        end
        $display("PASS axi_wr_cvt AXI=%0d DRAM=%0d entries=%0d responses=%0d checks=%0d cycles=%0d",
                 AXI_DATA_WIDTH,DRAM_DATA_WIDTH,head,b_head,checks,cycles);
        $finish;
    end
endmodule
