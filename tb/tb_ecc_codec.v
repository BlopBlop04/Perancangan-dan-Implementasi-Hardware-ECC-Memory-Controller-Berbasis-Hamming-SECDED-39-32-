//==============================================================================
// tb_ecc_codec.v  -  Testbench self-checking codec SECDED (39,32)
// Penulis : Raden
//
// Skenario:
//   T1  Tanpa error     : decode(encode(d)) == d, tanpa flag
//   T2  Error 1 bit     : SEMUA 39 posisi bit, harus terkoreksi (data benar)
//   T3  Error 2 bit     : SEMUA 741 pasangan bit, harus terdeteksi (err_double)
//   T4  Pola khusus     : 0, all-1, 0xAAAAAAAA, 0x55555555, walking-1, walking-0
// Setiap skenario dijalankan pada banyak data acak + pola khusus.
//==============================================================================
`timescale 1ns/1ps

module tb_ecc_codec;
    localparam N_RANDOM = 200;

    reg  [31:0] wr_data;
    wire [38:0] wr_cw;
    reg  [38:0] rd_cw;
    wire [31:0] rd_data;
    wire        e_single, e_double, e_ovbit, e_corr;
    wire [5:0]  syn;

    ecc_codec dut (
        .wr_data(wr_data), .wr_codeword(wr_cw),
        .rd_codeword(rd_cw), .rd_data(rd_data),
        .err_single(e_single), .err_double(e_double),
        .err_ovbit(e_ovbit), .err_corrected(e_corr),
        .syndrome(syn)
    );

    integer pass_cnt, fail_cnt;
    integer t1_p, t1_f, t2_p, t2_f, t3_p, t3_f;
    integer a, b, n;
    reg [31:0] d;

    // --- pembangkit daftar data uji ---
    function [31:0] pick;
        input integer idx;
        begin
            case (idx)
                0: pick = 32'h0000_0000;
                1: pick = 32'hFFFF_FFFF;
                2: pick = 32'hAAAA_AAAA;
                3: pick = 32'h5555_5555;
                4: pick = 32'h8000_0001;
                5: pick = 32'hDEAD_BEEF;
                default: pick = $random;
            endcase
        end
    endfunction

    task check;
        input        cond;
        input [255:0] name;
        input integer grp;
        begin
            if (cond) begin
                pass_cnt = pass_cnt + 1;
                case (grp) 1: t1_p = t1_p + 1; 2: t2_p = t2_p + 1; 3: t3_p = t3_p + 1; endcase
            end else begin
                fail_cnt = fail_cnt + 1;
                case (grp) 1: t1_f = t1_f + 1; 2: t2_f = t2_f + 1; 3: t3_f = t3_f + 1; endcase
                $display("[FAIL] %0s  data=%h cw=%h rd=%h syn=%0d s=%b d=%b ov=%b",
                         name, wr_data, rd_cw, rd_data, syn, e_single, e_double, e_ovbit);
            end
        end
    endtask

    initial begin
        pass_cnt = 0; fail_cnt = 0;
        t1_p = 0; t1_f = 0; t2_p = 0; t2_f = 0; t3_p = 0; t3_f = 0;

        // sanity: data 0 -> codeword 0
        wr_data = 32'd0; rd_cw = 39'd0; #1;
        if (wr_cw !== 39'd0) begin
            $display("[FAIL] encode(0) != 0 : %h", wr_cw);
            fail_cnt = fail_cnt + 1;
        end

        for (n = 0; n < (6 + N_RANDOM); n = n + 1) begin
            d = pick(n);
            wr_data = d; #1;

            // ---------- T1: tanpa error ----------
            rd_cw = wr_cw; #1;
            check((rd_data === d) && !e_single && !e_double && !e_ovbit && (syn == 6'd0),
                  "T1 no-error", 1);

            // ---------- T2: error 1 bit (39 posisi) ----------
            for (a = 0; a < 39; a = a + 1) begin
                rd_cw = wr_cw ^ (39'd1 << a); #1;
                check((rd_data === d) && !e_double && e_corr && (e_single ^ e_ovbit),
                      "T2 single-bit", 2);
                // bit paritas keseluruhan (a==38) harus ditandai err_ovbit
                if (a == 38)
                    check(e_ovbit && !e_single, "T2 ovbit-flag", 2);
                else
                    check(e_single && !e_ovbit, "T2 single-flag", 2);
            end

            // ---------- T3: error 2 bit (741 pasangan) ----------
            for (a = 0; a < 38; a = a + 1)
                for (b = a + 1; b < 39; b = b + 1) begin
                    rd_cw = wr_cw ^ (39'd1 << a) ^ (39'd1 << b); #1;
                    check(e_double && !e_single && !e_ovbit && !e_corr,
                          "T3 double-bit", 3);
                end
        end

        // ---------- T4: walking-1 / walking-0 ----------
        for (a = 0; a < 32; a = a + 1) begin
            d = 32'd1 << a; wr_data = d; #1;
            rd_cw = wr_cw; #1;
            check(rd_data === d && !e_single && !e_double, "T4 walk1 clean", 1);
            rd_cw = wr_cw ^ (39'd1 << (a % 39)); #1;
            check(rd_data === d && e_corr, "T4 walk1 1-bit", 2);

            d = ~(32'd1 << a); wr_data = d; #1;
            rd_cw = wr_cw; #1;
            check(rd_data === d && !e_single && !e_double, "T4 walk0 clean", 1);
            rd_cw = wr_cw ^ (39'd1 << ((a + 7) % 39)); #1;
            check(rd_data === d && e_corr, "T4 walk0 1-bit", 2);
        end

        // ---------- Ringkasan ----------
        $display("=======================================================");
        $display(" T1 tanpa error : PASS=%0d FAIL=%0d", t1_p, t1_f);
        $display(" T2 error 1-bit : PASS=%0d FAIL=%0d", t2_p, t2_f);
        $display(" T3 error 2-bit : PASS=%0d FAIL=%0d", t3_p, t3_f);
        $display(" TOTAL          : PASS=%0d FAIL=%0d", pass_cnt, fail_cnt);
        if (fail_cnt == 0) $display(" HASIL: *** SEMUA TEST LULUS (100%%) ***");
        else               $display(" HASIL: *** ADA TEST GAGAL ***");
        $display("=======================================================");
        $finish;
    end
endmodule
