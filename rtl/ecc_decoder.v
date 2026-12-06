//==============================================================================
// ecc_decoder.v  -  Decoder SECDED (39,32) : top-level codec sisi baca
// Penulis : Raden
// Gabungan: ecc_syndrome -> ecc_corrector
//
// Catatan integrasi (untuk Bhaskara - FSM/counter):
//   err_single -> naikkan counter SEC
//   err_double -> naikkan counter DED, tandai data tidak valid
//   err_corrected = err_single | err_ovbit  (data tetap benar)
//==============================================================================
module ecc_decoder (
    input  wire [38:0] codeword_in,
    output wire [31:0] data_out,
    output wire        err_single,
    output wire        err_double,
    output wire        err_ovbit,
    output wire        err_corrected,
    output wire [5:0]  syndrome
);
    wire overall_par;

    ecc_syndrome u_syn (
        .codeword    (codeword_in),
        .syndrome    (syndrome),
        .overall_par (overall_par)
    );

    ecc_corrector u_cor (
        .codeword    (codeword_in),
        .syndrome    (syndrome),
        .overall_par (overall_par),
        .data_out    (data_out),
        .err_single  (err_single),
        .err_double  (err_double),
        .err_ovbit   (err_ovbit)
    );

    assign err_corrected = err_single | err_ovbit;
endmodule
