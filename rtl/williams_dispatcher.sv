//  Copyright (C) 2026 Rodimus

module williams_dispatcher
(
    input  logic        clk,
    input  logic        reset,
    input  logic        pause,
    input  logic  [7:0] variant,
    input  logic        no_wd,
    input  logic        swap07,
    input  logic        snd312,
    output logic        ce_pix,

    input  logic  [7:0] in0,
    input  logic  [7:0] in1,
    input  logic  [7:0] in2,
    input  logic  [7:0] in3,
    input  logic  [7:0] in4,
    input  logic  [5:0] gun_x,
    input  logic  [5:0] gun_y,
    input  logic [31:0] an,
    input  logic  [8:0] s49,

    input  logic [24:0] ioctl_addr,
    input  logic  [7:0] ioctl_dout,
    input  logic        ioctl_wr0,
    input  logic [295:0] rom_map,       // MRA index 1 bytes 148-184, byte 148 in [7:0]

    input  logic  [9:0] nv_addr,
    input  logic  [7:0] nv_din,
    input  logic        nv_we,
    output logic  [7:0] nv_dout,

    input  logic        crt_flip,
    input  logic  [3:0] h_adj,
    input  logic  [3:0] v_adj,

    output logic  [7:0] video_r,
    output logic  [7:0] video_g,
    output logic  [7:0] video_b,
    output logic        video_hs,
    output logic        video_vs,
    output logic        video_hblank,
    output logic        video_vblank,

    output logic signed [15:0] audio,
    output logic signed [15:0] audio_r,

    output logic [15:0] cpu_wa,
    output logic  [7:0] cpu_wd,
    output logic        cpu_we
);

/////////////////////////////  ROM pool  /////////////////////////////

wire [7:0] map_b[37];
genvar gi;
generate for (gi = 0; gi < 37; gi++) begin : mapb assign map_b[gi] = rom_map[gi*8 +: 8]; end endgenerate
wire [7:0] bank_base = map_b[24];
wire [7:0] tile_base = map_b[25];

