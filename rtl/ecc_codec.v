//==============================================================================
// ecc_codec.v  -  Wrapper encoder + decoder (opsional, untuk integrasi)
// Penulis : Raden
//==============================================================================
module ecc_codec (
    // sisi tulis
    input  wire [31:0] wr_data,
    output wire [38:0] wr_codeword,
    // sisi baca
    input  wire [38:0] rd_codeword,
    output wire [31:0] rd_data,
    output wire        err_single,
    output wire        err_double,
    output wire        err_ovbit,
    output wire        err_corrected,
    output wire [5:0]  syndrome
);
    ecc_encoder u_enc (.data_in(wr_data), .codeword(wr_codeword));

    ecc_decoder u_dec (
        .codeword_in   (rd_codeword),
        .data_out      (rd_data),
        .err_single    (err_single),
        .err_double    (err_double),
        .err_ovbit     (err_ovbit),
        .err_corrected (err_corrected),
        .syndrome      (syndrome)
    );
endmodule
