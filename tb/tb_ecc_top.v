`timescale 1ns/1ps
module tb_ecc_top;
    reg clk = 0, rst_n = 0;
    reg valid = 0, we = 0;
    reg [7:0] addr = 0;
    reg [31:0] wdata = 0;
    wire [31:0] rdata;
    wire ready, err, busy;

    ecc_top dut (.clk(clk), .rst_n(rst_n), .valid(valid), .we(we), .addr(addr),
        .wdata(wdata), .rdata(rdata), .ready(ready), .err(err), .busy(busy));

    always #5 clk = ~clk;

    integer fails = 0;
    integer b;
    reg [31:0] r;
    reg        e;

    task xfer(input w, input [7:0] a, input [31:0] d, output [31:0] rd, output ee);
        begin
            @(posedge clk); #1;
            valid = 1; we = w; addr = a; wdata = d;
            @(posedge clk);
            while (!ready) @(posedge clk);
            rd = rdata; ee = err;
            #1 valid = 0;
        end
    endtask

    task check(input [255:0] name, input [31:0] got, input [31:0] exp);
        begin
            if (got !== exp) begin
                $display("FAIL %0s: got %h expected %h", name, got, exp);
                fails = fails + 1;
            end else
                $display("ok   %0s", name);
        end
    endtask

    localparam CTRL = 8'h80, STATUS = 8'h84, INJL = 8'h88, INJH = 8'h8C,
               SEC = 8'h90, DED = 8'h94, ERRA = 8'h98;

    initial begin
        #22 rst_n = 1;

        // INIT: baca alamat yang belum pernah ditulis harus 0 tanpa error
        xfer(0, 8'h14, 0, r, e);   check("read tanpa tulis (alamat 5)", r, 32'h0);
        check("tanpa error di alamat 5", {31'b0, e}, 0);

        // tulis-baca normal
        xfer(1, 8'h00, 32'h12345678, r, e);
        xfer(0, 8'h00, 0, r, e);   check("baca balik word 0", r, 32'h12345678);
        check("err = 0", {31'b0, e}, 0);

        // injeksi 1 bit di jalur baca -> dikoreksi
        xfer(1, 8'h04, 32'hCAFEBABE, r, e);      // word 1
        xfer(1, CTRL, 32'h3, r, e);              // ECC_EN=1, INJ_EN=1
        xfer(1, INJL, 32'h00000020, r, e);       // flip bit 5
        xfer(0, 8'h04, 0, r, e);   check("SEC: data terkoreksi", r, 32'hCAFEBABE);
        check("SEC: err = 0", {31'b0, e}, 0);
        xfer(0, SEC, 0, r, e);     check("SEC_CNT = 1", r, 1);
        xfer(0, STATUS, 0, r, e);  check("SEC_FLAG set", r[1], 1);
        xfer(0, ERRA, 0, r, e);    check("ERR_ADDR = 1", r, 1);

        // injeksi hanya di jalur baca: matikan injector, memori tetap bersih
        xfer(1, CTRL, 32'h1, r, e);
        xfer(1, STATUS, 32'h6, r, e);
        xfer(0, 8'h04, 0, r, e);   check("tanpa injeksi: data benar", r, 32'hCAFEBABE);
        xfer(0, SEC, 0, r, e);     check("SEC_CNT tetap 1", r, 1);
        xfer(0, STATUS, 0, r, e);  check("SEC_FLAG tidak set lagi", r[1], 0);

        // injeksi 2 bit -> terdeteksi
        xfer(1, 8'h08, 32'hDEADBEEF, r, e);      // word 2
        xfer(1, CTRL, 32'h3, r, e);
        xfer(1, INJL, 32'h00000208, r, e);       // flip bit 3 dan 9
        xfer(0, 8'h08, 0, r, e);
        check("DED: err = 1", {31'b0, e}, 1);
        xfer(0, DED, 0, r, e);     check("DED_CNT = 1", r, 1);
        xfer(0, STATUS, 0, r, e);  check("DED_FLAG set", r[2], 1);
        xfer(0, ERRA, 0, r, e);    check("ERR_ADDR = 2", r, 2);

        // error di bit paritas keseluruhan (bit 38) dihitung sebagai SEC
        xfer(1, 8'h0C, 32'h0BADF00D, r, e);      // word 3
        xfer(1, INJL, 32'h0, r, e);
        xfer(1, INJH, 32'h40, r, e);             // flip bit 38
        xfer(0, 8'h0C, 0, r, e);   check("bit paritas total: data benar", r, 32'h0BADF00D);
        check("bit paritas total: err = 0", {31'b0, e}, 0);
        xfer(0, SEC, 0, r, e);     check("SEC_CNT = 2", r, 2);

        // W1C flag dan CLR_CNT
        xfer(1, STATUS, 32'h6, r, e);
        xfer(0, STATUS, 0, r, e);  check("flag terhapus (W1C)", r[2:1], 0);
        xfer(1, CTRL, 32'h7, r, e);              // CLR_CNT + INJ_EN + ECC_EN
        xfer(0, SEC, 0, r, e);     check("SEC_CNT dikosongkan", r, 0);
        xfer(0, DED, 0, r, e);     check("DED_CNT dikosongkan", r, 0);
        xfer(0, CTRL, 0, r, e);    check("CLR_CNT self-clear", r, 3);

        // ECC_EN = 0: error tidak dihitung
        xfer(1, INJH, 32'h0, r, e);
        xfer(1, INJL, 32'h00000208, r, e);
        xfer(1, CTRL, 32'h2, r, e);              // ECC_EN=0, INJ_EN=1
        xfer(0, 8'h08, 0, r, e);
        check("ECC_EN=0: err = 0", {31'b0, e}, 0);
        xfer(0, DED, 0, r, e);     check("ECC_EN=0: DED_CNT tetap 0", r, 0);

        // sapu semua 39 posisi error 1 bit
        xfer(1, CTRL, 32'h3, r, e);
        for (b = 0; b < 39; b = b + 1) begin
            xfer(1, INJL, (b < 32) ? (32'h1 << b) : 32'h0, r, e);
            xfer(1, INJH, (b >= 32) ? (32'h1 << (b - 32)) : 32'h0, r, e);
            xfer(0, 8'h00, 0, r, e);
            if (r !== 32'h12345678 || e) begin
                $display("FAIL sapu bit %0d: data=%h err=%b", b, r, e);
                fails = fails + 1;
            end
        end
        $display("sapu 39 posisi selesai");

        // alamat register tidak terdefinisi
        xfer(0, 8'hA0, 0, r, e);   check("register tak terdefinisi = 0", r, 0);
        xfer(1, 8'hA0, 32'hFFFFFFFF, r, e);

        if (fails == 0) $display("SEMUA TES LULUS");
        else            $display("%0d TES GAGAL", fails);
        $finish;
    end

    initial begin #200000 $display("TIMEOUT"); $finish; end
endmodule
