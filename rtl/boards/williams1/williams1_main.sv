//  Based on MAME williams.cpp (Fabio Priuli, Angelo Salese, BSD-3-Clause)
//  Copyright (C) 2026 Rodimus

module williams1_main
(
    input  logic        clk,
    input  logic        reset,
    input  logic        pause,
    input  logic  [7:0] variant,
    input  logic        no_wd_flag,

    output logic        cpu_e,          // MC6809E E / Q levels (pool m6809_0)
    output logic        cpu_q,
    output logic        cpu_fe,         // the E fall (bus cycle end) strobe
    output logic        cpu_rst,
    output logic        irq_n,
    output logic        firq_n,
    output logic  [7:0] cpu_di,
    input  logic [15:0] cpu_a,
    input  logic  [7:0] cpu_do,
    input  logic        cpu_rw,

    output logic [18:0] rom_a,
    input  logic  [7:0] rom_d,

    input  logic  [9:0] nv_addr,
    input  logic  [7:0] nv_din,
    input  logic        nv_we,
    output logic  [7:0] nv_dout,

    input  logic  [7:0] in0,
    input  logic  [7:0] in1,
    input  logic  [7:0] in2,
    input  logic  [7:0] in3,
    input  logic  [7:0] in4,
    input  logic  [5:0] gun_x,
    input  logic  [5:0] gun_y,
    input  logic [31:0] an,
    input  logic  [8:0] s49,
    output logic  [7:0] snd_cmd,
    output logic  [7:0] snd_cmd_r,
    output logic  [2:0] pc,
    output logic [15:0] tile_a,
    output logic        bg_strobe,
    input  logic  [7:0] tile_d,
    output logic  [7:0] s2_bus,
    input  logic  [7:0] s2_pa_o,
    input  logic  [7:0] s2_pa_oe,
    input  logic        s2_ca2,
    output logic        s2_cb2,

    input  logic        crt_flip,
    input  logic  [3:0] h_adj,
    input  logic  [3:0] v_adj,

    output chip_pool_pkg::pia6821_i_t [2:0] pia_i,
    input  chip_pool_pkg::pia6821_o_t [2:0] pia_o,
    output chip_pool_pkg::williams_sc_i_t   williams_sc_0_i,
    input  chip_pool_pkg::williams_sc_o_t   williams_sc_0_o,

    output ram_pool_pkg::pram_i_t [6:0] pr_i,
    input  ram_pool_pkg::pram_o_t [6:0] pr_o,

    output logic        ce_pix,
    output logic  [7:0] video_r,
    output logic  [7:0] video_g,
    output logic  [7:0] video_b,
    output logic        video_hs,
    output logic        video_vs,
    output logic        video_hblank,
    output logic        video_vblank
);

