//  Copyright (C) 2026 Rodimus
// Based on MAME williams_v.cpp (Aaron Giles, BSD-3-Clause)

module williams2_video
(
    input  logic        clk,
    input  logic  [2:0] pc,             // clock within the pixel (ph[2:0])
    input  logic        mysticm,
    input  logic        joust2,

    input  logic  [8:0] fx,
    input  logic  [7:0] fy,
    input  logic  [3:0] fg_pix,

    input  logic  [5:0] fg_color,
    input  logic  [7:0] bg_sel,
    input  logic [11:0] xscroll,

    input  logic [10:0] cpu_a,
    input  logic  [7:0] cpu_d,
    input  logic        tile_we,
    input  logic        pal_we,
    output logic  [7:0] tile_q,
    output logic  [7:0] pal_q,

    output logic [15:0] rom_a,
    input  logic  [7:0] rom_q,

    output logic [23:0] rgb,

    output ram_pool_pkg::pram_i_t tile_pr_i,
    input  ram_pool_pkg::pram_o_t tile_pr_o,
    output ram_pool_pkg::pram_i_t pal_lo_pr_i,
    input  ram_pool_pkg::pram_o_t pal_lo_pr_o,
    output ram_pool_pkg::pram_i_t pal_hi_pr_i,
    input  ram_pool_pkg::pram_o_t pal_hi_pr_o
);

`include "williams2_lut.svh"

wire [18:0] fx171 = {10'd0, fx} * 19'd171;
wire  [8:0] q6    = fx171[18:10];
wire  [8:0] q6x6  = {q6[6:0], 2'b00} + {q6[7:0], 1'b0};
wire  [8:0] r6w   = fx - q6x6;
wire  [2:0] r6    = r6w[2:0];
wire signed [4:0] rem0 = $signed({2'b00, r6}) + $signed({2'b00, xscroll[2:0]}) - 5'sd2;
logic [9:0] u;
logic [2:0] rem;
always_comb begin
    if (rem0 < 0)        begin u = {1'b0, q6} + {1'b0, xscroll[11:3]} - 10'd1; rem = rem0[2:0] + 3'd6; end
    else if (rem0 >= 6)  begin u = {1'b0, q6} + {1'b0, xscroll[11:3]} + 10'd1; rem = rem0[2:0] - 3'd6; end
    else                 begin u = {1'b0, q6} + {1'b0, xscroll[11:3]};         rem = rem0[2:0];        end
end

wire [6:0] col = u[8:2];
wire [3:0] row = fy[7:4];

logic [7:0] tcode;
assign tile_pr_i.a_addr = {5'd0, cpu_a};
assign tile_pr_i.a_d    = cpu_d;
assign tile_pr_i.a_we   = tile_we;
assign tile_pr_i.b_addr = {5'd0, col, row};
assign tile_pr_i.b_d    = 8'h00;
assign tile_pr_i.b_we   = 1'b0;
assign tile_q = tile_pr_o.a_q;
assign tcode  = tile_pr_o.b_q;

logic [1:0] byte_r;
logic [2:0] rem_r;
logic [3:0] row_r, line_r;
logic [7:0] code_r;
always_ff @(posedge clk) if (pc == 3'd0) begin byte_r <= u[1:0]; rem_r <= rem; row_r <= row; line_r <= fy[3:0]; end

wire       flip  = tcode[7] & ~joust2;
wire [1:0] tbyte = flip ? 2'd3 - byte_r : byte_r;
wire [2:0] trem  = flip ? 3'd5 - rem_r  : rem_r;
wire [1:0] part  = trem[2:1];

logic       nib_r;
assign rom_a = joust2 ? {part, tcode[7:0], line_r, tbyte} : {1'b0, part, tcode[6:0], line_r, tbyte};
always_ff @(posedge clk) if (pc == 3'd1) nib_r <= trem[0];

wire [3:0] bg_pix = nib_r ? rom_q[3:0] : rom_q[7:4];

wire       w11 = row_r[1], w12 = row_r[2], w13 = row_r[3];
wire       my0 = bg_sel[0] | (!w13 && !w12) | (!w13 && w12 && !w11);
wire [5:0] bg_col = joust2 ? bg_sel[5:0] : mysticm ? {bg_sel[5:1], my0} : {bg_sel[5:3], row_r[3:1]};

wire [9:0] pen = (fg_pix != 4'd0) ? {fg_color, fg_pix} : {bg_col, bg_pix};

logic [7:0] pal_lo, pal_hi, pal_lo_c, pal_hi_c;
assign pal_lo_pr_i.a_addr = {6'd0, cpu_a[10:1]};
assign pal_lo_pr_i.a_d    = cpu_d;
assign pal_lo_pr_i.a_we   = pal_we && !cpu_a[0];
assign pal_lo_pr_i.b_addr = {6'd0, pen};
assign pal_lo_pr_i.b_d    = 8'h00;
assign pal_lo_pr_i.b_we   = 1'b0;
assign pal_lo_c = pal_lo_pr_o.a_q;
assign pal_lo   = pal_lo_pr_o.b_q;
assign pal_hi_pr_i.a_addr = {6'd0, cpu_a[10:1]};
assign pal_hi_pr_i.a_d    = cpu_d;
assign pal_hi_pr_i.a_we   = pal_we &&  cpu_a[0];
assign pal_hi_pr_i.b_addr = {6'd0, pen};
assign pal_hi_pr_i.b_d    = 8'h00;
assign pal_hi_pr_i.b_we   = 1'b0;
assign pal_hi_c = pal_hi_pr_o.a_q;
assign pal_hi   = pal_hi_pr_o.b_q;
assign pal_q = cpu_a[0] ? pal_hi_c : pal_lo_c;

wire [3:0] inten = pal_hi[7:4];
always_ff @(posedge clk)
    if (pc == 3'd3)
        rgb <= mysticm ? {w2_lv_mr({inten, pal_lo[3:0]}), w2_lv_mg({inten, pal_lo[7:4]}), w2_lv_mb({inten, pal_hi[3:0]})}
                       : {w2_lv   ({inten, pal_lo[3:0]}), w2_lv   ({inten, pal_lo[7:4]}), w2_lv   ({inten, pal_hi[3:0]})};

endmodule
