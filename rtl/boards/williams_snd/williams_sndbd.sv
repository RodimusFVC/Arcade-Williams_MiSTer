//  Copyright (C) 2026 Rodimus

module williams_sndbd
(
    input  logic        clk,
    input  logic        reset,
    input  logic        pause,

    input  logic  [7:0] cmd,
    input  logic        speech,
    input  logic        gen2,
    input  logic        xtal312,
    input  logic  [7:0] bus_i,
    input  logic        bus_pins,
    output logic  [7:0] bus_o,
    output logic  [7:0] bus_oe,
    input  logic        hs_in,
    output logic        hs_out,
    input  logic        cb1_in,
    output logic        cb2_out,
    input  logic        ext_cvsd,
    input  logic        ext_clk,
    input  logic        ext_digit,
    output logic signed [15:0] cvsd_out,

    output logic [15:0] rom_a,
    input  logic  [7:0] rom_d,

    output chip_pool_pkg::m680x_i_t     m6800_i,        // MC6802 / MC6808 (m6800sv MODEL "MC6808": RAM on the board)
    input  chip_pool_pkg::m680x_o_t     m6800_o,
    output chip_pool_pkg::pia6821_i_t  pia_i,
    input  chip_pool_pkg::pia6821_o_t  pia_o,
    output chip_pool_pkg::hc55516_i_t   hc_i,
    input  chip_pool_pkg::hc55516_o_t   hc_o,
    output ram_pool_pkg::pram_i_t       pr_i,
    input  ram_pool_pkg::pram_o_t       pr_o,

    output logic signed [15:0] audio
);

