module ecc_mem (
    input  wire        clk,
    input  wire        we,
    input  wire [3:0]  addr,
    input  wire [38:0] wdata,
    output wire [38:0] rdata
);
    reg [38:0] mem [0:15];
    always @(posedge clk)
        if (we) mem[addr] <= wdata;
    assign rdata = mem[addr];
endmodule
