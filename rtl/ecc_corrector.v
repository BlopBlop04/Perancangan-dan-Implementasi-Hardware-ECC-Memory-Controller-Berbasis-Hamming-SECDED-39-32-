//==============================================================================
// ecc_corrector.v  -  Korektor 1 bit + ekstraksi data + flag error
// Penulis : Raden
//==============================================================================
module ecc_corrector (
    input  wire [38:0] codeword,
    input  wire [5:0]  syndrome,
    input  wire        overall_par,
    output wire [31:0] data_out,
    output wire        err_single,   // 1 bit error terdeteksi & dikoreksi
    output wire        err_double,   // 2 bit error terdeteksi (data TIDAK valid)
    output wire        err_ovbit     // error 1 bit ada di bit paritas keseluruhan
);
    wire syn_nz = |syndrome;

    // syndrome > 38 dengan overall=1 tidak mungkin dari error 1 bit
    // -> anggap error multi-bit (uncorrectable)
    wire syn_valid = (syndrome <= 6'd38);

    assign err_single = syn_nz &  overall_par &  syn_valid;
    assign err_ovbit  = ~syn_nz &  overall_par;
    assign err_double = (syn_nz & ~overall_par) | (syn_nz & overall_par & ~syn_valid);

    // Koreksi: balik bit pada posisi 'syndrome' bila single error
    reg [38:1] h_fix;
    reg [31:0] d;
    integer i, j;
    always @* begin
        h_fix = codeword[37:0];
        if (err_single)
            h_fix[syndrome] = ~h_fix[syndrome];

        // Ekstrak 32 bit data dari posisi non-pangkat-2
        d = 32'd0;
        j = 0;
        for (i = 1; i <= 38; i = i + 1) begin
            if ((i & (i - 1)) != 0) begin
                d[j] = h_fix[i];
                j = j + 1;
            end
        end
    end

    assign data_out = d;
endmodule
