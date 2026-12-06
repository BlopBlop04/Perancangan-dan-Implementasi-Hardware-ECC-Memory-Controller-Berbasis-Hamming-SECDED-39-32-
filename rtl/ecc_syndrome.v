//==============================================================================
// ecc_syndrome.v  -  Pembangkit sindrom SECDED (39,32)
// Penulis : Raden
//
//   syndrome[5:0] : 0 = tidak ada error Hamming; selain itu = posisi bit salah
//   overall_par   : XOR seluruh 39 bit codeword (0 = genap/OK)
//
// Klasifikasi (dipakai ecc_decoder):
//   syndrome==0 && overall==0 -> tidak ada error
//   syndrome!=0 && overall==1 -> error 1 bit pada posisi 'syndrome'
//   syndrome==0 && overall==1 -> error 1 bit pada bit paritas keseluruhan
//   syndrome!=0 && overall==0 -> error 2 bit (terdeteksi, tidak dikoreksi)
//==============================================================================
module ecc_syndrome (
    input  wire [38:0] codeword,
    output reg  [5:0]  syndrome,
    output wire        overall_par
);
    integer i, k;
    wire [38:1] h = codeword[37:0];

    always @* begin
        for (k = 0; k < 6; k = k + 1) begin
            syndrome[k] = 1'b0;
            for (i = 1; i <= 38; i = i + 1) begin
                if ((i >> k) & 1)
                    syndrome[k] = syndrome[k] ^ h[i];
            end
        end
    end

    assign overall_par = ^codeword;
endmodule
