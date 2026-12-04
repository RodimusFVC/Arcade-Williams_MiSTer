// Based on MAME s11c_bg.cpp, williams.cpp (Barry Rodewald, Jonathan Gevaryahu, Aaron Giles, BSD-3-Clause)
//  Copyright (C) 2026 Rodimus

module williams_bg
(
    input  logic        clk,
    input  logic        reset,
    input  logic        pause,

    input  logic  [7:0] data,
    input  logic        strobe,
    input  logic        resetq,
    output logic        cb2,

    output logic  [1:0] rom_sel,        // ROM U4 / U19 / U20 (3 = none) at 8000-FFFF, in the board's pool
    output logic [14:0] rom_a,
    input  logic  [7:0] rom_d,

    output logic        cvsd_clk,
    output logic        cvsd_digit,

    output logic signed [15:0] audio,

    output chip_pool_pkg::m6809_i_t     m6809_i,
    input  chip_pool_pkg::m6809_o_t     m6809_o,
    output chip_pool_pkg::pia6821_i_t  pia_i,
    input  chip_pool_pkg::pia6821_o_t  pia_o,
    output chip_pool_pkg::ym2151_i_t    ym2151_i,
    input  chip_pool_pkg::ym2151_o_t    ym2151_o,
    output ram_pool_pkg::pram_i_t       pr_i,
    input  ram_pool_pkg::pram_o_t       pr_o
);