logic [18:0] rom_a;
logic  [7:0] rom_d, pool_qb;
wire  [7:0] mpage = map_b[{2'b00, rom_a[15:12]}];
wire [18:0] bank_off = rom_a - 19'h10000;
wire [18:0] main_pa  = rom_a[18:16] == 3'd0 ? {mpage[6:0], rom_a[11:0]} : {bank_base[6:0], 12'd0} + bank_off;
wire        main_ok  = rom_a[18:16] == 3'd0 ? mpage != 8'hFF : !rom_a[18];
logic       main_ok_r;
always_ff @(posedge clk) main_ok_r <= main_ok;
assign rom_d = !main_ok_r ? 8'h00 : swap07 ? {pool_qb[0], pool_qb[6:1], pool_qb[7]} : pool_qb;

logic [15:0] snd1_a, snd2_a;
logic [15:0] tile_a;
logic  [2:0] pc;
logic  [7:0] pool_qa, snd1_d, snd2_d;
logic  [1:0] bg_sel;
logic [14:0] bg_a;
wire        joust2 = (variant == 8'd20);
wire  [7:0] s1page = map_b[{3'b010, snd1_a[14:12]}], s2page = map_b[6'd26 + {3'b000, snd2_a[14:12]}];
wire  [7:0] bgbase = bg_sel == 2'd3 ? 8'hFF : map_b[6'd34 + {4'd0, bg_sel}];
wire  [18:0] s1_pa = {s1page[6:0], snd1_a[11:0]}, s2_pa = {s2page[6:0], snd2_a[11:0]};
wire  [18:0] t_pa  = {tile_base[6:0], 12'd0} + {3'd0, tile_a};
wire  [18:0] bg_pa = {bgbase[6:0], 12'd0} + {4'd0, bg_a};
logic [18:0] a_addr;
always_comb begin
    if (reset)                        a_addr = ioctl_addr[18:0];
    else if (pc == 3'd1)              a_addr = t_pa;
    else if (pc == 3'd2 || pc == 3'd6) a_addr = joust2 ? bg_pa : s2_pa;
    else                              a_addr = s1_pa;
end

rom_pool pool
(
    .clk(clk),
    .a_addr(a_addr), .a_din(ioctl_dout), .a_we(ioctl_wr0 && (ioctl_addr < 25'h39000 || ioctl_addr[24:16] == 9'h004)),
    .a_q(pool_qa),
    .b_addr(main_pa), .b_q(pool_qb)
);

logic s1_ok, s2_ok;
always_ff @(posedge clk) begin
    if (pc == 3'd0 || pc == 3'd4) s1_ok <= s1page != 8'hFF && snd1_a[15];
    if (pc == 3'd2 || pc == 3'd6) s2_ok <= joust2 ? bg_sel != 2'd3 && bgbase != 8'hFF : s2page != 8'hFF && snd2_a[15];
    if (pc == 3'd1 || pc == 3'd5) snd1_d <= s1_ok ? pool_qa : 8'h00;
    if (pc == 3'd3 || pc == 3'd7) snd2_d <= s2_ok ? pool_qa : 8'h00;
end

/////////////////////////////  Shared CPU / sound chip pool  /////////////////////////////
//   m6809_0: main MC6809E                       m6809_1: Joust 2 BG board MC68B09E
//   m6800_0:  sound board MC6808                m6800_1:  second sound board MC6808 (Blaster, Sinistar cockpit)
//   pia6821[0]: interface board PIA (IC1)       pia6821[1]: ROM board PIA (IC22)
//   pia6821[2]: Speed Ball third PIA | second sound board PIA (Blaster, cockpit) | Joust 2 BG board PIA
//   pia6821[3]: sound board PIA
//   hc55516_0:  sound board CVSD decoder (Sinistar, PlayBall!, cockpit, Joust 2 BG board clock / digit; the second
//   ym2151_0:   Joust 2 BG board YM2151
wire blaster = (variant == 8'd11);
wire cockpit = (variant == 8'd17);

logic [15:0] cpu_a;
logic  [7:0] cpu_do, cpu_di;
logic        cpu_rw, cpu_e, cpu_q, cpu_fe, cpu_rst, irq_n, firq_n;

// m6809_0: main CPU, m6809_1: Joust 2 background sound CPU (MC6809E: E / Q levels from the boards): chips-repo m6809sv
chip_pool_pkg::m6809_i_t m6809_0_i, m6809_1_i;
chip_pool_pkg::m6809_o_t m6809_0_o, m6809_1_o;
assign m6809_0_i.reset_n   = ~cpu_rst;
assign m6809_0_i.halt_n    = 1'b1;
assign m6809_0_i.cen4      = 1'b0;
assign m6809_0_i.e         = cpu_e;
assign m6809_0_i.q         = cpu_q;
assign m6809_0_i.irq_n     = irq_n;
assign m6809_0_i.firq_n    = firq_n;
assign m6809_0_i.nmi_n     = 1'b1;
assign m6809_0_i.mrdy      = 1'b1;
assign m6809_0_i.dmabreq_n = 1'b1;
assign m6809_0_i.tsc       = 1'b0;
assign m6809_0_i.d         = cpu_di;
assign cpu_a  = m6809_0_o.a;
assign cpu_do = m6809_0_o.dout;
assign cpu_rw = m6809_0_o.rw;

chip_pool_pkg::m6809_i_t m6809_i [2];
chip_pool_pkg::m6809_o_t m6809_o [2];
assign m6809_i[0] = m6809_0_i;  assign m6809_i[1] = m6809_1_i;
assign m6809_0_o = m6809_o[0];  assign m6809_1_o = m6809_o[1];
genvar gc;
generate
    for (gc = 0; gc < 2; gc = gc + 1) begin : g_m6809
        m6809sv #(.MODEL("MC6809E")) m6809
        (
            .clk(clk), .cen4(1'b0), .e_in(m6809_i[gc].e), .q_in(m6809_i[gc].q), .reset_n(m6809_i[gc].reset_n),
            .halt_n(m6809_i[gc].halt_n), .nmi_n(m6809_i[gc].nmi_n), .firq_n(m6809_i[gc].firq_n), .irq_n(m6809_i[gc].irq_n),
            .mrdy(1'b1), .dmabreq_n(1'b1), .tsc(1'b0), .d(m6809_i[gc].d),
            .a(m6809_o[gc].a), .dout(m6809_o[gc].dout), .rw(m6809_o[gc].rw), .ba(m6809_o[gc].ba), .bs(m6809_o[gc].bs),
            .e(m6809_o[gc].e), .q(m6809_o[gc].q), .lic(m6809_o[gc].lic), .avma(m6809_o[gc].avma),
            .busy(m6809_o[gc].busy), .drive(m6809_o[gc].drive)
        );
    end
endgenerate

// m6800_0 / _1: sound CPUs (MC6802 / MC6808; the board supplies the 128 B RAM, so MODEL "MC6808"): chips-repo m6800sv
chip_pool_pkg::m680x_i_t m6800_0_i, m6800_1_i;
chip_pool_pkg::m680x_o_t m6800_0_o, m6800_1_o;
chip_pool_pkg::m680x_i_t m6800_i [2];
chip_pool_pkg::m680x_o_t m6800_o [2];
assign m6800_i[0] = m6800_0_i;  assign m6800_i[1] = m6800_1_i;
assign m6800_0_o = m6800_o[0];  assign m6800_1_o = m6800_o[1];
generate
    for (gc = 0; gc < 2; gc = gc + 1) begin : g_m6800
        m6800sv #(.MODEL("MC6808")) m6800
        (
            .clk(clk), .cen4(m6800_i[gc].cen4), .reset_n(m6800_i[gc].reset_n), .halt_n(m6800_i[gc].halt_n),
            .mr(m6800_i[gc].mr), .re(m6800_i[gc].re), .irq_n(m6800_i[gc].irq_n), .nmi_n(m6800_i[gc].nmi_n),
            .d(m6800_i[gc].d), .a(m6800_o[gc].a), .dout(m6800_o[gc].dout), .rw(m6800_o[gc].rw), .vma(m6800_o[gc].vma),
            .ba(m6800_o[gc].ba), .e(m6800_o[gc].e), .q(m6800_o[gc].q), .x_cs(m6800_o[gc].x_cs), .rom_a(), .rom_d(8'hFF),
            .p1_in(8'hFF), .p2_in(5'h1F), .p3_in(8'hFF), .p4_in(8'hFF), .is3_n(1'b1), .p1_out(), .p1_ddr(), .p2_out(),
            .p2_ddr(), .p3_out(), .p3_ddr(), .p4_out(), .p4_ddr(), .os3_n(), .mode()
        );
        assign m6800_o[gc].os3_n = 1'b1;  assign m6800_o[gc].rom_a = '0;
        assign m6800_o[gc].p1_out = 8'h00;  assign m6800_o[gc].p2_out = 8'h00;  assign m6800_o[gc].p3_out = 8'h00;
        assign m6800_o[gc].p4_out = 8'h00;  assign m6800_o[gc].p5_out = 8'h00;  assign m6800_o[gc].p6_out = 8'h00;
        assign m6800_o[gc].p7_out = 8'h00;  assign m6800_o[gc].p1_ddr = 8'h00;  assign m6800_o[gc].p2_ddr = 8'h00;
        assign m6800_o[gc].p3_ddr = 8'h00;  assign m6800_o[gc].p4_ddr = 8'h00;  assign m6800_o[gc].p5_ddr = 8'h00;
        assign m6800_o[gc].p6_ddr = 8'h00;  assign m6800_o[gc].p7_ddr = 8'h00;
    end
endgenerate

chip_pool_pkg::pia6821_i_t [2:0] m_pia_i;
chip_pool_pkg::pia6821_o_t [2:0] m_pia_o;
chip_pool_pkg::pia6821_i_t       snd1_pia_i, snd2_pia_i, bg_pia_i;
chip_pool_pkg::pia6821_o_t       snd1_pia_o, snd2_pia_o, bg_pia_o;
chip_pool_pkg::pia6821_i_t [3:0] pia6821_i;
chip_pool_pkg::pia6821_o_t [3:0] pia6821_o;
assign pia6821_i[0] = m_pia_i[0];
assign pia6821_i[1] = m_pia_i[1];
assign pia6821_i[2] = joust2 ? bg_pia_i : (blaster | cockpit) ? snd2_pia_i : m_pia_i[2];
assign pia6821_i[3] = snd1_pia_i;
assign m_pia_o    = pia6821_o[2:0];
assign snd2_pia_o = pia6821_o[2];
assign bg_pia_o   = pia6821_o[2];
assign snd1_pia_o = pia6821_o[3];

genvar pi;
generate
    for (pi = 0; pi < 4; pi++) begin : g_pia6821
        pia6821 u
        (
            .clk(clk), .rst(pia6821_i[pi].rst), .ce(pia6821_i[pi].ce), .cs(pia6821_i[pi].cs), .rw(pia6821_i[pi].rw),
            .rs(pia6821_i[pi].rs), .din(pia6821_i[pi].din), .dout(pia6821_o[pi].dout),
            .irqa(pia6821_o[pi].irqa), .irqb(pia6821_o[pi].irqb),
            .pa_i(pia6821_i[pi].pa_i), .pa_pins(pia6821_i[pi].pa_pins), .pa_o(pia6821_o[pi].pa_o), .pa_oe(pia6821_o[pi].pa_oe),
            .ca1(pia6821_i[pi].ca1), .ca2_i(pia6821_i[pi].ca2_i), .ca2_o(pia6821_o[pi].ca2_o), .ca2_oe(pia6821_o[pi].ca2_oe),
            .pb_i(pia6821_i[pi].pb_i), .pb_o(pia6821_o[pi].pb_o), .pb_oe(pia6821_o[pi].pb_oe),
            .cb1(pia6821_i[pi].cb1), .cb2_i(pia6821_i[pi].cb2_i), .cb2_o(pia6821_o[pi].cb2_o), .cb2_oe(pia6821_o[pi].cb2_oe)
        );
    end
endgenerate

chip_pool_pkg::hc55516_i_t hc55516_0_i, snd2_hc_i;
chip_pool_pkg::hc55516_o_t hc55516_0_o, snd2_hc_o;
logic signed [15:0] hc55516_0_out;
hc55516 hc55516_0
(
    .clk(clk), .rst(hc55516_0_i.rst), .cvsd_clk(hc55516_0_i.cvsd_clk), .digit(hc55516_0_i.digit), .out(hc55516_0_out)
);
assign hc55516_0_o.out = hc55516_0_out;
assign snd2_hc_o       = '0;

chip_pool_pkg::ym2151_i_t ym2151_0_i;
chip_pool_pkg::ym2151_o_t ym2151_0_o;
ym2151sv_fleet ym2151_0 (.clk(clk), .i(ym2151_0_i), .o(ym2151_0_o));

chip_pool_pkg::williams_sc_i_t williams_sc_0_i;
chip_pool_pkg::williams_sc_o_t williams_sc_0_o;
logic [10:0] rm_a_a, rm_b_a;
logic  [7:0] rm_a_q, rm_b_q;
williams_sc williams_sc_0
(
    .clk(clk), .rst(williams_sc_0_i.rst), .run(williams_sc_0_i.run),
    .reg_we(williams_sc_0_i.reg_we), .reg_a(williams_sc_0_i.reg_a), .reg_d(williams_sc_0_i.reg_d),
    .size_xor(williams_sc_0_i.size_xor), .clip_addr(williams_sc_0_i.clip_addr), .window(williams_sc_0_i.window),
    .remap_en(williams_sc_0_i.remap_en), .remap_idx(williams_sc_0_i.remap_idx),
    .remap_a_a(rm_a_a), .remap_a_q(rm_a_q), .remap_b_a(rm_b_a), .remap_b_q(rm_b_q),
    .busy(williams_sc_0_o.busy), .a(williams_sc_0_o.a), .dout(williams_sc_0_o.dout), .we(williams_sc_0_o.we),
    .din(williams_sc_0_i.din), .vram_q(williams_sc_0_i.vram_q)
);

/////////////////////////////  Shared ROM blocks  /////////////////////////////
wire         remap_we = ioctl_wr0 && ioctl_addr[24:11] == 14'h00A0;
dpram_dc #(.widthad_a(11)) rom_remap
(
    .clock_a(clk), .address_a(remap_we ? ioctl_addr[10:0] : rm_a_a), .data_a(ioctl_dout), .wren_a(remap_we), .q_a(rm_a_q),
    .clock_b(clk), .address_b(rm_b_a), .q_b(rm_b_q)
);

/////////////////////////////  Shared RAM pool  /////////////////////////////
//   block 0, 32K: video RAM 0000-7FFF
//   block 1, 16K: video RAM 8000-BFFF
//   block 2,  4K: D000-DFFF RAM (Sinistar, Inferno, Mystic Marathon) | Joust 2 BG board RAM 2K
//   block 3,  2K: gen2 background tile RAM
//   block 4,  1K: CMOS (port B = NVRAM load / save, same address as the CPU side)
//   block 5,  1K: gen2 palette RAM even bytes | second sound board RAM 256 (Blaster, Sinistar cockpit)
//   block 6,  1K: gen2 palette RAM odd bytes
//   block 7, 256: sound board RAM
localparam RAM_BLOCKS = 8;
ram_pool_pkg::pram_i_t [6:0] m_pr_i;
ram_pool_pkg::pram_o_t [6:0] m_pr_o;
ram_pool_pkg::pram_i_t       snd1_pr_i, snd2_pr_i, bg_pr_i;
ram_pool_pkg::pram_o_t       snd1_pr_o, snd2_pr_o, bg_pr_o;
ram_pool_pkg::pram_i_t [RAM_BLOCKS-1:0] pool_i;
ram_pool_pkg::pram_o_t [RAM_BLOCKS-1:0] pool_o;

assign pool_i[0] = m_pr_i[0];
assign pool_i[1] = m_pr_i[1];
assign pool_i[2] = joust2 ? bg_pr_i : m_pr_i[2];
assign pool_i[3] = m_pr_i[3];
assign pool_i[4] = m_pr_i[4];
assign pool_i[5] = (blaster | cockpit) ? snd2_pr_i : m_pr_i[5];
assign pool_i[6] = m_pr_i[6];
assign pool_i[7] = snd1_pr_i;
assign m_pr_o    = pool_o[6:0];
assign bg_pr_o   = pool_o[2];
assign snd2_pr_o = pool_o[5];
assign snd1_pr_o = pool_o[7];

genvar rp;
generate
    for (rp = 0; rp < RAM_BLOCKS; rp++) begin : rpool
        localparam int AW = (rp == 0) ? 15 : (rp == 1) ? 14 : (rp == 2) ? 12 : (rp == 3) ? 11 : (rp == 7) ? 8 : 10;
        dpram_dc #(.widthad_a(AW)) ram
        (
            .clock_a(clk), .address_a(pool_i[rp].a_addr[AW-1:0]), .data_a(pool_i[rp].a_d), .wren_a(pool_i[rp].a_we),
            .q_a(pool_o[rp].a_q),
            .clock_b(clk), .address_b(pool_i[rp].b_addr[AW-1:0]), .data_b(pool_i[rp].b_d), .wren_b(pool_i[rp].b_we),
            .q_b(pool_o[rp].b_q)
        );
    end
endgenerate

/////////////////////////////  CPU / video board  /////////////////////////////

logic [7:0] snd_cmd, snd_cmd_r, s2_bus, s2_pa_o, s2_pa_oe;
logic       s2_ca2, s2_cb2, bg_strobe;
wire        gen2 = (variant >= 8'd12 && variant <= 8'd14) || joust2;

williams1_main main_b
(
    .clk(clk), .reset(reset), .pause(pause), .variant(variant), .no_wd_flag(no_wd),
    .cpu_e(cpu_e), .cpu_q(cpu_q), .cpu_fe(cpu_fe), .cpu_rst(cpu_rst), .irq_n(irq_n), .firq_n(firq_n),
    .cpu_di(cpu_di), .cpu_a(cpu_a), .cpu_do(cpu_do), .cpu_rw(cpu_rw),
    .rom_a(rom_a), .rom_d(rom_d), .pc(pc), .tile_a(tile_a), .tile_d(pool_qa), .bg_strobe(bg_strobe),
    .nv_addr(nv_addr), .nv_din(nv_din), .nv_we(nv_we), .nv_dout(nv_dout),
    .in0(in0), .in1(in1), .in2(in2), .in3(in3), .in4(in4), .gun_x(gun_x), .gun_y(gun_y), .an(an), .s49(s49),
    .snd_cmd(snd_cmd), .snd_cmd_r(snd_cmd_r),
    .williams_sc_0_i(williams_sc_0_i), .williams_sc_0_o(williams_sc_0_o),
    .s2_bus(s2_bus), .s2_pa_o(s2_pa_o), .s2_pa_oe(s2_pa_oe), .s2_ca2(s2_ca2), .s2_cb2(s2_cb2),
    .crt_flip(crt_flip), .h_adj(h_adj), .v_adj(v_adj),
    .pia_i(m_pia_i), .pia_o(m_pia_o),
    .pr_i(m_pr_i), .pr_o(m_pr_o),
    .ce_pix(ce_pix),
    .video_r(video_r), .video_g(video_g), .video_b(video_b),
    .video_hs(video_hs), .video_vs(video_vs), .video_hblank(video_hblank), .video_vblank(video_vblank)
);

/////////////////////////////  Sound board  /////////////////////////////

logic signed [15:0] snd_l, snd_r, bg_out, cvsd;
logic        snd_cb2, bg_cb2, bg_cvsd_clk, bg_cvsd_digit;

williams_sndbd snd_b
(
    .clk(clk), .reset(reset), .pause(pause),
    .cmd(snd_cmd), .speech(variant == 8'd6 || variant == 8'd9 || cockpit), .xtal312(snd312),
    .gen2(gen2), .bus_i(s2_bus), .bus_pins(variant == 8'd12), .bus_o(s2_pa_o), .bus_oe(s2_pa_oe),
    .hs_in(s2_cb2), .hs_out(s2_ca2), .cb1_in(joust2 & bg_cb2), .cb2_out(snd_cb2),
    .ext_cvsd(joust2), .ext_clk(bg_cvsd_clk), .ext_digit(bg_cvsd_digit), .cvsd_out(cvsd),
    .rom_a(snd1_a), .rom_d(snd1_d),
    .m6800_i(m6800_0_i), .m6800_o(m6800_0_o), .pia_i(snd1_pia_i), .pia_o(snd1_pia_o), .hc_i(hc55516_0_i), .hc_o(hc55516_0_o), .pr_i(snd1_pr_i), .pr_o(snd1_pr_o),
    .audio(snd_l)
);

williams_sndbd snd_b2
(
    .clk(clk), .reset(reset | ~(blaster | cockpit)), .pause(pause),
    .cmd(cockpit ? snd_cmd : snd_cmd_r), .speech(1'b0), .xtal312(1'b0),
    .gen2(1'b0), .bus_i(8'hFF), .bus_pins(1'b0), .bus_o(), .bus_oe(), .hs_in(1'b1), .hs_out(),
    .cb1_in(1'b0), .cb2_out(), .ext_cvsd(1'b0), .ext_clk(1'b0), .ext_digit(1'b0), .cvsd_out(),
    .rom_a(snd2_a), .rom_d(snd2_d),
    .m6800_i(m6800_1_i), .m6800_o(m6800_1_o), .pia_i(snd2_pia_i), .pia_o(snd2_pia_o), .hc_i(snd2_hc_i), .hc_o(snd2_hc_o), .pr_i(snd2_pr_i), .pr_o(snd2_pr_o),
    .audio(snd_r)
);

williams_bg bg_b
(
    .clk(clk), .reset(reset | ~joust2), .pause(pause),
    .data(s2_bus), .strobe(bg_strobe), .resetq(snd_cb2), .cb2(bg_cb2),
    .rom_sel(bg_sel), .rom_a(bg_a), .rom_d(snd2_d),
    .cvsd_clk(bg_cvsd_clk), .cvsd_digit(bg_cvsd_digit),
    .audio(bg_out),
    .m6809_i(m6809_1_i), .m6809_o(m6809_1_o), .pia_i(bg_pia_i), .pia_o(bg_pia_o), .ym2151_i(ym2151_0_i), .ym2151_o(ym2151_0_o), .pr_i(bg_pr_i), .pr_o(bg_pr_o)
);

wire signed [17:0] j2_mix = $signed({{2{snd_l[15]}}, snd_l}) + $signed({{2{bg_out[15]}}, bg_out}) +
                            $signed({{2{cvsd[15]}}, cvsd}) - ($signed({{2{cvsd[15]}}, cvsd}) >>> 4);
wire signed [15:0] j2_sat = (j2_mix > 18'sd32767) ? 16'sd32767 : (j2_mix < -18'sd32768) ? -16'sd32768 : j2_mix[15:0];

assign audio   = joust2 ? j2_sat : snd_l;
assign audio_r = (blaster | cockpit) ? snd_r : audio;

assign cpu_wa = cpu_a;
assign cpu_wd = cpu_do;
assign cpu_we = cpu_fe & ~cpu_rw & ~cpu_rst;

endmodule