logic [5:0] ph = 6'd0;
always_ff @(posedge clk) ph <= (ph == 6'd47) ? 6'd0 : ph + 6'd1;

logic [1:0] pause_d = 2'b00;
always_ff @(posedge clk) pause_d <= {pause_d[0], pause};
wire pause_x = pause | (|pause_d);

logic sc_busy;
wire  e_run = ~pause_x | cpu_rst;
wire   fall_q = (ph == 6'd35) & e_run & ~sc_busy;
wire   fall_e = (ph == 6'd47) & e_run & ~sc_busy;
// MC6809E E / Q levels: each falls on its pulse above; Q rises 12 clk and E 24 clk after the E fall (a withheld fall
// = the level held = a stretched cycle: pause, blitter)
logic [5:0] eq_ph = 6'd63;
logic       e_r = 1'b0, q_r = 1'b0;
wire        e_lv = fall_e ? 1'b0 : (eq_ph == 6'd23) ? 1'b1 : e_r;
wire        q_lv = fall_q ? 1'b0 : (eq_ph == 6'd11) ? 1'b1 : q_r;
always_ff @(posedge clk) begin
    e_r <= e_lv;  q_r <= q_lv;
    if (fall_e)               eq_ph <= 6'd0;
    else if (eq_ph != 6'd63)  eq_ph <= eq_ph + 6'd1;
end
assign cpu_e = e_lv;
assign cpu_fe = fall_e;
assign cpu_q = q_lv;
wire   pia_e  = (ph == 6'd47) & e_run;
assign ce_pix = (ph[2:0] == 3'd7);
assign pc     = ph[2:0];

logic [5:0] us = 6'd0;
logic [8:0] vline = 9'd0;
always_ff @(posedge clk) begin
    if (ph == 6'd47) begin
        us <= us + 6'd1;
        if (us == 6'd63) vline <= (vline == 9'd259) ? 9'd0 : vline + 9'd1;
    end
end

wire [7:0] va_line  = vline[8] ? {6'b111111, vline[1:0]} : vline[7:0];
wire       count240 = &va_line[7:4];
wire       va11     = va_line[5];
wire [8:0] hpix     = {us, 3'd0} - {2'd0, us, 1'b0} + {6'd0, ph[5:3]};

wire no_wd = no_wd_flag || variant == 8'd7 || variant == 8'd8 || variant == 8'd10;
wire [8:0] y0 = gen2 ? 9'd8 : variant == 8'd9 ? 9'd8 : 9'd7;
wire [8:0] y1 = gen2 ? 9'd247 : variant == 8'd9 ? 9'd239 : 9'd246;
logic [3:0] wd_cnt = 4'd0;
logic       wd_kick;
always_ff @(posedge clk) begin
    if (reset || wd_kick || wd_cnt[3])
        wd_cnt <= 4'd0;
    else if (ph == 6'd47 && us == 6'd63 && vline == 9'd259 && !pause && !no_wd)
        wd_cnt <= wd_cnt + 4'd1;
end
assign cpu_rst = reset | wd_cnt[3];

wire defender = (variant == 8'd0 || variant == 8'd7 || variant == 8'd8);
wire mayday   = (variant == 8'd7);
wire jin      = (variant == 8'd8);
wire has_sc   = (variant >= 8'd2 && variant <= 8'd6) || (variant >= 8'd9 && variant <= 8'd11) || (variant >= 8'd15 && variant <= 8'd19);
wire lottofun = (variant == 8'd19);
wire spdball  = (variant == 8'd15);
wire conquest = (variant == 8'd16);
wire blaster  = (variant == 8'd11 || variant == 8'd18);
wire blastkit = (variant == 8'd18);
wire playball = (variant == 8'd9);
wire sc2      = (variant == 8'd5 || blaster);
wire muxed    = (variant == 8'd3 || variant == 8'd5 || variant == 8'd10 || blaster);
wire cmos8    = (variant == 8'd4);
wire sinistar = (variant == 8'd6 || variant == 8'd17);
wire inferno  = (variant == 8'd12);
wire mysticm  = (variant == 8'd13);
wire tshoot   = (variant == 8'd14);
wire joust2   = (variant == 8'd20);
wire gen2     = (variant >= 8'd12 && variant <= 8'd14) || joust2;

logic [15:0] sc_a;
logic  [7:0] sc_do;
logic        sc_we;
wire  [15:0] ba  = sc_busy ? sc_a  : cpu_a;
wire   [7:0] bdo = sc_busy ? sc_do : cpu_do;
wire         wr  = sc_busy ? sc_we : (fall_e & ~cpu_rw & ~cpu_rst);

logic [3:0] page = 4'd0;
logic       rom_sel = 1'b0;
logic       sc_window = 1'b0;
logic [3:0] bl_bank = 4'd0;
logic [6:0] bl_remap = 7'd0;
logic [7:0] bl_vctl = 8'd0;
logic [7:0] w_bank = 8'd0;
logic       w_window = 1'b0;
logic [5:0] w_fg = 6'd0;
logic [7:0] w_bg = 8'd0;
logic [11:0] w_xs = 12'd0;

wire  d_page = defender && ba[15:12] == 4'hC;
wire  d_io   = d_page && page == 4'd0;
wire  d_prom = d_page && page != 4'd0 && page < 4'd8;
wire  d_col  = d_io && ba[11:10] == 2'd0 && !ba[4];
wire  d_vctl = d_io && ba[11:10] == 2'd0 &&  ba[4];
wire  d_cmos = d_io && ba[11:10] == 2'd1;
wire  d_vcnt = d_io && ba[11:10] == 2'd2;
wire  d_pia  = d_io && ba[11:10] == 2'd3 && ba[4:3] == 2'd0;

wire  g_io   = !defender && !gen2 && ba[15:12] == 4'hC;
wire  g_col  = g_io && ba[11:10] == 2'd0;
wire  g_pia  = g_io && ba[11:8] == 4'h8 && ba[2];
wire  g_an   = g_io && ba[11:8] == 4'h8 && ba[3:2] == 2'd0 && spdball;
wire  g_pia3 = g_io && ba[11:8] == 4'h8 && ba[3:2] == 2'd2 && spdball;
wire  g_vsel = g_io && ba[11:8] == 4'h9 && (!blaster || ba[7:6] == 2'd0);
wire  g_c9   = g_io && ba[11:8] == 4'h9 && blaster;
wire  g_sc   = g_io && ba[11:8] == 4'hA && has_sc;
wire  g_vcnt = g_io && ba[11:8] == 4'hB;
wire  g_cmos = g_io && ba[11:10] == 2'd3;
wire  g_dram = (sinistar | inferno | mysticm) && ba[15:12] == 4'hD;
wire  g_rlo  = !defender && !gen2 && rom_sel && ba < 16'h9000;

wire  w_io   = gen2 && ba[15:12] == 4'hC;
wire  w_tile = w_io && !ba[11];
wire  w_bsel = w_io && ba[11:7] == 5'b10000;
wire  w_sc   = w_io && ba[11:7] == 5'b10001;
wire  w_wd   = w_io && ba[11:7] == 5'b10010;
wire  w_pia  = w_io && ba[11:7] == 5'b10011 && !ba[3];
wire  w_cb   = w_io && ba[11:8] == 4'hB;
wire  w_vcnt = w_cb && ba[7:4] == 4'hE;
wire  w_cmos = w_io && ba[11:10] == 2'd3;
wire  w_rlo  = gen2 && w_bank[1:0] != 2'd0 && !ba[15];
wire  w_palv = gen2 && w_bank[1:0] == 2'd3 && ba[15:11] == 5'b10000;
wire  [1:0] w_entry = (w_bank[1:0] == 2'd3) ? {w_bank[2], 1'b0} : w_bank[2:1];

wire  cs_vram = ba < 16'hC000 && !w_palv;
wire  cs_rom  = ba[15:12] >= 4'hD && !g_dram;
wire  cs_col  = d_col | g_col;
wire  cs_cmos = d_cmos | g_cmos | w_cmos;
wire  cs_vcnt = d_vcnt | g_vcnt | w_vcnt;
wire  cs_pia1 = !sc_busy && (defender ? d_pia && !ba[2] : gen2 ? w_pia && !ba[2] : g_pia &&  ba[3]);
wire  cs_pia0 = !sc_busy && (defender ? d_pia &&  ba[2] : gen2 ? w_pia &&  ba[2] : g_pia && !ba[3]);

assign rom_a = d_prom                        ? {3'd0, page - 4'd1, ba[11:0]} :
               (blaster && g_rlo && ba[15:14] == 2'd0) ? {{1'b0, bl_bank} + 5'd4, ba[13:0]} :
               w_rlo                                    ? {{2'b00, w_entry} + 4'd2, ba[14:0]} : {3'd0, ba};

assign wd_kick = wr && (gen2 ? w_wd && bdo[5:0] == 6'h14 :
                      (defender ? d_vctl && ba[9:2] == 8'hFF : ba == 16'hCBFF) && bdo[7:1] == 7'h1C);

always_ff @(posedge clk) begin
    if (cpu_rst) begin
        page <= 4'd0;
        rom_sel <= 1'b0;
        sc_window <= 1'b0;
        bl_bank <= 4'd0;
        bl_vctl <= 8'd0;
        w_bank <= 8'd0;
        w_window <= 1'b0;
    end else begin
        if (wr && w_bsel) w_bank <= bdo;
        if (wr && w_cb) begin
            case (ba[7:5])
                3'd0: w_fg <= bdo[5:0];
                3'd1: w_bg <= bdo;
                3'd2: w_xs[3:0]  <= {bdo[7], bdo[2:0]};
                3'd3: w_xs[11:4] <= bdo;
                3'd5: w_window <= bdo[0];
                default: ;
            endcase
        end
        if (wr && defender && ba[15:12] == 4'hD)
            page <= bdo[3:0];
        if (wr && g_vsel) begin
            rom_sel   <= bdo[0];
            sc_window <= bdo[2] & (sinistar | blaster);
        end
        if (wr && g_c9) begin
            if (ba[7:6] == 2'd1) bl_remap <= bdo[6:0];
            if (ba[7:6] == 2'd2) bl_bank  <= bdo[3:0];
            if (ba[7:6] == 2'd3) bl_vctl  <= bdo;
        end
    end
end

wire may_prot = mayday && !sc_busy && cpu_rw && ba[15:1] == 15'h50C8;
logic [7:0] vram_cpu_q, vram_q;
logic [8:0] fx;
logic [7:0] fy;
logic [15:0] vid_a;
logic        vid_we;
logic  [7:0] w2_pal_q, w2_tile_q;
logic [23:0] w2_rgb;

wire  [15:0] va_cpu = may_prot ? ba + 16'd3 : ba;
logic        vsel_a, vsel_b;
logic  [7:0] vlo_a, vhi_a, vlo_b, vhi_b;
always_ff @(posedge clk) begin vsel_a <= va_cpu[15]; vsel_b <= vid_a[15]; end
assign pr_i[0].a_addr = {1'b0, va_cpu[14:0]};
assign pr_i[0].a_d    = bdo;
assign pr_i[0].a_we   = wr & cs_vram & ~va_cpu[15];
assign pr_i[0].b_addr = {1'b0, vid_a[14:0]};
assign pr_i[0].b_d    = 8'h00;
assign pr_i[0].b_we   = vid_we & ~vid_a[15];
assign vlo_a = pr_o[0].a_q;
assign vlo_b = pr_o[0].b_q;
assign pr_i[1].a_addr = {2'b0, va_cpu[13:0]};
assign pr_i[1].a_d    = bdo;
assign pr_i[1].a_we   = wr & cs_vram & va_cpu[15];
assign pr_i[1].b_addr = {2'b0, vid_a[13:0]};
assign pr_i[1].b_d    = 8'h00;
assign pr_i[1].b_we   = vid_we & vid_a[15];
assign vhi_a = pr_o[1].a_q;
assign vhi_b = pr_o[1].b_q;
assign vram_cpu_q = vsel_a ? vhi_a : vlo_a;
assign vram_q     = vsel_b ? vhi_b : vlo_b;

logic [7:0] pal[16];
always_ff @(posedge clk)
    if (wr && cs_col) pal[ba[3:0]] <= bdo;

logic [7:0] cmos_q;
assign pr_i[4].a_addr = {6'd0, defender ? {2'b00, ba[7:0]} : ba[9:0]};
assign pr_i[4].a_d    = cmos8 ? bdo : bdo | 8'hF0;
assign pr_i[4].a_we   = wr & cs_cmos;
assign pr_i[4].b_addr = {6'd0, nv_addr};
assign pr_i[4].b_d    = nv_din;
assign pr_i[4].b_we   = nv_we;
assign cmos_q  = pr_o[4].a_q;
assign nv_dout = pr_o[4].b_q;

logic [7:0] dram_q;
assign pr_i[2].a_addr = {4'd0, ba[11:0]};
assign pr_i[2].a_d    = bdo;
assign pr_i[2].a_we   = wr & g_dram;
assign pr_i[2].b_addr = 16'd0;
assign pr_i[2].b_d    = 8'h00;
assign pr_i[2].b_we   = 1'b0;
assign dram_q = pr_o[2].a_q;

assign williams_sc_0_i.rst       = cpu_rst;
assign williams_sc_0_i.run       = ph == 6'd0 && !pause_x;
assign williams_sc_0_i.reg_we    = wr & (g_sc | w_sc) & ~sc_busy;
assign williams_sc_0_i.reg_a     = cpu_a[2:0];
assign williams_sc_0_i.reg_d     = cpu_do;
assign williams_sc_0_i.size_xor  = (sc2 | gen2) ? 3'd0 : 3'd4;
assign williams_sc_0_i.clip_addr = sinistar ? 16'h7400 : blaster ? 16'h9700 : gen2 ? 16'h9000 : 16'hC000;
assign williams_sc_0_i.window    = gen2 ? w_window : sc_window;
assign williams_sc_0_i.remap_en  = blaster;
assign williams_sc_0_i.remap_idx = bl_remap;
assign williams_sc_0_i.din       = cpu_di;
assign williams_sc_0_i.vram_q    = vram_cpu_q;
assign sc_busy = williams_sc_0_o.busy;
assign sc_a    = williams_sc_0_o.a;
assign sc_do   = williams_sc_0_o.dout;
assign sc_we   = williams_sc_0_o.we;

logic [7:0] pia0_do, pia1_do, pia1_pb, pia1_pb_oe, pia0_pb, pia0_pb_oe;
logic       pia1_irqa, pia1_irqb, pia0_irqa, pia0_irqb, pia0_cb2, pia0_cb2_oe, pia0_ca2, pia0_ca2_oe, pia1_cb2;
logic       pia1_ca2, pia1_ca2_oe;
assign bg_strobe = pia1_ca2_oe ? pia1_ca2 : 1'b1;

wire p2_sel = (muxed && pia0_cb2_oe && !pia0_cb2) || ((inferno | tshoot | joust2) && pia0_ca2_oe && pia0_ca2);
wire [3:0] dial = 4'd0 - an[13:10];
wire [7:0] pa0_in = tshoot   ? (p2_sel ? {in3[7:6], gun_x ^ {1'b0, gun_x[5:1]}} : {in0[7:6], gun_y ^ {1'b0, gun_y[5:1]}}) :
                    conquest ? {in0[7:4], dial[3:2], in0[1:0]} :
                    joust2   ? {in0[7:4], p2_sel ? in3[3:0] : in0[3:0]} :
                    (s49[8] && (sinistar || (blaster && (p2_sel ^ blastkit)))) ? s49[7:0] :
                    lottofun ? {tk_status, in0[6:0]} :
                    p2_sel   ? in3 : in0;
wire [7:0] pb0_in = conquest ? {in1[7:2], dial[1:0]} : p2_sel ? in4 : in1;

wire        tk_motor = lottofun && pia0_pb_oe[7] && !pia0_pb[7];
logic       tk_on = 1'b0, tk_status = 1'b0;
logic [21:0] tk_cnt = 22'd0;
always_ff @(posedge clk) begin
    tk_on <= tk_motor;
    if (tk_motor && !tk_on) begin tk_status <= 1'b0; tk_cnt <= 22'd0; end
    else if (tk_motor && !pause_x) begin
        tk_cnt <= (tk_cnt == 22'd3_359_999) ? 22'd0 : tk_cnt + 22'd1;
        if (tk_cnt == 22'd3_359_999) tk_status <= ~tk_status;
    end
end

wire endscreen = !(vline >= 9'd254 || vline < 9'd8);

assign s2_bus = (pia1_pb & pia1_pb_oe) | (s2_pa_o & s2_pa_oe & ~pia1_pb_oe) | ~(pia1_pb_oe | s2_pa_oe);
assign s2_cb2 = pia1_cb2;

assign pia_i[0].rst     = cpu_rst;
assign pia_i[0].ce      = pia_e;
assign pia_i[0].cs      = cs_pia0;
assign pia_i[0].rw      = cpu_rw;
assign pia_i[0].rs      = cpu_a[1:0];
assign pia_i[0].din     = cpu_do;
assign pia_i[0].pa_i    = pa0_in;
assign pia_i[0].pa_pins = 1'b0;
assign pia_i[0].ca1     = gen2 ? endscreen : 1'b0;
assign pia_i[0].ca2_i   = 1'b0;
assign pia_i[0].pb_i    = pb0_in;
assign pia_i[0].cb1     = gen2 ? va11 : 1'b0;
assign pia_i[0].cb2_i   = 1'b0;
assign pia0_do     = pia_o[0].dout;
assign pia0_irqa   = pia_o[0].irqa;
assign pia0_irqb   = pia_o[0].irqb;
assign pia0_ca2    = pia_o[0].ca2_o;
assign pia0_ca2_oe = pia_o[0].ca2_oe;
assign pia0_pb     = pia_o[0].pb_o;
assign pia0_pb_oe  = pia_o[0].pb_oe;
assign pia0_cb2    = pia_o[0].cb2_o;
assign pia0_cb2_oe = pia_o[0].cb2_oe;

assign pia_i[1].rst     = cpu_rst;
assign pia_i[1].ce      = pia_e;
assign pia_i[1].cs      = cs_pia1;
assign pia_i[1].rw      = cpu_rw;
assign pia_i[1].rs      = cpu_a[1:0];
assign pia_i[1].din     = cpu_do;
assign pia_i[1].pa_i    = in2;
assign pia_i[1].pa_pins = 1'b0;
assign pia_i[1].ca1     = gen2 ? va11 : count240;
assign pia_i[1].ca2_i   = 1'b0;
assign pia_i[1].pb_i    = gen2 ? s2_bus : 8'hFF;
assign pia_i[1].cb1     = gen2 ? s2_ca2 : va11;
assign pia_i[1].cb2_i   = 1'b0;
assign pia1_do     = pia_o[1].dout;
assign pia1_irqa   = pia_o[1].irqa;
assign pia1_irqb   = pia_o[1].irqb;
assign pia1_ca2    = pia_o[1].ca2_o;
assign pia1_ca2_oe = pia_o[1].ca2_oe;
assign pia1_pb     = pia_o[1].pb_o;
assign pia1_pb_oe  = pia_o[1].pb_oe;
assign pia1_cb2    = pia_o[1].cb2_o;

logic [7:0] pia3_do;
assign pia_i[2].rst     = cpu_rst;
assign pia_i[2].ce      = pia_e;
assign pia_i[2].cs      = !sc_busy && g_pia3;
assign pia_i[2].rw      = cpu_rw;
assign pia_i[2].rs      = cpu_a[1:0];
assign pia_i[2].din     = cpu_do;
assign pia_i[2].pa_i    = in3;
assign pia_i[2].pa_pins = 1'b0;
assign pia_i[2].ca1     = 1'b0;
assign pia_i[2].ca2_i   = 1'b0;
assign pia_i[2].pb_i    = in4;
assign pia_i[2].cb1     = 1'b0;
assign pia_i[2].cb2_i   = 1'b0;
assign pia3_do = pia_o[2].dout;

assign irq_n  = ~(pia1_irqa | pia1_irqb | (mysticm & pia0_irqb) | (tshoot & (pia0_irqa | pia0_irqb)));
assign firq_n = ~(mysticm & pia0_irqa);

wire [7:0] pb_pins = (pia1_pb & pia1_pb_oe) | ~pia1_pb_oe;
assign snd_cmd   = (blaster && !blastkit) ? pb_pins | 8'h80 : pb_pins | (playball ? 8'h00 : 8'hC0);
assign snd_cmd_r = {1'b1, pb_pins[7], pb_pins[5:0]};

always_comb begin
    if      (g_rlo)   cpu_di = rom_d;
    else if (w_rlo)   cpu_di = rom_d;
    else if (w_palv)  cpu_di = w2_pal_q;
    else if (cs_vram) cpu_di = vram_cpu_q;
    else if (cs_rom)  cpu_di = rom_d;
    else if (d_prom)  cpu_di = rom_d;
    else if (w_tile)  cpu_di = w2_tile_q;
    else if (g_dram)  cpu_di = dram_q;
    else if (cs_cmos) cpu_di = cmos_q;
    else if (cs_vcnt) cpu_di = gen2 ? vline[7:0] : {va_line[7:2], 2'b00};
    else if (g_an)    cpu_di = an[{ba[1:0], 3'b000} +: 8];
    else if (g_pia3)  cpu_di = pia3_do;
    else if (cs_pia1) cpu_di = pia1_do;
    else if (cs_pia0) cpu_di = pia0_do;
    else              cpu_di = 8'h00;
end

wire [8:0] x0 = jin ? 9'd0   : defender ? 9'd12  : gen2 ? 9'd8   : 9'd6;
wire [8:0] x1 = jin ? 9'd315 : defender ? 9'd303 : gen2 ? 9'd283 : 9'd297;

assign fx = crt_flip ? (x0 + x1 - hpix) : hpix;
wire [7:0] yy = y0[7:0] + y1[7:0];
assign fy = crt_flip ? (yy - va_line) : va_line;

function automatic [7:0] lv_rg(input [2:0] v);
    case (v)
        3'd0: lv_rg = 8'd0;   3'd1: lv_rg = 8'd38;  3'd2: lv_rg = 8'd81;  3'd3: lv_rg = 8'd118;
        3'd4: lv_rg = 8'd137; 3'd5: lv_rg = 8'd174; 3'd6: lv_rg = 8'd217; 3'd7: lv_rg = 8'd255;
    endcase
endfunction
function automatic [7:0] lv_b(input [1:0] v);
    case (v)
        2'd0: lv_b = 8'd0;  2'd1: lv_b = 8'd95;  2'd2: lv_b = 8'd160;  2'd3: lv_b = 8'd255;
    endcase
endfunction

function automatic [23:0] pen(input [7:0] c);
    pen = {lv_rg(c[2:0]), lv_rg(c[5:3]), lv_b(c[7:6])};
endfunction

wire       first_px = (fx[0] == crt_flip);
logic [7:0] vbyte_l;
wire  [7:0] vbyte = first_px ? vram_q : vbyte_l;
always_ff @(posedge clk) if (ce_pix && first_px) vbyte_l <= vram_q;

wire [3:0] nib = fx[0] ? vbyte[3:0] : vbyte[7:4];
wire [7:0] col = pal[nib];

logic  [7:0] p0_base, p0_line, sctl;
logic [23:0] color0 = 24'd0;
logic        erase = 1'b0;
wire  line_rd = blaster && us == 6'd0;
always_comb begin
    vid_a = {fx[8:1], fy};
    if (line_rd)
        vid_a = (ph < 6'd3) ? 16'hBB00 : (ph < 6'd6) ? {8'hBB, fy} : {8'hBC, fy};
end
always_ff @(posedge clk) begin
    if (line_rd) begin
        if (ph == 6'd2) p0_base <= vram_q;
        if (ph == 6'd5) p0_line <= vram_q;
        if (ph == 6'd8) sctl    <= vram_q;
        if (ph == 6'd9) begin
            if (bl_vctl[0] & sctl[0])                  color0 <= pen(~p0_line);
            else if (vline == 9'd7 || !bl_vctl[0])     color0 <= pen(~p0_base);
            erase <= bl_vctl[1] & sctl[1];
        end
    end
end
assign vid_we = blaster && erase && !first_px && ph[2:0] == 3'd3 && !line_rd &&
                vline >= 9'd7 && vline <= 9'd246 && hpix >= x0 && hpix <= x1;

williams2_video w2_video
(
    .clk(clk), .pc(ph[2:0]), .mysticm(mysticm), .joust2(joust2),
    .fx(fx), .fy(fy), .fg_pix(nib),
    .fg_color(w_fg), .bg_sel(w_bg), .xscroll(w_xs),
    .cpu_a(ba[10:0]), .cpu_d(bdo), .tile_we(wr & w_tile), .pal_we(wr & w_palv), .tile_q(w2_tile_q), .pal_q(w2_pal_q),
    .rom_a(tile_a), .rom_q(tile_d),
    .rgb(w2_rgb),
    .tile_pr_i(pr_i[3]), .tile_pr_o(pr_o[3]), .pal_lo_pr_i(pr_i[5]), .pal_lo_pr_o(pr_o[5]),
    .pal_hi_pr_i(pr_i[6]), .pal_hi_pr_o(pr_o[6])
);

wire [23:0] rgb = gen2 ? w2_rgb : (blaster && nib == 4'd0) ? (color0 | pen(pal[0])) : pen(col);

wire [8:0] hs_beg = 9'd336 + {{5{h_adj[3]}}, h_adj};
wire [8:0] vs_beg = 9'd248 + {{5{v_adj[3]}}, v_adj};

always_ff @(posedge clk) begin
    if (ce_pix) begin
        video_r      <= rgb[23:16];
        video_g      <= rgb[15:8];
        video_b      <= rgb[7:0];
        video_hblank <= (hpix < x0) || (hpix > x1);
        video_vblank <= (vline < y0) || (vline > y1);
        video_hs     <= (hpix >= hs_beg) && (hpix < hs_beg + 9'd24);
        video_vs     <= (vline >= vs_beg) && (vline < vs_beg + 9'd12);
    end
end

endmodule