logic [4:0] ph = 5'd0;
always_ff @(posedge clk) if (!pause) ph <= (ph == 5'd23) ? 5'd0 : ph + 5'd1;
wire fall_q = !pause && ph == 5'd17;
wire fall_e = !pause && ph == 5'd23;
// MC6809E E / Q levels: each falls on its pulse above; Q rises 6 clk and E 12 clk after the E fall (a withheld fall
// = the level held = a stretched cycle: pause, blitter)
logic [5:0] eq_ph = 6'd63;
logic       e_r = 1'b0, q_r = 1'b0;
wire        e_lv = fall_e ? 1'b0 : (eq_ph == 6'd11) ? 1'b1 : e_r;
wire        q_lv = fall_q ? 1'b0 : (eq_ph == 6'd5) ? 1'b1 : q_r;
always_ff @(posedge clk) begin
    e_r <= e_lv;  q_r <= q_lv;
    if (fall_e)               eq_ph <= 6'd0;
    else if (eq_ph != 6'd63)  eq_ph <= eq_ph + 6'd1;
end

logic rq_d = 1'b1;
logic [5:0] rq_cnt = 6'd0;
always_ff @(posedge clk) begin
    rq_d <= resetq;
    if (reset)                rq_cnt <= 6'd0;
    else if (rq_d && !resetq) rq_cnt <= 6'd48;
    else if (rq_cnt != 6'd0)  rq_cnt <= rq_cnt - 6'd1;
end
wire cpu_rst = reset || rq_cnt != 6'd0;

logic [15:0] a;
logic  [7:0] cpu_do, cpu_di;
logic        rnw;
logic        irqa, irqb;

assign m6809_i.reset_n = ~cpu_rst;
assign m6809_i.halt_n  = 1'b1;
assign m6809_i.cen4    = 1'b0;
assign m6809_i.e       = e_lv;
assign m6809_i.q       = q_lv;
assign m6809_i.mrdy    = 1'b1;
assign m6809_i.dmabreq_n = 1'b1;
assign m6809_i.tsc     = 1'b0;
assign m6809_i.irq_n   = 1'b1;
assign m6809_i.firq_n  = ~irqa;
assign m6809_i.nmi_n   = ~irqb;
assign m6809_i.d       = cpu_di;
assign a      = m6809_o.a;
assign cpu_do = m6809_o.dout;
assign rnw    = m6809_o.rw;

wire wr     = fall_e & ~rnw & ~cpu_rst;
wire cs_ram = a[15:13] == 3'b000;
wire cs_ym  = a[15:13] == 3'b001;
wire cs_pia = a[15:13] == 3'b010;
wire cs_rom = a[15];

logic [7:0] ram_q;
assign pr_i.a_addr = {5'd0, a[10:0]};
assign pr_i.a_d    = cpu_do;
assign pr_i.a_we   = wr & cs_ram;
assign pr_i.b_addr = 16'd0;
assign pr_i.b_d    = 8'h00;
assign pr_i.b_we   = 1'b0;
assign ram_q = pr_o.a_q;

logic [1:0] bank = 2'd0;
always_ff @(posedge clk) begin
    if (cpu_rst) bank <= 2'd0;
    else if (wr && a[15:11] == 5'b01111) bank <= cpu_do[1:0];
    if (reset) begin cvsd_clk <= 1'b0; cvsd_digit <= 1'b0; end
    else if (wr && a[15:11] == 5'b01100) cvsd_clk <= 1'b1;
    else if (wr && a[15:11] == 5'b01101) begin cvsd_clk <= 1'b0; cvsd_digit <= cpu_do[0]; end
end

assign rom_sel = bank;
assign rom_a   = a[14:0];

logic [7:0] pia_do, pa_o, pa_oe;
logic       ca2_o, ca2_oe, cb2_o, ym_irq_n;

assign pia_i.rst     = reset;
assign pia_i.ce      = fall_e & cs_pia & ~cpu_rst;
assign pia_i.cs      = cs_pia;
assign pia_i.rw      = rnw;
assign pia_i.rs      = a[1:0];
assign pia_i.din     = cpu_do;
assign pia_i.pa_i    = 8'hFF;
assign pia_i.pa_pins = 1'b0;
assign pia_i.ca1     = ym_irq_n;
assign pia_i.ca2_i   = 1'b1;
assign pia_i.pb_i    = data;
assign pia_i.cb1     = strobe;
assign pia_i.cb2_i   = 1'b1;
assign pia_do = pia_o.dout;
assign irqa   = pia_o.irqa;
assign irqb   = pia_o.irqb;
assign pa_o   = pia_o.pa_o;
assign pa_oe  = pia_o.pa_oe;
assign ca2_o  = pia_o.ca2_o;
assign ca2_oe = pia_o.ca2_oe;
assign cb2_o  = pia_o.cb2_o;

assign cb2 = cb2_o;

logic [7:0] ym_do;
logic signed [15:0] ym_l, ym_r;

logic [25:0] ym_acc = 26'd0;
logic        ym_cen = 1'b0, ym_p1 = 1'b0, ym_half = 1'b0;
always_ff @(posedge clk) begin
    ym_cen <= 1'b0; ym_p1 <= 1'b0;
    if (!pause) begin
        if (ym_acc >= 26'd48_000_000 - 26'd3_579_545) begin
            ym_acc  <= ym_acc + 26'd3_579_545 - 26'd48_000_000;
            ym_cen  <= 1'b1;
            ym_half <= ~ym_half;
            ym_p1   <= ym_half;
        end else
            ym_acc <= ym_acc + 26'd3_579_545;
    end
end

logic       ym_wr = 1'b0, ym_a0 = 1'b0, ym_seen = 1'b0;
logic [7:0] ym_din = 8'd0;
always_ff @(posedge clk) begin
    if (reset) ym_wr <= 1'b0;
    else if (wr & cs_ym) begin ym_wr <= 1'b1; ym_seen <= 1'b0; ym_a0 <= a[0]; ym_din <= cpu_do; end
    else if (ym_wr && ym_p1) ym_seen <= 1'b1;
    else if (ym_wr && ym_seen) ym_wr <= 1'b0;
end

wire        ca2_pin = ca2_oe ? ca2_o : 1'b1;

assign ym2151_i.rst  = reset;
assign ym2151_i.ce   = ym_cen;
assign ym2151_i.cs_n = !(ym_wr || (cs_ym && rnw));
assign ym2151_i.we_n = !ym_wr;
assign ym2151_i.rd_n = !(cs_ym && rnw);
assign ym2151_i.a0   = ym_wr ? ym_a0 : a[0];
assign ym2151_i.din  = ym_din;
assign ym2151_i.ic_n = ca2_pin;                   // PIA CA2 = YM2151 /IC: writes ignored while low, reset on the rise
assign ym_do    = ym2151_o.dout;
assign ym_irq_n = ym2151_o.irq_n;
assign ym_l     = ym2151_o.left;
assign ym_r     = ym2151_o.right;

always_comb begin
    if      (cs_ram) cpu_di = ram_q;
    else if (cs_ym)  cpu_di = ym_do;
    else if (cs_pia) cpu_di = pia_do;
    else if (cs_rom) cpu_di = (bank == 2'd3) ? 8'h00 : rom_d;
    else             cpu_di = 8'hFF;
end

wire [7:0] dac = (pa_o & pa_oe) | ~pa_oe;
wire signed [15:0] dac_s = $signed({{2{~dac[7]}}, dac[6:0], 7'd0});
logic signed [31:0] dc = 32'sd0;
always_ff @(posedge clk)
    if (fall_e) dc <= dc + (($signed({dac_s, 16'd0}) - dc) >>> 16);
wire signed [15:0] dc_hi = dc[31:16];

wire signed [17:0] dac_ac = $signed({{2{dac_s[15]}}, dac_s}) - $signed({{2{dc_hi[15]}}, dc_hi});
wire signed [21:0] ym_sum = ($signed({{6{ym_l[15]}}, ym_l}) + $signed({{6{ym_r[15]}}, ym_r})) * 22'sd15;
wire signed [17:0] mix    = (dac_ac >>> 1) + $signed({{2{ym_sum[21]}}, ym_sum[21:6]});
assign audio = (mix > 18'sd32767) ? 16'sd32767 : (mix < -18'sd32768) ? -16'sd32768 : mix[15:0];

endmodule
