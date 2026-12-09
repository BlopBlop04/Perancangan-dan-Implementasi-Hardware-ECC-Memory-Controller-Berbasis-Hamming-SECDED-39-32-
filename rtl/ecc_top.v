//==============================================================================
// ecc_top.v - Integrasi ECC memory controller
// Penulis : Bhaskara
//
//  bus --> ecc_ctrl --> ecc_codec (encoder) --> ecc_mem --> ecc_error_injector
//                                                                   |
//  bus <-- ecc_ctrl <------- ecc_codec (decoder + korektor) <-------+
//==============================================================================
module ecc_top (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        valid,
    input  wire        we,
    input  wire [7:0]  addr,
    input  wire [31:0] wdata,
    output wire [31:0] rdata,
    output wire        ready,
    output wire        err,
    output wire        busy
);
    wire        mem_we;
    wire [3:0]  mem_addr;
    wire [38:0] mem_wdata, mem_q, rd_cw;
    wire        inject_en;
    wire [38:0] inject_mask;
    wire [31:0] wr_data, rd_data;
    wire [38:0] wr_codeword;
    wire        err_single, err_double, err_ovbit, err_corrected;
    wire [5:0]  syndrome;

    ecc_ctrl u_ctrl (
        .clk(clk), .rst_n(rst_n),
        .valid(valid), .we(we), .addr(addr), .wdata(wdata),
        .rdata(rdata), .ready(ready), .err(err), .busy(busy),
        .mem_we(mem_we), .mem_addr(mem_addr), .mem_wdata(mem_wdata),
        .inject_en(inject_en), .inject_mask(inject_mask),
        .wr_data(wr_data), .wr_codeword(wr_codeword),
        .rd_data(rd_data), .err_double(err_double), .err_corrected(err_corrected)
    );

    ecc_mem u_mem (
        .clk(clk), .we(mem_we), .addr(mem_addr),
        .wdata(mem_wdata), .rdata(mem_q)
    );

    ecc_error_injector u_inj (
        .inject_en(inject_en), .inject_mask(inject_mask),
        .codeword_in(mem_q), .codeword_out(rd_cw)
    );

    ecc_codec u_codec (
        .wr_data(wr_data), .wr_codeword(wr_codeword),
        .rd_codeword(rd_cw), .rd_data(rd_data),
        .err_single(err_single), .err_double(err_double),
        .err_ovbit(err_ovbit), .err_corrected(err_corrected),
        .syndrome(syndrome)
    );
endmodule
