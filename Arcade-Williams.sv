//============================================================================
//
//  Williams 6809 raster arcade hardware for MiSTer
//  Copyright (C) 2026 Rodimus
//
//  Top level carried over from the Rodimus Exidy core (Pac-Man core lineage, MikeJ / Sorgelig)
//
//  Permission is hereby granted, free of charge, to any person obtaining a
//  copy of this software and associated documentation files (the "Software"),
//  to deal in the Software without restriction, including without limitation
//  the rights to use, copy, modify, merge, publish, distribute, sublicense,
//  and/or sell copies of the Software, and to permit persons to whom the
//  Software is furnished to do so, subject to the following conditions:
//
//  The above copyright notice and this permission notice shall be included in
//  all copies or substantial portions of the Software.
//
//  THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
//  IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
//  FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
//  AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
//  LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING
//  FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER
//  DEALINGS IN THE SOFTWARE.
//
//============================================================================

module emu
(
    `include "sys/emu_ports.vh"
);

wire        CLK_SYS;
wire        locked;
wire [127:0] status;
wire  [1:0] buttons;
wire        forced_scandoubler;
wire [10:0] ps2_key;
wire [24:0] ps2_mouse;
wire        ioctl_download;
wire        ioctl_upload;
wire        ioctl_upload_req;
wire  [7:0] ioctl_din;
wire        ioctl_wr;
wire  [7:0] ioctl_index;
wire [24:0] ioctl_addr;
wire  [7:0] ioctl_dout;
wire [31:0] joystick_0, joystick_1;
wire [15:0] joy_a0;
wire [15:0] joy_r0, joy_r1;
wire [15:0] joy_a1;
wire [21:0] gamma_bus;
wire        direct_video;
wire        video_rotated;
wire        pause_cpu;
wire        hblank, vblank;

assign ADC_BUS  = 'Z;
assign USER_OUT = '1;
assign {UART_RTS, UART_TXD, UART_DTR} = 0;
assign {SD_SCK, SD_MOSI, SD_CS} = 'Z;
assign {SDRAM_DQ, SDRAM_A, SDRAM_BA, SDRAM_CLK, SDRAM_CKE, SDRAM_DQML, SDRAM_DQMH, SDRAM_nWE, SDRAM_nCAS, SDRAM_nRAS, SDRAM_nCS} = 'Z;

assign VGA_F1 = 0;
assign VGA_SCALER = 0;
assign VGA_DISABLE = 0;
assign FB_FORCE_BLANK = 0;
assign HDMI_FREEZE = 0;
assign HDMI_BLACKOUT = 0;
assign HDMI_BOB_DEINT = 0;

wire signed [15:0] audio, audio_r;
assign AUDIO_L = pause_cpu ? 16'd0 : audio;
assign AUDIO_R = pause_cpu ? 16'd0 : audio_r;
assign AUDIO_S = 1;
assign AUDIO_MIX = 0;

assign LED_DISK  = 0;
assign LED_POWER = 0;
assign LED_USER  = ioctl_download;
assign BUTTONS = 0;

reg [7:0] game_var    = 8'd0;
reg [295:0] rom_map   = {296{1'b1}};
reg [7:0] game_flags  = 8'h00;
reg [5:0] in_map[64];
reg [7:0] port_idle[8] = '{8'h00,8'h00,8'h00,8'h00,8'h00,8'h00,8'h00,8'h00};
reg [7:0] port_dip[8]  = '{8'h80,8'h80,8'h80,8'h80,8'h80,8'h80,8'h80,8'h80};
wire [7:0] map_idx8  = ioctl_addr[7:0] - 8'd20;
wire [7:0] perm_idx8 = ioctl_addr[7:0] - 8'd84;
wire [5:0] map_idx   = map_idx8[5:0];
wire [5:0] perm_idx  = perm_idx8[5:0];
wire [2:0] idle_idx  = ioctl_addr[2:0] - 3'd4;
wire [2:0] dip_idx   = ioctl_addr[2:0] - 3'd4;
reg  [2:0] dip_bit[64];
initial for (int i = 0; i < 64; i++) dip_bit[i] = i % 8;
initial for (int i = 0; i < 64; i++) in_map[i] = 6'd0;
/* verilator lint_off UNUSED */
reg  [7:0] upd_flags = 8'h00;
reg [15:0] upd_addr  = 16'h0000;
reg  [7:0] upd_bit   = 8'h00;
/* verilator lint_on UNUSED */

always @(posedge CLK_SYS) begin
    if (ioctl_wr && ioctl_index == 8'd1) begin
        if (ioctl_addr >= 25'd84 && ioctl_addr < 25'd148) dip_bit[perm_idx] <= ioctl_dout[2:0];
        if (ioctl_addr == 25'd0) game_var   <= ioctl_dout;
        if (ioctl_addr == 25'd1) game_flags <= ioctl_dout;
        if (ioctl_addr >= 25'd4  && ioctl_addr < 25'd12) port_idle[idle_idx] <= ioctl_dout;
        if (ioctl_addr >= 25'd12 && ioctl_addr < 25'd20) port_dip[dip_idx]   <= ioctl_dout;
        if (ioctl_addr >= 25'd20 && ioctl_addr < 25'd84) in_map[map_idx] <= ioctl_dout[5:0];
        if (ioctl_addr >= 25'd148 && ioctl_addr < 25'd185) rom_map[(ioctl_addr[7:0] - 8'd148) * 8 +: 8] <= ioctl_dout;
        if (ioctl_addr == 25'd0)   begin upd_flags <= 8'h00; upd_addr <= 16'h0000; upd_bit <= 8'h00; end
        if (ioctl_addr == 25'd185) upd_flags      <= ioctl_dout;
        if (ioctl_addr == 25'd186) upd_addr[7:0]  <= ioctl_dout;
        if (ioctl_addr == 25'd187) upd_addr[15:8] <= ioctl_dout;
        if (ioctl_addr == 25'd188) upd_bit        <= ioctl_dout;
    end
end

wire game_vert = game_flags[4];
wire tb_game   = (game_var == 8'd15);              // Speed Ball: the only trackball set
wire vert_view = game_vert & ~status[12];

wire [1:0] ar = status[9:8];

assign VIDEO_ARX = (!ar) ? (vert_view ? 12'd3 : 12'd4) : (ar - 1'd1);
assign VIDEO_ARY = (!ar) ? (vert_view ? 12'd4 : 12'd3) : 12'd0;

`include "build_id.v"
localparam CONF_STR = {
	"WILLIAMS;;",
	"P1,Video Options;",
	"P1O89,Aspect Ratio,Original,Full screen,[ARC1],[ARC2];",
	"P1OM,Flip Screen,Off,On;",
	"P1O[40:37],H Position (CRT),0,+1,+2,+3,+4,+5,+6,+7,-8,-7,-6,-5,-4,-3,-2,-1;",
	"P1O[44:41],V Position (CRT),0,+1,+2,+3,+4,+5,+6,+7,-8,-7,-6,-5,-4,-3,-2,-1;",
	"P1OGI,Scandoubler Fx,None,HQ2x,CRT 25%,CRT 50%,CRT 75%;",
	"-;",
	"H3P5,Game Options;",
	"H1P5O[29:28],Controls,Standard,Mode 1,Mode 2;",
	"H2P5O[48:45],Trackball Speed,1.0x,0.75x,0.5x,0.25x,0.125x,1.25x,1.5x,2.0x,2.5x,3.0x,3.5x,4.0x,5.0x,6.0x,7.0x,8.0x;",
	"P3,Pause Options;",
	"P3OJ,Pause when OSD is open,On,Off;",
	"P3OK,Dim video after 10s,On,Off;",
	"-;",
	"OR,Autosave NVRAM,On,Off;",
	"-;",
	"DIP;",
	"-;",
	"R0,Reset;",
	"J1,Button 1,Button 2,Button 3,Button 4,Coin,Start 1P,Start 2P,Pause,Button 5,Button 6,Advance,Auto Up,HS Reset;",
	"jn,A,B,X,Y,Select,Start,R,L;",
	"V,v",`BUILD_DATE
};

hps_io #(.CONF_STR(CONF_STR)) hps_io
(
	.clk_sys(CLK_SYS),
	.HPS_BUS(HPS_BUS),
	.EXT_BUS(),
	.gamma_bus(gamma_bus),
	.direct_video(direct_video),
	.video_rotated(video_rotated),

	.forced_scandoubler(forced_scandoubler),

	.buttons(buttons),
	.status(status),
	.status_menumask({~(upd_flags[0] | tb_game), ~tb_game, ~upd_flags[0], direct_video}),   // H3 page, H2 Speed Ball, H1 Controls

	.ioctl_download(ioctl_download),
	.ioctl_upload(ioctl_upload),
	.ioctl_upload_req(ioctl_upload_req),
	.ioctl_din(ioctl_din),
	.ioctl_wr(ioctl_wr),
	.ioctl_addr(ioctl_addr),
	.ioctl_dout(ioctl_dout),
	.ioctl_index(ioctl_index),
	.ioctl_wait(1'b0),

	.joystick_0(joystick_0),
	.joystick_l_analog_0(joy_a0),
	.joystick_l_analog_1(joy_a1),
	.joystick_r_analog_0(joy_r0),
	.joystick_r_analog_1(joy_r1),
	.joystick_1(joystick_1),
	.ps2_key(ps2_key),
	.ps2_mouse(ps2_mouse)
);

pll pll
(
	.refclk(CLK_50M),
	.rst(0),
	.outclk_0(CLK_SYS),
	.reconfig_to_pll(reconfig_to_pll),
	.reconfig_from_pll(reconfig_from_pll),
	.locked(locked)
);

wire [63:0] reconfig_to_pll;
wire [63:0] reconfig_from_pll;
wire        cfg_waitrequest;

pll_cfg pll_cfg
(
	.mgmt_clk(CLK_50M),
	.mgmt_reset(0),
	.mgmt_waitrequest(cfg_waitrequest),
	.mgmt_read(0),
	.mgmt_readdata(),
	.mgmt_write(0),
	.mgmt_address(0),
	.mgmt_writedata(0),
	.reconfig_to_pll(reconfig_to_pll),
	.reconfig_from_pll(reconfig_from_pll)
);

wire reset = RESET | status[0] | buttons[1] | ioctl_download | ~locked;

// /* verilator lint_off UNUSED */
// /* verilator lint_on UNUSED */
/* verilator lint_off UNUSED */
wire [12:0] kb;
/* verilator lint_on UNUSED */
wire  [2:0] kbx;
ctl_keyboard #(.NX(4), .NXO(3), .XKEYS({24'h10_3E_02, 24'h20_45_01, 24'h10_06_00, 24'h10_46_00}), .XINIT(3'b010)) u_kb
(
	.clk(CLK_SYS), .ps2_key(ps2_key), .pause(pause_cpu), .kb(kb), .kbx(kbx)
);
wire [2:0] door_pad = joystick_0[16:14] | joystick_1[16:14];
reg        door_up_d = 0, pad_up_tgl = 0;
always @(posedge CLK_SYS) begin
	door_up_d <= door_pad[1];
	if (door_pad[1] & ~door_up_d & ~pause_cpu) pad_up_tgl <= ~pad_up_tgl;
end
wire auto_up = kbx[1] ^ pad_up_tgl, kb_hsreset = kbx[2] | door_pad[2];
wire kb_pause = kb[12];

wire [3:0] dir1_raw = {joystick_0[3] | kb[0], joystick_0[2] | kb[1], joystick_0[1] | kb[2], joystick_0[0] | kb[3]};
wire [3:0] dir2_raw = joystick_1[3:0];
wire [3:0] dir1, dir2;

ctl_joy4way u_j4w1(.clk(CLK_SYS), .en(game_flags[0]), .in(dir1_raw), .out(dir1));
ctl_joy4way u_j4w2(.clk(CLK_SYS), .en(game_flags[0]), .in(dir2_raw), .out(dir2));

wire upd_pause;
wire m_pause = joystick_0[11] | kb_pause | upd_pause;

wire [3:0] rs0, rs1;
ctl_stick_dirs #(.MODE(0), .THRESH(7'd40)) u_rs0(.stick(joy_r0), .dir(rs0));
ctl_stick_dirs #(.MODE(0), .THRESH(7'd40)) u_rs1(.stick(joy_r1), .dir(rs1));
wire [3:0] fire1 = joystick_0[7:4] | {rs0[0], rs0[1], rs0[2], rs0[3]};
wire [3:0] fire2 = joystick_1[7:4] | {rs1[0], rs1[1], rs1[2], rs1[3]};

/* verilator lint_off UNUSED */
wire [35:0] ids;
/* verilator lint_on UNUSED */
ctl_ids u_ids
(
	.joy0(joystick_0[15:0]), .joy1(joystick_1[15:0]), .kb({kb[12:11], kbx[0] | door_pad[0], kb[9:0]}), .dir1(dir1), .dir2(dir2),
	.coin1(joystick_0[8] | kb[8]), .coin2(joystick_1[8] | kb[9]), .coin3(1'b0), .ctl(ids)
);
wire [63:0] ctl_raw =
{
	16'd0,
	kb_hsreset,
	auto_up,
	6'd0,
	joystick_1[5] | joystick_1[9] | joystick_1[10] | kb[7],
	joystick_0[5] | joystick_0[9] | kb[6],
	dir1[3] | dir1[2], dir1[1] | dir1[0],
	ids[35:32],
	fire2,
	fire1,
	ids[23:0]
};

wire [63:0] ctl;
wire [15:0] cpu_wa;
wire  [7:0] cpu_wd;
wire        cpu_we;
williams_updctl u_updctl
(
	.clk(CLK_SYS), .reset(reset), .pause(pause_cpu), .en((status[29:28] != 2'd0) & upd_flags[0]), .mode1(status[29:28] == 2'd1),
	.swap56(upd_flags[1]),
	.face_addr(upd_addr), .face_bit(upd_bit[2:0]), .face_pol(upd_bit[7]),
	.wa(cpu_wa), .wd(cpu_wd), .we(cpu_we), .vblank(vblank),
	.ctl_in(ctl_raw), .ctl_out(ctl), .pause_btn(upd_pause)
);

wire       ms_ev;
wire [9:0] ms_dx, ms_dy;
/* verilator lint_off UNUSED */
wire [2:0] ms_btn;
wire [1:0] track_dir0, track_dir1;
/* verilator lint_on UNUSED */
wire [7:0] track_x0, track_y0, track_x1, track_y1;
wire       tb_tick;
ctl_mouse u_ms(.clk(CLK_SYS), .ps2_mouse(ps2_mouse), .ev(ms_ev), .dx(ms_dx), .dy(ms_dy), .btn(ms_btn));
ctl_tick #(.MODE(1), .DW(14)) u_tbt(.clk(CLK_SYS), .pause(pause_cpu), .vblank(1'b0), .period(14'd16383), .tick(tb_tick));
ctl_trackball #(.CW(16), .OUT_W(8), .MOUSE_SH(7), .STICK_RSH(0), .DPAD_STEP(64), .DZ(24), .LIVE_ANY(1)) u_tb0
(
	.clk(CLK_SYS), .reset(1'b0), .pause(pause_cpu), .rev(2'b10), .unit_sh(2'd0), .base_sh(4'd8), .speed(2'd0), .osd_sens(status[47:45]), .sens_fast(status[48]),
	.mouse_ev(ms_ev), .mouse_dx(ms_dx), .mouse_dy(ms_dy), .spinner(9'd0), .quad_ce(2'b00), .quad_dir(2'b00),
	.tick(tb_tick), .stick_en(1'b1), .stick(joy_a0), .dpad(dir1), .x(track_x0), .y(track_y0), .dir(track_dir0)
);
ctl_trackball #(.CW(16), .OUT_W(8), .MOUSE_SH(7), .STICK_RSH(0), .DPAD_STEP(64), .DZ(24), .LIVE_ANY(1)) u_tb1
(
	.clk(CLK_SYS), .reset(1'b0), .pause(pause_cpu), .rev(2'b10), .unit_sh(2'd0), .base_sh(4'd8), .speed(2'd0), .osd_sens(status[47:45]), .sens_fast(status[48]),
	.mouse_ev(1'b0), .mouse_dx(10'd0), .mouse_dy(10'd0), .spinner(9'd0), .quad_ce(2'b00), .quad_dir(2'b00),
	.tick(tb_tick), .stick_en(1'b1), .stick(joy_a1), .dpad(dir2), .x(track_x1), .y(track_y1), .dir(track_dir1)
);

wire signed [7:0] ax = joy_a0[7:0], ay = joy_a0[15:8];
wire       a_on  = (ax  > 8'sd24) || (ax  < -8'sd24) || (ay  > 8'sd24) || (ay  < -8'sd24);

function [3:0] way49(input [2:0] p);
	case (p) 3'd0: way49 = 4'h0; 3'd1: way49 = 4'h4; 3'd2: way49 = 4'h6; 3'd3: way49 = 4'h7;
	         3'd4: way49 = 4'hB; 3'd5: way49 = 4'h9; default: way49 = 4'h8; endcase
endfunction
wire [10:0] px7 = ({3'd0, ~ax[7], ax[6:0]}) * 11'd7, py7 = ({3'd0, ~ay[7], ay[6:0]}) * 11'd7;
wire  [8:0] s49 = {a_on, way49(px7[10:8]), way49(3'd6 - py7[10:8])};

reg  [5:0] gun_x = 6'd32, gun_y = 6'd32;
reg [18:0] gun_div = 19'd0;
always @(posedge CLK_SYS) begin
	gun_div <= gun_div + 1'd1;
	if (a_on) begin
		gun_x <= {~ax[7], ax[6:2]};
		gun_y <= {~ay[7], ay[6:2]};
	end
	else if (!gun_div) begin
		if (dir1[1] && gun_x != 6'd0)  gun_x <= gun_x - 1'd1;
		if (dir1[0] && gun_x != 6'd63) gun_x <= gun_x + 1'd1;
		if (dir1[3] && gun_y != 6'd0)  gun_y <= gun_y - 1'd1;
		if (dir1[2] && gun_y != 6'd63) gun_y <= gun_y + 1'd1;
	end
end

reg [7:0] dip_sw[8] = '{8'hFF,8'hFF,8'hFF,8'hFF,8'h00,8'h00,8'h00,8'h00};
always @(posedge CLK_SYS) begin
	if (ioctl_wr && (ioctl_index == 8'd254) && !ioctl_addr[24:3])
		dip_sw[ioctl_addr[2:0]] <= ioctl_dout;
end

wire  [7:0] in_port[8];
wire [63:0] pm_idle, pm_sel, pm_dips, pm_ports;
wire [511:0] pm_map;
wire [191:0] pm_dbit;
// genvars at module scope: Quartus 17 rejects `for (genvar ...)` (error 10170)
genvar pm_p, pm_b;
generate
	for (pm_p = 0; pm_p < 8; pm_p = pm_p + 1) begin : g_pm
		assign pm_idle[pm_p*8 +: 8] = port_idle[pm_p];
		assign pm_sel[pm_p*8 +: 8]  = port_dip[pm_p];
		assign pm_dips[pm_p*8 +: 8] = dip_sw[pm_p];
		assign in_port[pm_p]        = pm_ports[pm_p*8 +: 8];
		for (pm_b = 0; pm_b < 8; pm_b = pm_b + 1) begin : g_b
			assign pm_map[(pm_p*8 + pm_b)*8 +: 8]  = {2'b00, in_map[pm_p*8 + pm_b]};
			assign pm_dbit[(pm_p*8 + pm_b)*3 +: 3] = dip_bit[pm_p*8 + pm_b];
		end
	end
endgenerate
ctl_port_map #(.NP(8), .IDW(6), .BASE_MODE(2)) u_pm
(
	.clk(CLK_SYS), .idle(pm_idle), .in_map(pm_map), .dips(32'd0), .port_sel(pm_sel), .dip_bytes(pm_dips),
	.dip_bit(pm_dbit), .ctl(ctl), .ovr_mask(64'd0), .ovr_val(64'd0), .ports(pm_ports)
);

wire [23:0] rgb_out;
pause #(8,8,8,48) pause
(
	.*,
	.clk_sys(CLK_SYS),
	.user_button(m_pause),
	.pause_request(1'b0),
	.options(~status[20:19])
);

wire hs, vs;
wire [7:0] r, g, b;
wire ce_pix;

wire rotate_ccw = ~game_flags[7];
wire no_rotate  = ~game_vert | status[12] | direct_video;
wire flip       = 1'b0;
screen_rotate screen_rotate(.*);

arcade_video #(320,24) arcade_video
(
	.*,

	.clk_video(CLK_SYS),

	.RGB_in(rgb_out),
	.HBlank(hblank),
	.VBlank(vblank),
	.HSync(hs),
	.VSync(vs),

	.fx(status[18:16])
);

williams_dispatcher board
(
	.clk(CLK_SYS),
	.reset(reset),
	.pause(pause_cpu),
	.variant(game_var),
	.no_wd(game_flags[5]),
	.swap07(game_flags[6]),
	.snd312(game_flags[1]),
	.ce_pix(ce_pix),

	.in0(in_port[0]),
	.in1(in_port[1]),
	.in2(in_port[2]),
	.in3(in_port[3]),
	.in4(in_port[4]),
	.gun_x(gun_x),
	.gun_y(gun_y),
	.an({track_x1, track_y1, track_x0, track_y0}),
	.s49(s49),

	.ioctl_addr(ioctl_addr),
	.ioctl_dout(ioctl_dout),
	.ioctl_wr0(ioctl_wr & (ioctl_index == 8'd0)),
	.rom_map(rom_map),

	.nv_addr(ioctl_addr[9:0]),
	.nv_din(ioctl_dout),
	.nv_we(ioctl_download & ioctl_wr & (ioctl_index == 8'd4)),
	.nv_dout(ioctl_din),

	.crt_flip(status[22]),
	.h_adj(status[40:37]),
	.v_adj(status[44:41]),

	.video_r(r),
	.video_g(g),
	.video_b(b),
	.video_hs(hs),
	.video_vs(vs),
	.video_hblank(hblank),
	.video_vblank(vblank),

	.audio(audio),
	.audio_r(audio_r),
	.cpu_wa(cpu_wa),
	.cpu_wd(cpu_wd),
	.cpu_we(cpu_we)
);

assign ioctl_upload_req = ~status[27] & ~ioctl_download;

endmodule
