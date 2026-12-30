# Verifikasi End-to-End ECC Memory Controller

Penulis: Raden | DUT: `ecc_top` (branch `main` per commit `10a4d77`) | Simulator: Icarus Verilog 12

## 1. Tujuan dan pendekatan
Memastikan jalur lengkap **bus -> ecc_ctrl -> encoder -> ecc_mem -> error injector -> decoder/korektor -> bus**
bekerja benar, dan membandingkan perilakunya dengan dokumen *Spesifikasi Controller, Register dan Bus*.

Testbench `tb/tb_ecc_top_e2e.v` melengkapi `tb_ecc_top.v` (smoke test). Pengecekan memakai
**model referensi tingkat spesifikasi** (data tersimpan, bobot error 0/1/2 bit, counter, flag, ERR_ADDR)
tanpa menyalin logika codec, sehingga hasilnya tidak ikut salah bila codec salah.
Hasil dibagi tiga: **FAIL** (bug), **DEVIASI** (beda dari dokumen spesifikasi, perlu keputusan tim), **INFO** (pengamatan).

Jalankan: `make sim_e2e` (sekitar 12 detik).

## 2. Cakupan
| ID | Skenario | Yang dicek |
|---|---|---|
| E1 | Reset dan INIT | memori 0 setelah reset, nilai reset register, transaksi saat INIT tertahan sampai selesai |
| E2 | Peta alamat | 16 kata tanpa crosstalk, alias addr[1:0] dan addr[6], pola all-0/all-1/walking |
| E3 | Sapu 1-bit | 39 posisi x 16 alamat: data terkoreksi, err=0, SEC_CNT, SEC_FLAG, ERR_ADDR, memori tidak rusak |
| E4 | Sapu 2-bit | 741 pasangan + 16 alamat: err=1, DED_CNT, DED_FLAG, ERR_ADDR |
| E5 | Error 3-bit | karakterisasi batas SECDED (INFO) |
| E6 | Register | RW, RO tak bisa ditulis, W1C, sticky, bit tak dipakai, alamat tak terdefinisi |
| E7 | ECC_EN = 0 | flag dan counter tidak berubah, err=0 |
| E8 | Counter | deteksi lebar dan perilaku jenuh |
| E9 | Lokasi injector | jalur baca atau tulis |
| E10 | Penahanan bus | master mengubah addr/wdata setelah transaksi diterima |
| E11 | Latensi | ukuran siklus per jenis transaksi |
| E12 | Regresi acak | 6000 transaksi acak dengan scoreboard |
| E13 | Reset saat kerja | reset di tengah transaksi tulis, semua kembali ke nilai awal |
| MON | Monitor protokol | ready 1 siklus, ready tidak muncul saat INIT, tidak ada X pada ready/err/busy/rdata |

## 3. Hasil (`docs/hasil_sim_e2e.txt`)
11.321 pengecekan, **0 FAIL**, 3 deviasi, 4 info. Semua testbench lain di `main` tetap lulus
(`make sim`: 169.048 cek, 0 gagal; `make sim_top`: lulus).

### Uji kemampuan testbench (mutation testing)
14 bug sengaja disuntikkan ke salinan RTL, dan **14 dari 14 terdeteksi**:
koreksi bit 17 salah, mask bit 38 diabaikan, INJ_MASK_H hanya 6 bit, alias memori, ERR_ADDR tidak diisi,
counter DED ikut menaikkan SEC, CLR_CNT tidak menghapus DED, W1C salah, flag DED tidak bisa dihapus,
ECC_EN diabaikan, INIT kurang satu kata, counter wrap-around, register RO bisa ditulis, paritas encoder salah.

## 4. Temuan: deviasi RTL terhadap dokumen spesifikasi
Tidak satu pun membuat fungsi salah. Ketiganya adalah **perubahan desain yang belum dicatat di dokumen**
(sebagian besar akibat optimasi area untuk target 1.000-2.500 sel). Tim perlu memilih: perbarui dokumen, atau ubah RTL.

| ID | Spesifikasi | RTL di `main` | Saran |
|---|---|---|---|
| D1 | SEC_CNT / DED_CNT 16 bit, jenuh di 0xFFFF (bagian 4) | 8 bit, jenuh di 255 | Perbarui dokumen (perubahan hemat area di PR #5) |
| D2 | Injector di jalur **tulis**, error tersimpan di memori (5.3 butir 2, 4 bagian "INJ_EN") | Injector di jalur **baca**, memori tidak rusak | Perbarui dokumen. Efek: mask berlaku ke setiap pembacaan selama INJ_EN=1, bukan ke satu penulisan |
| D3 | Controller menyimpan addr/wdata/we saat IDLE, master boleh mengubahnya (2.1) | Master **wajib menahan** valid/we/addr/wdata sampai ready (tercatat di komentar `ecc_ctrl.v`, belum di dokumen) | Perbarui dokumen. Syarat ini harus dipatuhi testbench dan master mana pun |

Catatan: dokumen bagian 6 sendiri menyebut keputusan 5.3 (terutama lokasi injector) "belum dikonfirmasi tim".

## 5. Pengamatan (INFO)
- **STATUS.BUSY** selalu terbaca 1, karena membaca STATUS adalah transaksi yang sedang berjalan.
- **err** tetap 1 setelah ready sampai transaksi berikutnya (bukan pulsa 1 siklus). Aman bila master hanya
  membaca err saat ready, sesuai teks spesifikasi.
- **ECC_EN=0**: data error 1-bit tetap terkoreksi, hanya flag dan counter yang berhenti. Spesifikasi menulis
  "1 = koreksi aktif", sehingga maknanya bisa dibaca "0 = tidak dikoreksi". Perlu ditegaskan di dokumen.
- **Latensi**: tulis, baca memori, dan akses register masing-masing 2 siklus dari valid sampai ready
  (siklus IDLE sebelum dan sesudahnya tidak dihitung). Transaksi pertama setelah reset tertahan 17 siklus (INIT 16 siklus).
- **Error 3-bit** (400 kasus acak): 116 terdeteksi (err=1), 284 **salah koreksi tanpa err**.
  Ini batas teori SECDED (menjamin koreksi 1-bit dan deteksi 2-bit saja), bukan bug. Cocok dimasukkan ke bagian "keterbatasan" laporan.

## 6. Cara memakai di repo
1. Salin `tb/tb_ecc_top_e2e.v` ke folder `tb/` repo.
2. Ganti `Makefile` dengan versi di paket ini (hanya menambah target `sim_e2e`).
3. `make sim_e2e`
Bila RTL kelak mengubah lebar counter menjadi 16 bit, testbench menyesuaikan sendiri (dideteksi di E8).
