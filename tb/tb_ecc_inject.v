`timescale 1ns/1ps
module tb_ecc_inject;
    reg clk = 0;
    always #5 clk = ~clk;

    reg         we = 0;
    reg  [3:0]  addr = 0;
    reg  [31:0] data = 0;
    reg         inject_en = 0;
    reg  [38:0] mask = 0;

    wire [38:0] wr_cw, mem_q, rd_cw;
    wire [31:0] rd_data;
    wire        err_single, err_double, err_ovbit, err_corrected;
    wire [5:0]  syn;

    integer i, b, errors = 0;
    reg [31:0] exp;

    function [31:0] expdata(input integer n);
        expdata = 32'hDEADBEEF ^ (n * 32'h01010101);
    endfunction

    ecc_codec u_codec (
        .wr_data(data), .wr_codeword(wr_cw),
        .rd_codeword(rd_cw), .rd_data(rd_data),
        .err_single(err_single), .err_double(err_double),
        .err_ovbit(err_ovbit), .err_corrected(err_corrected),
        .syndrome(syn)
    );
    ecc_mem u_mem (.clk(clk), .we(we), .addr(addr), .wdata(wr_cw), .rdata(mem_q));
    ecc_error_injector u_inj (
        .inject_en(inject_en), .inject_mask(mask),
        .codeword_in(mem_q), .codeword_out(rd_cw)
    );

    initial begin
        // tulis 16 alamat
        for (i = 0; i < 16; i = i + 1) begin
            @(negedge clk);
            we = 1; addr = i; data = expdata(i);
        end
        @(negedge clk); we = 0;

        // 1) tanpa error
        for (i = 0; i < 16; i = i + 1) begin
            addr = i; #1;
            if (rd_data !== expdata(i) || err_single || err_double) begin
                $display("FAIL normal addr=%0d", i); errors = errors + 1;
            end
        end

        // 2) error 1 bit di semua 39 posisi
        inject_en = 1;
        for (b = 0; b < 39; b = b + 1) begin
            addr = b % 16; mask = 39'd1 << b; #1;
            if (rd_data !== expdata(b % 16) || err_double || !err_corrected ||
                (b == 38 ? !err_ovbit : !err_single)) begin
                $display("FAIL 1-bit b=%0d data=%h single=%b double=%b ovbit=%b corr=%b",
                         b, rd_data, err_single, err_double, err_ovbit, err_corrected);
                errors = errors + 1;
            end
        end

        // 3) error 2 bit (bit b dan b+1)
        for (b = 0; b < 38; b = b + 1) begin
            addr = b % 16; mask = (39'd1 << b) | (39'd1 << (b + 1)); #1;
            if (!err_double) begin
                $display("FAIL 2-bit b=%0d double=%b", b, err_double);
                errors = errors + 1;
            end
        end

        // 4) inject_en = 0 dengan mask aktif
        inject_en = 0; mask = 39'h7F_FFFF_FFFF;
        for (i = 0; i < 16; i = i + 1) begin
            addr = i; #1;
            if (rd_data !== expdata(i) || err_single || err_double) begin
                $display("FAIL en=0 addr=%0d", i); errors = errors + 1;
            end
        end

        if (errors == 0) $display("PASS: normal, 1-bit, 2-bit, dan enable=0 benar");
        else             $display("FAILED: %0d error", errors);
        $finish;
    end
endmodule
