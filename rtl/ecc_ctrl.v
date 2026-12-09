// ecc_ctrl.v
// Bagian Bhaskara: bus slave, register file, FSM, error counter, kontrol error injector.
// Codec (Raden) dan memori (Tama) kombinasional / baca asinkron.
// Error injector (Tama) berada di jalur BACA, antara ecc_mem dan ecc_codec; controller hanya
// menyediakan inject_en dan inject_mask. Penyambungan ada di ecc_top.v.
module ecc_ctrl (
    input  wire        clk,
    input  wire        rst_n,            // aktif rendah, sinkron

    // bus (sisi master)
    input  wire        valid,
    input  wire        we,
    input  wire [7:0]  addr,
    input  wire [31:0] wdata,
    output reg  [31:0] rdata,
    output wire        ready,
    output reg         err,
    output wire        busy,

    // memori (ecc_mem, Tama): sisi tulis
    output wire        mem_we,
    output wire [3:0]  mem_addr,
    output wire [38:0] mem_wdata,

    // error injector (ecc_error_injector, Tama)
    output wire        inject_en,
    output wire [38:0] inject_mask,

    // codec (ecc_codec, Raden)
    output wire [31:0] wr_data,
    input  wire [38:0] wr_codeword,
    input  wire [31:0] rd_data,
    input  wire        err_double,
    input  wire        err_corrected     // err_single | err_ovbit
);

    // ---------------- state ----------------
    localparam [2:0] S_INIT = 3'd0,
                     S_IDLE = 3'd1,
                     S_REG  = 3'd2,
                     S_WR   = 3'd3,
                     S_RD   = 3'd4,
                     S_RESP = 3'd5;

    // alamat register = addr[6:2], dengan addr[7] = 1 (0x80 + offset)
    localparam [4:0] R_CTRL   = 5'h00,   // 0x80
                     R_STATUS = 5'h01,   // 0x84
                     R_INJ_L  = 5'h02,   // 0x88
                     R_INJ_H  = 5'h03,   // 0x8C
                     R_SEC    = 5'h04,   // 0x90
                     R_DED    = 5'h05,   // 0x94
                     R_ERRADR = 5'h06;   // 0x98

    reg [2:0]  state;
    reg [3:0]  init_cnt;

    // permintaan yang disimpan saat IDLE
    reg [7:0]  addr_q;
    reg [31:0] wdata_q;
    reg        we_q;

    // register
    reg        ecc_en;
    reg        inj_en;
    reg [31:0] inj_mask_l;
    reg [6:0]  inj_mask_h;
    reg        sec_flag;
    reg        ded_flag;
    reg [15:0] sec_cnt;
    reg [15:0] ded_cnt;
    reg [3:0]  err_addr;

    // ---------------- jalur data ----------------
    assign ready = (state == S_RESP);
    assign busy  = (state != S_IDLE);

    assign mem_we    = (state == S_INIT) || (state == S_WR);
    assign mem_addr  = (state == S_INIT) ? init_cnt : addr_q[5:2];

    // tulis: data -> encoder -> memori (codeword 0 saat INIT)
    assign wr_data   = wdata_q;
    assign mem_wdata = (state == S_INIT) ? 39'b0 : wr_codeword;

    // injector di jalur baca, dikendalikan register INJ_EN dan INJ_MASK
    assign inject_en   = inj_en;
    assign inject_mask = {inj_mask_h, inj_mask_l};

    // ---------------- baca register ----------------
    reg [31:0] reg_rdata;
    always @* begin
        case (addr_q[6:2])
            R_CTRL:   reg_rdata = {30'b0, inj_en, ecc_en};
            R_STATUS: reg_rdata = {29'b0, ded_flag, sec_flag, busy};
            R_INJ_L:  reg_rdata = inj_mask_l;
            R_INJ_H:  reg_rdata = {25'b0, inj_mask_h};
            R_SEC:    reg_rdata = {16'b0, sec_cnt};
            R_DED:    reg_rdata = {16'b0, ded_cnt};
            R_ERRADR: reg_rdata = {28'b0, err_addr};
            default:  reg_rdata = 32'b0;
        endcase
    end

    // ---------------- FSM + register ----------------
    always @(posedge clk) begin
        if (!rst_n) begin
            state      <= S_INIT;
            init_cnt   <= 4'd0;
            addr_q     <= 8'd0;
            wdata_q    <= 32'd0;
            we_q       <= 1'b0;
            rdata      <= 32'd0;
            err        <= 1'b0;
            ecc_en     <= 1'b1;
            inj_en     <= 1'b0;
            inj_mask_l <= 32'd0;
            inj_mask_h <= 7'd0;
            sec_flag   <= 1'b0;
            ded_flag   <= 1'b0;
            sec_cnt    <= 16'd0;
            ded_cnt    <= 16'd0;
            err_addr   <= 4'd0;
        end else begin
            case (state)
                // tulis codeword 0 ke alamat 0..15
                S_INIT: begin
                    init_cnt <= init_cnt + 4'd1;
                    if (init_cnt == 4'd15)
                        state <= S_IDLE;
                end

                S_IDLE: begin
                    if (valid) begin
                        addr_q  <= addr;
                        wdata_q <= wdata;
                        we_q    <= we;
                        err     <= 1'b0;
                        state   <= addr[7] ? S_REG : (we ? S_WR : S_RD);
                    end
                end

                S_REG: begin
                    rdata <= 32'd0;
                    if (we_q) begin
                        case (addr_q[6:2])
                            R_CTRL: begin
                                ecc_en <= wdata_q[0];
                                inj_en <= wdata_q[1];
                                if (wdata_q[2]) begin      // CLR_CNT (self-clear)
                                    sec_cnt <= 16'd0;
                                    ded_cnt <= 16'd0;
                                end
                            end
                            R_STATUS: begin                 // write-1-to-clear
                                if (wdata_q[1]) sec_flag <= 1'b0;
                                if (wdata_q[2]) ded_flag <= 1'b0;
                            end
                            R_INJ_L: inj_mask_l <= wdata_q;
                            R_INJ_H: inj_mask_h <= wdata_q[6:0];
                            default: ;
                        endcase
                    end else begin
                        rdata <= reg_rdata;
                    end
                    state <= S_RESP;
                end

                // mem_we = 1 satu siklus (dari assign di atas)
                S_WR: begin
                    rdata <= 32'd0;
                    state <= S_RESP;
                end

                S_RD: begin
                    rdata <= rd_data;
                    if (ecc_en) begin
                        if (err_double) begin
                            err      <= 1'b1;
                            ded_flag <= 1'b1;
                            err_addr <= addr_q[5:2];
                            if (ded_cnt != 16'hFFFF) ded_cnt <= ded_cnt + 16'd1;
                        end else if (err_corrected) begin
                            sec_flag <= 1'b1;
                            err_addr <= addr_q[5:2];
                            if (sec_cnt != 16'hFFFF) sec_cnt <= sec_cnt + 16'd1;
                        end
                    end
                    state <= S_RESP;
                end

                S_RESP: state <= S_IDLE;

                default: state <= S_IDLE;
            endcase
        end
    end

endmodule
