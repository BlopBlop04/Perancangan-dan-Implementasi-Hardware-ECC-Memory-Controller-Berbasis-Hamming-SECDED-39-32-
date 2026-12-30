//==============================================================================
// tb_ecc_top_e2e.v - Verifikasi END-TO-END ecc_top (bus -> ctrl -> codec -> mem)
// Penulis : Raden
//
// Melengkapi tb_ecc_top.v (smoke test).  Yang ditambahkan:
//   E1  Reset & INIT          : memori 0 setelah reset, nilai reset register, valid saat INIT
//   E2  Peta alamat memori    : 16 kata, tidak ada crosstalk, alias addr[1:0] / addr[6]
//   E3  Sapu 1-bit            : 39 posisi x 16 alamat, via scoreboard
//   E4  Sapu 2-bit            : 741 pasangan, flag err, DED_CNT, ERR_ADDR
//   E5  Error 3-bit (INFO)    : karakterisasi batas kemampuan SECDED (bukan pass/fail)
//   E6  Register              : RW, RO, W1C, sticky, alamat tak terdefinisi
//   E7  ECC_EN = 0            : flag/counter tidak berubah
//   E8  Counter saturating    : deteksi lebar counter, bandingkan dengan spesifikasi
//   E9  Lokasi injector       : jalur baca vs jalur tulis (spesifikasi 5.3 butir 2)
//   E10 Penahanan sinyal bus  : master mengubah bus setelah transaksi diterima
//   E11 Latensi transaksi     : INFO untuk laporan
//   E12 Regresi acak          : 6000 transaksi acak + scoreboard referensi
//   E13 Reset di tengah kerja : reset saat transaksi, semua kembali ke nilai awal
// Monitor protokol aktif sepanjang simulasi (ready 1 siklus, tidak ada X, dst).
//
// Hasil: FAIL = bug / pelanggaran.  DEVIASI = beda dari dokumen spesifikasi
// (perlu keputusan tim: ubah RTL atau perbarui dokumen).  INFO = pengamatan.
//==============================================================================
`timescale 1ns/1ps

module tb_ecc_top_e2e;
    localparam [7:0] R_CTRL = 8'h80, R_STATUS = 8'h84, R_INJL = 8'h88, R_INJH = 8'h8C,
                     R_SEC  = 8'h90, R_DED    = 8'h94, R_ERRA = 8'h98;

    reg         clk = 0, rst_n = 0, valid = 0, we = 0;
    reg  [7:0]  addr = 0;
    reg  [31:0] wdata = 0;
    wire [31:0] rdata;
    wire        ready, err, busy;

    ecc_top dut (.clk(clk), .rst_n(rst_n), .valid(valid), .we(we), .addr(addr),
                 .wdata(wdata), .rdata(rdata), .ready(ready), .err(err), .busy(busy));

    always #5 clk = ~clk;

    // ---------------- penghitung hasil ----------------
    integer fails = 0, devs = 0, infos = 0, checks = 0;
    integer seed  = 32'h5EED1234;
    integer lat   = 0;
    integer cnt_max = 255;              // diperbarui oleh E8 (lebar counter yang terdeteksi)
    reg [1023:0] sec_name;
    integer sec_f0, sec_c0;

    // ---------------- monitor protokol ----------------
    reg     mon_en   = 0;
    reg     ready_q  = 0;
    integer since_rst = 0;
    always @(posedge clk) begin
        if (!rst_n) begin
            since_rst <= 0;
            ready_q   <= 0;
        end else begin
            since_rst <= since_rst + 1;
            ready_q   <= ready;
            if (mon_en) begin
                if (ready && ready_q) begin
                    fails = fails + 1; $display("[FAIL] MONITOR: ready aktif lebih dari 1 siklus (t=%0t)", $time);
                end
                if (ready && since_rst < 17) begin
                    fails = fails + 1; $display("[FAIL] MONITOR: ready muncul saat INIT (t=%0t)", $time);
                end
                if ((^{ready, err, busy}) === 1'bx) begin
                    fails = fails + 1; $display("[FAIL] MONITOR: ready/err/busy bernilai X (t=%0t)", $time);
                end
                if (ready && ((^rdata) === 1'bx)) begin
                    fails = fails + 1; $display("[FAIL] MONITOR: rdata bernilai X saat ready (t=%0t)", $time);
                end
            end
        end
    end

    // ---------------- transaksi bus ----------------
    // master menahan valid/we/addr/wdata sampai ready (syarat controller saat ini)
    task xfer;
        input         w;
        input  [7:0]  a;
        input  [31:0] d;
        output [31:0] rd;
        output        ee;
        begin
            @(negedge clk);
            valid = 1; we = w; addr = a; wdata = d;
            lat = 0;
            @(negedge clk);
            lat = 1;
            while (!ready) begin @(negedge clk); lat = lat + 1; end
            rd = rdata; ee = err;
            valid = 0;
        end
    endtask

    task chk;
        input [1023:0] name;
        input [31:0]  got;
        input [31:0]  exp;
        begin
            checks = checks + 1;
            if (got !== exp) begin
                fails = fails + 1;
                $display("[FAIL] %0s: got %h expected %h (t=%0t)", name, got, exp, $time);
            end
        end
    endtask

    task info; input [1023:0] msg; begin infos = infos + 1; $display("[INFO] %0s", msg); end endtask
    task dev;  input [1023:0] msg; begin devs  = devs  + 1; $display("[DEVIASI] %0s", msg); end endtask

    task sec_begin; input [1023:0] n; begin sec_name = n; sec_f0 = fails; sec_c0 = checks; $display("--- %0s", n); end endtask
    task sec_end;
        begin
            if (fails == sec_f0) $display("    PASS  (%0d cek)", checks - sec_c0);
            else                 $display("    FAIL  (%0d kegagalan pada bagian ini)", fails - sec_f0);
        end
    endtask

    // ---------------- model referensi (tingkat spesifikasi, tanpa duplikasi codec) ----------------
    reg [38:0] m_mask;
    reg        m_ecc, m_inj, m_sf, m_df;
    integer    m_sec, m_ded;
    reg [3:0]  m_erra;
    reg [31:0] m_mem [0:15];

    task model_reset;
        integer k;
        begin
            m_ecc = 1; m_inj = 0; m_mask = 0; m_sec = 0; m_ded = 0;
            m_sf = 0; m_df = 0; m_erra = 0;
            for (k = 0; k < 16; k = k + 1) m_mem[k] = 32'd0;
        end
    endtask

    function integer pop39;
        input [38:0] m;
        integer k;
        begin
            pop39 = 0;
            for (k = 0; k < 39; k = k + 1) if (m[k]) pop39 = pop39 + 1;
        end
    endfunction

    task nxt; output [31:0] v; begin v = $random(seed); end endtask

    task mwr;                                   // tulis memori + perbarui model
        input [7:0]  a;
        input [31:0] d;
        reg [31:0] r; reg e;
        begin
            xfer(1, a, d, r, e);
            chk("err harus 0 pada tulis", e, 0);
            m_mem[a[5:2]] = d;
        end
    endtask

    task set_ctrl;
        input ecc; input inj; input clr;
        reg [31:0] r; reg e;
        begin
            xfer(1, R_CTRL, {29'b0, clr, inj, ecc}, r, e);
            m_ecc = ecc; m_inj = inj;
            if (clr) begin m_sec = 0; m_ded = 0; end
        end
    endtask

    task set_mask;
        input [38:0] m;
        reg [31:0] r; reg e;
        begin
            xfer(1, R_INJL, m[31:0], r, e);
            xfer(1, R_INJH, {25'b0, m[38:32]}, r, e);
            m_mask = m;
        end
    endtask

    task w1c;
        input [31:0] bits;
        reg [31:0] r; reg e;
        begin
            xfer(1, R_STATUS, bits, r, e);
            if (bits[1]) m_sf = 0;
            if (bits[2]) m_df = 0;
        end
    endtask

    // baca memori + bandingkan dengan model (hanya untuk bobot error 0..2 bit)
    task mrd;
        input [7:0] a;
        reg [31:0] r; reg e; integer w; reg exp_e;
        begin
            w = m_inj ? pop39(m_mask) : 0;
            if (w > 2) begin
                fails = fails + 1; $display("[FAIL] TB: mrd dipanggil dengan error >2 bit");
            end
            xfer(0, a, 32'h0, r, e);
            exp_e = m_ecc && (w == 2);
            chk("err pada baca", e, exp_e);
            if (w == 0 || (w == 1 && m_ecc))
                chk("data baca (terkoreksi)", r, m_mem[a[5:2]]);
            if (m_ecc) begin
                if (w == 2) begin
                    if (m_ded < cnt_max) m_ded = m_ded + 1;
                    m_df = 1; m_erra = a[5:2];
                end else if (w == 1) begin
                    if (m_sec < cnt_max) m_sec = m_sec + 1;
                    m_sf = 1; m_erra = a[5:2];
                end
            end
        end
    endtask

    task check_regs;
        reg [31:0] r; reg e;
        begin
            xfer(0, R_CTRL,   0, r, e); chk("reg CTRL",       r,        {30'b0, m_inj, m_ecc});
            xfer(0, R_STATUS, 0, r, e); chk("reg STATUS flag", r[2:1],  {m_df, m_sf});
            xfer(0, R_INJL,   0, r, e); chk("reg INJ_MASK_L", r,        m_mask[31:0]);
            xfer(0, R_INJH,   0, r, e); chk("reg INJ_MASK_H", r,        m_mask[38:32]);
            xfer(0, R_SEC,    0, r, e); chk("reg SEC_CNT",    r,        m_sec);
            xfer(0, R_DED,    0, r, e); chk("reg DED_CNT",    r,        m_ded);
            xfer(0, R_ERRA,   0, r, e); chk("reg ERR_ADDR",   r,        m_erra);
        end
    endtask

    task apply_reset;
        begin
            valid = 0;
            @(negedge clk); rst_n = 0;
            @(negedge clk); @(negedge clk);
            rst_n = 1;
            model_reset;
        end
    endtask

    task rand_mask;                              // mask acak berbobot 0, 1, atau 2 bit
        output [38:0] m;
        reg [31:0] x; integer wgt, p1, p2;
        begin
            nxt(x);
            wgt = (x[7:0] < 100) ? 0 : ((x[7:0] < 190) ? 1 : 2);
            m = 39'd0; p1 = 0;
            if (wgt >= 1) begin nxt(x); p1 = x[15:0] % 39; m[p1] = 1'b1; end
            if (wgt == 2) begin
                p2 = p1;
                while (p2 == p1) begin nxt(x); p2 = x[15:0] % 39; end
                m[p2] = 1'b1;
            end
        end
    endtask

    task rand_data;
        output [31:0] d;
        reg [31:0] x;
        begin
            nxt(x);
            case (x[3:0])
                0: d = 32'h0000_0000;
                1: d = 32'hFFFF_FFFF;
                2: d = 32'hAAAA_AAAA;
                3: d = 32'h5555_5555;
                default: nxt(d);
            endcase
        end
    endtask

    // ======================================================================
    integer ia, ib, ic, n, cnt1, cnt2, cnt3;
    reg [31:0] r, r2, x, d;
    reg        e, e2;
    reg [38:0] mk;
    reg [7:0]  ad;
    integer    obs, p1, p2, p3, op;

    initial begin
        model_reset;
        rst_n = 0;
        repeat (3) @(negedge clk);
        rst_n = 1;
        @(posedge clk); #1;
        mon_en = 1;

        // ------------------------------------------------------------ E1
        sec_begin("E1  Reset dan INIT");
        chk("busy = 1 selama INIT", busy, 1);
        chk("ready = 0 selama INIT", ready, 0);
        // transaksi langsung dikirim saat INIT: valid ditahan sampai diterima
        mrd(8'h00);
        $display("    transaksi pertama setelah reset tertahan %0d siklus (INIT 16 siklus + proses)", lat);
        chk("valid saat INIT ditahan sampai INIT selesai", lat >= 17, 1);
        for (ia = 1; ia < 16; ia = ia + 1) mrd(ia * 4);
        check_regs;
        xfer(0, R_STATUS, 0, r, e);
        if (r[0] === 1'b1) info("STATUS.BUSY selalu terbaca 1 (pembacaan STATUS sendiri sedang berjalan)");
        sec_end;

        // ------------------------------------------------------------ E2
        sec_begin("E2  Peta alamat memori");
        for (ia = 0; ia < 16; ia = ia + 1) begin rand_data(d); mwr(ia * 4, d); end
        for (ia = 0; ia < 16; ia = ia + 1) mrd(ia * 4);
        for (ia = 15; ia >= 0; ia = ia - 1) begin rand_data(d); mwr(ia * 4, ~d); end
        for (ia = 0; ia < 16; ia = ia + 1) begin nxt(x); mrd((x[3:0]) * 4); end
        mwr(8'h44, 32'h1357_9BDF); mrd(8'h04);           // addr[6] diabaikan -> kata 1
        mwr(8'h0B, 32'h2468_ACE0); mrd(8'h08);           // addr[1:0] diabaikan -> kata 2
        mwr(8'h1C, 32'hFFFF_FFFF); mrd(8'h1C);
        mwr(8'h1C, 32'h0000_0000); mrd(8'h1C);
        for (ia = 0; ia < 32; ia = ia + 1) begin mwr(8'h20, 32'h1 << ia); mrd(8'h20); end
        for (ia = 0; ia < 32; ia = ia + 1) begin mwr(8'h20, ~(32'h1 << ia)); mrd(8'h20); end
        for (ia = 0; ia < 16; ia = ia + 1) mrd(ia * 4);  // tidak ada kata yang rusak karena akses lain
        sec_end;

        // ------------------------------------------------------------ E3
        sec_begin("E3  Sapu error 1-bit: 39 posisi x 16 alamat");
        for (ia = 0; ia < 16; ia = ia + 1) begin
            rand_data(d); mwr(ia * 4, d);
            set_ctrl(1, 1, 1);
            for (ib = 0; ib < 39; ib = ib + 1) begin
                set_mask(39'd1 << ib);
                mrd(ia * 4);
            end
            check_regs;                                   // SEC_CNT = 39, flag, ERR_ADDR = ia
            set_ctrl(1, 0, 0);
            mrd(ia * 4);                                  // memori tidak rusak (injeksi hanya di jalur baca)
            w1c(32'h6);
        end
        sec_end;

        // ------------------------------------------------------------ E4
        sec_begin("E4  Sapu error 2-bit: 741 pasangan");
        rand_data(d); mwr(8'h14, d);
        set_ctrl(1, 1, 1); n = 0;
        for (ia = 0; ia < 38; ia = ia + 1)
            for (ib = ia + 1; ib < 39; ib = ib + 1) begin
                set_mask((39'd1 << ia) | (39'd1 << ib));
                mrd(8'h14);
                n = n + 1;
                if (n == 1) begin                         // amati err setelah ready
                    @(negedge clk);
                    if (err === 1'b1) info("err tetap 1 setelah ready sampai transaksi berikutnya (bukan pulsa)");
                end
                if (n % 100 == 0) begin check_regs; set_ctrl(1, 1, 1); end
            end
        check_regs;
        for (ia = 0; ia < 16; ia = ia + 1) begin           // 2-bit di semua alamat
            rand_data(d); mwr(ia * 4, d);
            nxt(x); p1 = x[15:0] % 39; p2 = (p1 + 1 + (x[31:16] % 38)) % 39;
            set_mask((39'd1 << p1) | (39'd1 << p2));
            mrd(ia * 4);
        end
        check_regs;
        $display("    741 pasangan + 16 alamat diuji; pasangan terakhir DED_CNT/ERR_ADDR cocok model");
        sec_end;

        // ------------------------------------------------------------ E6
        apply_reset;
        sec_begin("E6  Register: RW, RO, W1C, sticky, tak terdefinisi");
        xfer(1, R_CTRL, 32'h3, r, e);  xfer(0, R_CTRL, 0, r, e);  chk("CTRL = 3", r, 3);
        xfer(1, R_CTRL, 32'h7, r, e);  xfer(0, R_CTRL, 0, r, e);  chk("CLR_CNT self-clear (bit2 = 0)", r, 3);
        xfer(1, R_CTRL, 32'hFFFF_FFFF, r, e); xfer(0, R_CTRL, 0, r, e); chk("bit atas CTRL diabaikan", r, 3);
        xfer(1, R_CTRL, 32'h1, r, e);  m_ecc = 1; m_inj = 0;
        for (ia = 0; ia < 4; ia = ia + 1) begin
            nxt(x); xfer(1, R_INJL, x, r, e); xfer(0, R_INJL, 0, r, e); chk("INJ_MASK_L baca-balik", r, x);
        end
        xfer(1, R_INJH, 32'hFFFF_FFFF, r, e); xfer(0, R_INJH, 0, r, e); chk("INJ_MASK_H hanya 7 bit", r, 32'h7F);
        xfer(1, R_INJL, 0, r, e); xfer(1, R_INJH, 0, r, e);
        // bangkitkan SEC dan DED, lalu coba tulis register RO
        mwr(8'h04, 32'hCAFEBABE); mwr(8'h08, 32'hDEADBEEF);
        set_ctrl(1, 1, 1);
        set_mask(39'h20);          mrd(8'h04);      // SEC di kata 1
        set_mask(39'h208);         mrd(8'h08);      // DED di kata 2
        check_regs;
        xfer(1, R_SEC,  32'hFFFF_FFFF, r, e);
        xfer(1, R_DED,  32'hFFFF_FFFF, r, e);
        xfer(1, R_ERRA, 32'hFFFF_FFFF, r, e);
        check_regs;                                  // RO tidak berubah
        xfer(1, R_STATUS, 32'h0, r, e);     check_regs;     // tulis 0 tidak menghapus flag
        xfer(1, R_STATUS, 32'h1, r, e);     check_regs;     // bit BUSY tidak berefek
        set_ctrl(1, 0, 0);
        mrd(8'h04); mrd(8'h08);                              // baca bersih: flag tetap (sticky)
        check_regs;
        w1c(32'h2); check_regs;                              // hanya SEC_FLAG terhapus
        w1c(32'h4); check_regs;                              // lalu DED_FLAG
        // alamat register tak terdefinisi: baca 0, tulis tak berefek
        xfer(0, 8'h9C, 0, r, e); chk("0x9C terbaca 0", r, 0);
        xfer(0, 8'hA0, 0, r, e); chk("0xA0 terbaca 0", r, 0);
        xfer(0, 8'hFC, 0, r, e); chk("0xFC terbaca 0", r, 0);
        xfer(1, 8'h9C, 32'hFFFF_FFFF, r, e);
        xfer(1, 8'hA0, 32'hFFFF_FFFF, r, e);
        xfer(1, 8'hFC, 32'hFFFF_FFFF, r, e);
        check_regs;
        for (ia = 0; ia < 16; ia = ia + 1) mrd(ia * 4);     // akses register tidak mengubah memori
        sec_end;

        // ------------------------------------------------------------ E7
        apply_reset;
        sec_begin("E7  ECC_EN = 0");
        mwr(8'h10, 32'h0F0F_0F0F);
        set_ctrl(0, 1, 1);
        set_mask(39'h4);   mrd(8'h10);                        // 1-bit, ECC mati
        xfer(0, 8'h10, 0, r, e);
        if (r === 32'h0F0F_0F0F) info("ECC_EN=0, error 1-bit: data tetap terkoreksi (hanya flag/counter yang mati)");
        else                     info("ECC_EN=0, error 1-bit: data TIDAK terkoreksi");
        set_mask(39'h18);  mrd(8'h10);                        // 2-bit, ECC mati: err harus 0
        check_regs;                                           // counter/flag tidak berubah
        set_ctrl(1, 1, 0);
        set_mask(39'h4);   mrd(8'h10);                        // aktif lagi: mulai menghitung
        check_regs;
        sec_end;

        // ------------------------------------------------------------ E8
        apply_reset;
        sec_begin("E8  Counter saturating (deteksi lebar)");
        mwr(8'h00, 32'h1234_ABCD);
        set_ctrl(1, 1, 1);
        set_mask(39'h100);
        for (ia = 0; ia < 300; ia = ia + 1) xfer(0, 8'h00, 0, r, e);
        xfer(0, R_SEC, 0, r, e);
        obs = r;
        if (obs == 255) begin
            cnt_max = 255;
            dev("SEC_CNT jenuh di 255 (8 bit). Spesifikasi: 16 bit, jenuh di 65535");
        end else if (obs == 300) begin
            cnt_max = 65535;
            info("SEC_CNT 16 bit, sesuai spesifikasi");
        end else begin
            chk("SEC_CNT setelah 300 koreksi (harus 255 atau 300)", obs, 255);
        end
        set_ctrl(1, 1, 1);
        sec_end;

        // ------------------------------------------------------------ E9
        apply_reset;
        sec_begin("E9  Lokasi injector (spesifikasi 5.3 butir 2)");
        mwr(8'h08, 32'hA5A5_A5A5);
        set_ctrl(1, 1, 1);
        set_mask(39'h8);
        mwr(8'h08, 32'h5A5A_5A5A);                            // tulis saat INJ_EN = 1
        set_ctrl(1, 0, 0);                                    // injector dimatikan sebelum baca
        xfer(0, 8'h08, 0, r, e);
        xfer(0, R_SEC, 0, r2, e2);
        if (r2 == 0 && r == 32'h5A5A_5A5A)
            dev("Injector ada di jalur BACA (RTL). Spesifikasi 5.3 butir 2: jalur TULIS, error tersimpan di memori");
        else if (r2 == 1 && r == 32'h5A5A_5A5A)
            info("Injector di jalur tulis, sesuai spesifikasi");
        else begin
            chk("hasil uji lokasi injector tak terduga: SEC_CNT", r2, 0);
        end
        sec_end;

        // ------------------------------------------------------------ E10
        apply_reset;
        sec_begin("E10 Penahanan sinyal bus setelah transaksi diterima");
        mwr(8'h08, 32'h1111_1111);
        mwr(8'h3C, 32'h2222_2222);
        @(negedge clk);
        valid = 1; we = 1; addr = 8'h08; wdata = 32'hAAAA_AAAA;
        @(negedge clk);                                       // controller sudah menerima (IDLE -> WR)
        addr = 8'h3C; wdata = 32'hBBBB_BBBB;                  // master mengubah bus setelah diterima
        while (!ready) @(negedge clk);
        valid = 0;
        xfer(0, 8'h08, 0, r,  e);
        xfer(0, 8'h3C, 0, r2, e2);
        if (r == 32'hAAAA_AAAA && r2 == 32'h2222_2222)
            info("Controller menyimpan addr/wdata saat diterima (sesuai spesifikasi bagian 2.1)");
        else if (r == 32'h1111_1111 && r2 == 32'hBBBB_BBBB)
            dev("Master WAJIB menahan addr/wdata sampai ready (RTL hemat area). Spesifikasi 2.1: boleh diubah setelah diterima");
        else begin
            chk("hasil E10 tak terduga: kata 2", r, 32'hAAAA_AAAA);
        end
        sec_end;

        // ------------------------------------------------------------ E11
        apply_reset;
        sec_begin("E11 Latensi transaksi");
        xfer(0, 8'h00, 0, r, e);                              // pemanasan: tunggu INIT selesai
        xfer(1, 8'h00, 32'h1, r, e); m_mem[0] = 1;
        $display("    latensi (valid -> ready): tulis memori   = %0d siklus", lat);
        xfer(0, 8'h00, 0, r, e);
        $display("    latensi baca memori      = %0d siklus", lat);
        xfer(1, R_CTRL, 32'h1, r, e);
        $display("    latensi tulis register   = %0d siklus", lat);
        xfer(0, R_CTRL, 0, r, e);
        $display("    latensi baca register    = %0d siklus", lat);
        sec_end;

        // ------------------------------------------------------------ E12
        apply_reset;
        sec_begin("E12 Regresi acak 6000 transaksi + scoreboard");
        for (ia = 0; ia < 6000; ia = ia + 1) begin
            nxt(x); op = x[15:0] % 100;
            if (op < 35) begin                                   // tulis memori
                nxt(x); rand_data(d); ad = {1'b0, x[6:0]};
                mwr(ad, d);
            end else if (op < 75) begin                          // baca memori
                nxt(x); ad = {1'b0, x[6:0]};
                mrd(ad);
            end else if (op < 83) begin                          // ubah mask
                rand_mask(mk); set_mask(mk);
            end else if (op < 89) begin                          // ubah CTRL
                nxt(x);
                set_ctrl((x[7:0] < 205), (x[15:8] < 180), (x[23:16] < 25));
            end else if (op < 92) begin                          // W1C acak
                nxt(x); w1c({29'b0, x[2:0]});
            end else if (op < 96) begin                          // cek semua register
                check_regs;
            end else begin                                       // tulis ke register RO / tak terdefinisi
                nxt(x);
                case (x[1:0])
                    0: ad = R_SEC;  1: ad = R_DED;  2: ad = R_ERRA;  default: ad = 8'hA0 + {x[5:4], 2'b00};
                endcase
                nxt(d); xfer(1, ad, d, r, e);
            end
        end
        check_regs;
        for (ia = 0; ia < 16; ia = ia + 1) begin set_ctrl(1, 0, 0); mrd(ia * 4); end
        sec_end;

        // ------------------------------------------------------------ E13
        apply_reset;
        sec_begin("E13 Reset di tengah kerja");
        mwr(8'h0C, 32'h1111_1111);
        set_ctrl(1, 1, 1); set_mask(39'h40); mrd(8'h0C);
        set_ctrl(0, 1, 0);
        // reset saat transaksi tulis sedang berjalan
        @(negedge clk);
        valid = 1; we = 1; addr = 8'h0C; wdata = 32'hDEAD_C0DE;
        @(negedge clk);
        rst_n = 0; valid = 0;
        @(negedge clk); @(negedge clk);
        rst_n = 1; model_reset;
        for (ia = 0; ia < 16; ia = ia + 1) mrd(ia * 4);          // INIT mengosongkan memori lagi
        check_regs;                                              // register kembali ke nilai reset
        mwr(8'h0C, 32'h7777_7777); mrd(8'h0C);                   // masih berfungsi normal
        sec_end;

        // ------------------------------------------------------------ E5 (terakhir: merusak model)
        sec_begin("E5  Error 3-bit (karakterisasi, INFO)");
        cnt1 = 0; cnt2 = 0; cnt3 = 0;
        set_ctrl(1, 1, 1);
        for (ia = 0; ia < 400; ia = ia + 1) begin
            nxt(x); ad = {x[3:0], 2'b00} ; rand_data(d); mwr(ad, d);
            p1 = x[15:8] % 39;
            p2 = p1; while (p2 == p1) begin nxt(x); p2 = x[15:0] % 39; end
            p3 = p1; while (p3 == p1 || p3 == p2) begin nxt(x); p3 = x[15:0] % 39; end
            set_mask((39'd1 << p1) | (39'd1 << p2) | (39'd1 << p3));
            xfer(0, ad, 0, r, e);
            if (e)           cnt1 = cnt1 + 1;                 // terdeteksi sebagai 2-bit
            else if (r == d) cnt2 = cnt2 + 1;                 // data kebetulan benar
            else             cnt3 = cnt3 + 1;                 // salah koreksi tanpa peringatan
        end
        $display("    400 kasus 3-bit: terdeteksi (err=1) = %0d, data benar = %0d, SALAH KOREKSI SENYAP = %0d", cnt1, cnt2, cnt3);
        info("SECDED hanya menjamin koreksi 1-bit dan deteksi 2-bit; 3-bit bisa lolos tanpa err (batas teori, bukan bug)");
        sec_end;

        // ---------------- ringkasan ----------------
        $display("=======================================================");
        $display(" Total pengecekan       : %0d", checks);
        $display(" FAIL                   : %0d", fails);
        $display(" DEVIASI vs spesifikasi : %0d", devs);
        $display(" INFO                   : %0d", infos);
        if (fails == 0) $display(" HASIL: *** VERIFIKASI END-TO-END LULUS (0 FAIL) ***");
        else            $display(" HASIL: *** ADA %0d KEGAGALAN ***", fails);
        $display("=======================================================");
        $finish;
    end

    initial begin
        #400_000_000;
        $display("[FAIL] TIMEOUT: simulasi tidak selesai");
        $finish;
    end
endmodule