logic [25:0] acc = 26'd0;
logic        tick = 1'b0;
wire  [25:0] xtal = gen2 ? 26'd4_000_000 : xtal312 ? 26'd3_120_000 : 26'd3_579_545;
always_ff @(posedge clk) begin
    tick <= acc >= 26'd48_000_000 - xtal;
    acc  <= (acc >= 26'd48_000_000 - xtal) ? acc + xtal - 26'd48_000_000 : acc + xtal;
end
wire cen = tick & ~pause;

logic [15:0] a;
logic  [7:0] cpu_do, cpu_di;
logic        cpu_wr;
logic        irq;

assign m6800_i.reset_n = ~reset;
assign m6800_i.halt_n  = 1'b1;
assign m6800_i.mr      = 1'b1;
assign m6800_i.re      = 1'b1;
assign m6800_i.irq_n   = ~irq;
assign m6800_i.nmi_n   = 1'b1;
assign m6800_i.irq2_n  = 1'b1;
assign m6800_i.is3_n   = 1'b1;
assign m6800_i.tin     = 1'b0;
assign m6800_i.cen4    = cen;
assign m6800_i.d       = cpu_di;
assign m6800_i.rom_d   = 8'hFF;
assign m6800_i.p1_in = 8'hFF;  assign m6800_i.p2_in = 8'hFF;  assign m6800_i.p3_in = 8'hFF;  assign m6800_i.p4_in = 8'hFF;
assign m6800_i.p5_in = 8'hFF;  assign m6800_i.p6_in = 8'hFF;  assign m6800_i.p7_in = 8'hFF;
// address / R/W / VMA held for the bus cycle (4 cen); a write counts on a valid (VMA) cycle only
wire   vma    = m6800_o.x_cs;
assign cpu_wr = ~m6800_o.rw & vma;
assign a      = m6800_o.a;
assign cpu_do = m6800_o.dout;

logic [15:0] wl_a = 16'd0, cmt_a = 16'd0;
logic  [7:0] wl_d = 8'd0,  cmt_d = 8'd0;
logic        wpend = 1'b0, cmt = 1'b0;
always_ff @(posedge clk) begin
    cmt <= 1'b0;
    if (reset)
        wpend <= 1'b0;
    else if (cen) begin
        if (wpend && (!cpu_wr || a != wl_a)) begin
            cmt_a <= wl_a;
            cmt_d <= wl_d;
            cmt   <= 1'b1;
            wpend <= 1'b0;
        end
        if (cpu_wr) begin
            wl_a  <= a;
            wl_d  <= cpu_do;
            wpend <= 1'b1;
        end
    end
end

wire rd_ram = a[15:8] == 8'h00;
wire rd_pia = vma && (gen2 ? a[15:13] == 3'b001 : a[14:2] == 13'h0100);   // no PIA access in a VMA-low cycle
wire rd_rom = a[15];
wire wr_ram = cmt & (cmt_a[15:8] == 8'h00);
wire wr_pia = cmt & (gen2 ? cmt_a[15:13] == 3'b001 : cmt_a[14:2] == 13'h0100);

logic [7:0] ram_q;

assign pr_i.a_addr = {8'd0, wr_ram ? cmt_a[7:0] : a[7:0]};
assign pr_i.a_d    = cmt_d;
assign pr_i.a_we   = wr_ram;
assign pr_i.b_addr = 16'd0;
assign pr_i.b_d    = 8'h00;
assign pr_i.b_we   = 1'b0;
assign ram_q = pr_o.a_q;

assign rom_a = a;

logic [7:0] pia_do, pa_o, pa_oe, pb_o, pb_oe;
logic       irqa, irqb, ca2_o, cb2_o;

assign pia_i.rst     = reset;
assign pia_i.ce      = wr_pia | (cen & ~cpu_wr & rd_pia);
assign pia_i.cs      = wr_pia | rd_pia;
assign pia_i.rw      = ~wr_pia;
assign pia_i.rs      = wr_pia ? cmt_a[1:0] : a[1:0];
assign pia_i.din     = cmt_d;
assign pia_i.pa_i    = gen2 ? bus_i : 8'hFF;
assign pia_i.pa_pins = gen2 & bus_pins;
assign pia_i.ca1     = gen2 ? hs_in : 1'b1;
assign pia_i.ca2_i   = 1'b1;
assign pia_i.pb_i    = gen2 ? 8'hFF : cmd;
assign pia_i.cb1     = gen2 ? cb1_in : cmd != 8'hFF;
assign pia_i.cb2_i   = 1'b1;
assign pia_do = pia_o.dout;
assign irqa   = pia_o.irqa;
assign irqb   = pia_o.irqb;
assign pa_o   = pia_o.pa_o;
assign pa_oe  = pia_o.pa_oe;
assign ca2_o  = pia_o.ca2_o;
assign pb_o   = pia_o.pb_o;
assign pb_oe  = pia_o.pb_oe;
assign cb2_o  = pia_o.cb2_o;

assign irq = irqa | irqb;

always_comb begin
    if      (rd_ram) cpu_di = ram_q;
    else if (rd_pia) cpu_di = pia_do;
    else if (rd_rom) cpu_di = rom_d;
    else             cpu_di = 8'hFF;
end

assign bus_o  = pa_o;
assign bus_oe = pa_oe;
assign hs_out = ca2_o;
assign cb2_out = cb2_o;

wire [7:0] dac = gen2 ? (pb_o & pb_oe) | ~pb_oe : (pa_o & pa_oe) | ~pa_oe;
wire signed [15:0] dac_s = gen2 ? $signed({{2{~dac[7]}}, dac[6:0], 7'd0}) : $signed({{3{~dac[7]}}, dac[6:0], 6'd0});

// AC-coupled amplifier: the idle DAC level (FF) must not reach the output
logic signed [31:0] dc = 32'sd0;
always_ff @(posedge clk)
    if (tick) dc <= dc + (($signed({dac_s, 16'd0}) - dc) >>> 17);

wire signed [15:0] dc_hi = dc[31:16];

logic signed [15:0] cvsd;
assign hc_i.rst      = reset | ~(speech | ext_cvsd);
assign hc_i.cvsd_clk = ext_cvsd ? ext_clk : cb2_o;
assign hc_i.digit    = ext_cvsd ? ext_digit : ca2_o;
assign cvsd = hc_o.out;
assign cvsd_out = cvsd;

wire signed [17:0] cvsd_m = speech ? ($signed({{2{cvsd[15]}}, cvsd}) - ($signed({{2{cvsd[15]}}, cvsd}) >>> 2)) : 18'sd0;
wire signed [17:0] ac    = dac_s - dc_hi + cvsd_m;
assign audio = (ac > 18'sd32767) ? 16'sd32767 : (ac < -18'sd32768) ? -16'sd32768 : ac[15:0];

endmodule
