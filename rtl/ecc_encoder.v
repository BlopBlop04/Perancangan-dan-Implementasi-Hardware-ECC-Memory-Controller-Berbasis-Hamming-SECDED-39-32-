//==============================================================================
// ecc_encoder.v  -  Encoder Hamming SECDED (39,32)
// Penulis : Raden
//
// Format codeword 39 bit:
//   codeword[37:0]  = posisi Hamming 1..38 (indeks = posisi-1)
//                     - posisi 1,2,4,8,16,32 -> bit paritas P1..P32
//                     - posisi lainnya       -> 32 bit data (urut LSB dulu)
//   codeword[38]    = paritas keseluruhan (overall parity, even) -> total 7 paritas
//
// Kombinasional murni (tanpa clock) agar mudah diintegrasikan ke FSM.
//==============================================================================
module ecc_encoder (
    input  wire [31:0] data_in,
    output wire [38:0] codeword
);
    reg [38:1] h;          // vektor Hamming, indeks = posisi (1..38)
    reg [5:0]  p;          // 6 bit paritas Hamming
    reg        ov;         // paritas keseluruhan
    integer    i, j, k;

    always @* begin
        // 1) Tempatkan data di posisi non-pangkat-2, paritas dikosongkan dulu
        h = 38'd0;
        j = 0;
        for (i = 1; i <= 38; i = i + 1) begin
            if ((i & (i - 1)) != 0) begin   // i bukan pangkat 2
                h[i] = data_in[j];
                j = j + 1;
            end
        end

        // 2) Hitung paritas Hamming: Pk = XOR semua posisi yang bit-k nya = 1
        for (k = 0; k < 6; k = k + 1) begin
            p[k] = 1'b0;
            for (i = 1; i <= 38; i = i + 1) begin
                if ((i >> k) & 1)
                    p[k] = p[k] ^ h[i];
            end
        end

        // 3) Isi posisi paritas (1,2,4,8,16,32)
        for (k = 0; k < 6; k = k + 1)
            h[1 << k] = p[k];

        // 4) Paritas keseluruhan (even) atas 38 bit Hamming
        ov = ^h;
    end

    assign codeword = {ov, h[38:1]};
endmodule
