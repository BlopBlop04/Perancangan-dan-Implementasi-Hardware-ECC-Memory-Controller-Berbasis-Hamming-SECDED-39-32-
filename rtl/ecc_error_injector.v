//==============================================================
// ecc_error_injector.v - Penyisip error pada jalur baca
// Penulis : Tama
// codeword_out = codeword_in XOR mask (jika inject_en = 1)
//==============================================================
module ecc_error_injector (
    input  wire        inject_en,
    input  wire [38:0] inject_mask,
    input  wire [38:0] codeword_in,
    output wire [38:0] codeword_out
);
    assign codeword_out = codeword_in ^ (inject_en ? inject_mask : 39'b0);
endmodule
