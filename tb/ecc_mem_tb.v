`timescale 1ns/1ps
module ecc_mem_tb;
    reg         clk = 0;
    reg         we  = 0;
    reg  [3:0]  addr = 0;
    reg  [38:0] wdata = 0;
    wire [38:0] rdata;
    integer i, errors = 0;

    ecc_mem dut (.clk(clk), .we(we), .addr(addr), .wdata(wdata), .rdata(rdata));
    always #5 clk = ~clk;

    function [38:0] pattern(input integer n);
        pattern = {n[6:0], 32'hA5A5_0000 ^ (n * 32'h1111_1111)};
    endfunction

    initial begin
        // tulis semua alamat
        for (i = 0; i < 16; i = i + 1) begin
            @(negedge clk);
            we = 1; addr = i; wdata = pattern(i);
        end
        @(negedge clk); we = 0;

        // baca dan cek semua alamat
        for (i = 0; i < 16; i = i + 1) begin
            addr = i; #1;
            if (rdata !== pattern(i)) begin
                $display("FAIL addr=%0d exp=%h got=%h", i, pattern(i), rdata);
                errors = errors + 1;
            end
        end

        if (errors == 0) $display("PASS: semua 16 alamat benar");
        else             $display("FAILED: %0d error", errors);
        $finish;
    end
endmodule
