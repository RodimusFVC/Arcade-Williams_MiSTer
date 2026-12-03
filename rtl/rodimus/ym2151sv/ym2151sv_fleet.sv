// Copyright (C) 2026 Rodimus
// ym2151sv on the fleet master bus types (chip_pool_pkg::ym2151_i_t / ym2151_o_t; proposed in
// verify/pool_type_proposal.sv). QLOG2 as in ym2151sv (bus event queue depth 2 ** QLOG2). Fields are assigned one by
// one (Quartus 17: no whole-struct outputs driven from a sub-instance).

module ym2151sv_fleet #(
    parameter int QLOG2 = 4
) (
    input  logic                       clk,
    input  chip_pool_pkg::ym2151_i_t   i,
    output chip_pool_pkg::ym2151_o_t   o
);

logic        [7:0] dout;
logic              irq_n;
logic signed [15:0] left, right;
logic              sample_ce, ct1, ct2, ovf;

ym2151sv #(.QLOG2(QLOG2)) chip (
    .clk(clk), .rst(i.rst), .ce(i.ce),
    .cs_n(i.cs_n), .we_n(i.we_n), .rd_n(i.rd_n), .a0(i.a0), .din(i.din), .dout(dout), .irq_n(irq_n), .ic_n(i.ic_n),
    .left(left), .right(right), .sample_ce(sample_ce), .ct1(ct1), .ct2(ct2), .ovf(ovf)
);

assign o.dout      = dout;
assign o.irq_n     = irq_n;
assign o.left      = left;
assign o.right     = right;
assign o.sample_ce = sample_ce;
assign o.ct1       = ct1;
assign o.ct2       = ct2;
assign o.ovf       = ovf;

endmodule
