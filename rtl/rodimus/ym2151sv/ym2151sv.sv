// Copyright (C) 2026 Rodimus
// ym2151sv: Yamaha YM2151 (OPM) FM synthesizer, 8 channels x 4 operators, 8 algorithms, LFO (4 waveforms, AM / PM),
// noise, DT1 / DT2 detune, stereo outputs, timers A / B with IRQ and status register, CSM, busy flag, CT1 / CT2
// output pins. The YM2164 (OPP) is the same in MAME's model (ymfm ym2164 = ym2151; MAME's YM2164 device has no /IC
// pin: tie ic_n high).
// Based on MAME ymopm.cpp, ymfm_mame.h, ymfm_opm.cpp, ymfm_fm.ipp, ymfm_fm.h (Aaron Giles, BSD-3-Clause)
//
// One output sample per 64 chip clocks (ce). At each sample the 32 operators are computed one after another by one
// shared datapath (see README for the clock requirement and the timing contract). Data writes, /IC, timer A expiries
// with CSM and sample ticks go through one queue in arrival order, so a register write lands in the first sample
// computed after it. The bus side (address latch, busy flag, CT pins, timers, status, IRQ) runs at the pins, in real
// time. OPM parts in their own modules: ym2151sv_lfo (LFO + noise), ym2151sv_pg (phase step), ym2151sv_tables (DT1,
// phase table). The FM engine shared with our other Yamaha FM chips (Rodimus_Chips_MiSTer/fmsv): fmsv_rate / fmsv_eg
// (effective rates, key state + envelope), fmsv_op (operator output, sine + power ROM), fmsv_fp (YM3012 format).

module ym2151sv #(
    parameter int QLOG2 = 5                     // bus event queue depth = 2 ** QLOG2
) (
    input  logic               clk,
    input  logic               rst,             // power-on reset (synchronous, high)
    input  logic               ce,              // chip clock enable (phiM), one pulse per chip clock
    input  logic               cs_n,            // /CS
    input  logic               we_n,            // /WR
    input  logic               rd_n,            // /RD (no side effects: dout is live)
    input  logic               a0,              // A0: 0 = address, 1 = data (write) / status (read)
    input  logic         [7:0] din,             // D7-D0 in
    output logic         [7:0] dout,            // D7-D0 out: status (A0 = 1), 0xFF (A0 = 0)
    output logic               irq_n,           // /IRQ
    input  logic               ic_n,            // /IC: writes ignored while low; the rising edge resets the chip
    output logic signed [15:0] left,            // sound output 0 (MAME stream value, full scale 32768)
    output logic signed [15:0] right,           // sound output 1
    output logic               sample_ce,       // one clk when left / right change
    output logic               ct1,             // CT1 output pin (register 1B bit 6)
    output logic               ct2,             // CT2 output pin (register 1B bit 7)
    output logic               ovf              // sticky: a bus event was lost (queue full)
);

// ---------------------------------------------------------------------------------------------------------------
// constants
// ---------------------------------------------------------------------------------------------------------------
localparam int QN = 1 << QLOG2;
localparam logic [QLOG2:0] QFULL = {1'b1, {QLOG2{1'b0}}};   // QN as a count

localparam logic [3:0] S_IDLE = 4'd0;
localparam logic [3:0] S_G1   = 4'd1;
localparam logic [3:0] S_G2   = 4'd2;
localparam logic [3:0] S_A    = 4'd3;
localparam logic [3:0] S_B    = 4'd4;
localparam logic [3:0] S_C    = 4'd5;
localparam logic [3:0] S_D    = 4'd6;
localparam logic [3:0] S_E    = 4'd7;
localparam logic [3:0] S_FIN  = 4'd8;
localparam logic [3:0] S_CLR  = 4'd9;           // RAM clear sweep (rst, /IC): 32 clk
localparam logic [3:0] S_D2   = 4'd10;          // operator 4 output (after S_D)

localparam logic [1:0] EG_RL = 2'd3;            // ymfm EG_RELEASE (4)

// algorithm connections (ymfm s_algorithm_ops): {op2 input, op3 input (3), op4 input (3), op1 / op2 / op3 in sum}
// inputs: 0 = none, 1 = O1, 2 = O2, 3 = O3, 5 = O1 + O2, 6 = O1 + O3, 7 = O2 + O3
function automatic [9:0] alg_ops(input [2:0] a);
    case (a)
        3'd0:    alg_ops = {3'b000, 3'd3, 3'd2, 1'b1};
        3'd1:    alg_ops = {3'b000, 3'd3, 3'd5, 1'b0};
        3'd2:    alg_ops = {3'b000, 3'd6, 3'd2, 1'b0};
        3'd3:    alg_ops = {3'b000, 3'd7, 3'd0, 1'b1};
        3'd4:    alg_ops = {3'b010, 3'd3, 3'd0, 1'b1};
        3'd5:    alg_ops = {3'b110, 3'd1, 3'd1, 1'b1};
        3'd6:    alg_ops = {3'b110, 3'd0, 3'd0, 1'b1};
        default: alg_ops = {3'b111, 3'd0, 3'd0, 1'b0};
    endcase
endfunction

// ---------------------------------------------------------------------------------------------------------------
// bus capture: a write happens when the /CS + /WR strobe ends, with A0 / D from its last clk; it is accepted only
// while /IC is high (MAME ym2151_device: writes ignored while the reset line is low)
// ---------------------------------------------------------------------------------------------------------------
logic       stb, stb_q, a0_h, ic_q;
logic [7:0] d_h;
logic       ev_wr, ev_dw, ev_rs, ev_tk, ev_cx, push, pop, qacc;
logic [5:0] cecnt;
logic [7:0] addr;                                // address latch (MAME m_address)
(* ramstyle = "MLAB, no_rw_check" *) logic [19:0] qmem [0:QN-1];   // read at qr, written at qw: equal only when empty / full
logic [QLOG2-1:0] qw, qr;
logic [QLOG2:0]   qcnt;
logic [19:0] qhead;
logic [3:0]  st;
logic        rs_swept;                           // the RAM clear for the /IC at the queue head is done
logic [6:0]  bcnt;                               // busy: chip clocks left
logic [1:0]  ct;

assign stb   = ~cs_n & ~we_n;
assign ev_wr = stb_q & ~stb & ic_n;
assign ev_dw = ev_wr & a0_h;
assign ev_rs = ~ic_q & ic_n;
assign ev_tk = ce & (cecnt == 6'd63);
assign push  = ev_rs | ev_dw | ev_tk | ev_cx;
assign pop   = (st == S_IDLE) && (qcnt != 0) && !(qhead[19] && !rs_swept);
assign qacc  = push && ((qcnt != QFULL) || pop);
assign qhead = qmem[qr];

always_ff @(posedge clk) begin
    if (rst) begin
        stb_q <= 1'b0;
        ic_q  <= 1'b1;
        a0_h  <= 1'b0;
        d_h   <= 8'd0;
        cecnt <= 6'd0;
        addr  <= 8'd0;
        qw    <= '0;
        qr    <= '0;
        qcnt  <= '0;
        ovf   <= 1'b0;
        bcnt  <= 7'd0;
        ct    <= 2'd0;
    end else begin
        stb_q <= stb;
        ic_q  <= ic_n;
        if (stb) begin
            a0_h <= a0;
            d_h  <= din;
        end
        if (ev_wr && !a0_h)
            addr <= d_h;
        if (ev_dw && addr == 8'h1b)
            ct <= d_h[7:6];
        // busy for 32 * prescale 2 = 64 chip clocks from the data write
        if (ev_dw)
            bcnt <= ce ? 7'd63 : 7'd64;
        else if (ce && bcnt != 7'd0)
            bcnt <= bcnt - 7'd1;
        if (ce)
            cecnt <= cecnt + 6'd1;
        if (qacc) begin
            qmem[qw] <= {ev_rs, ev_dw, ev_tk, ev_cx, addr, d_h};
            qw <= qw + 1'b1;
        end else if (push)
            ovf <= 1'b1;
        if (pop)
            qr <= qr + 1'b1;
        if (qacc && !pop)
            qcnt <= qcnt + 1'b1;
        else if (!qacc && pop)
            qcnt <= qcnt - 1'b1;
    end
end

assign ct1 = ct[0];
assign ct2 = ct[1];

// ---------------------------------------------------------------------------------------------------------------
// timers, status, IRQ (bus side, real time). Order inside one clk: /IC, the write, then the chip clock of that clk
// (a timer expires on its period's last ce; its effects are seen from the next clk on).
// ---------------------------------------------------------------------------------------------------------------
logic [7:0]  r10, r12, r14;                      // timer A high bits, timer B, mode (CSM, flag resets, enables, loads)
logic [1:0]  r11;                                // timer A low bits
logic        fa, fb, ra, rb;                     // timer flags (status bits 0 / 1), timers running
logic [16:0] ca;                                 // timer A: chip clocks left
logic [18:0] cb;                                 // timer B: chip clocks left
logic [3:0]  tclk;                               // samples so far, low 4 bits (MAME m_total_clocks & 15)
logic [7:0]  n_r10, n_r12, n_r14;
logic [1:0]  n_r11;
logic        n_fa, n_fb, n_ra, n_rb;
logic [16:0] n_ca;
logic [18:0] n_cb;
logic [7:0]  w10, w12;                           // timer values after this clk's /IC and write
logic [1:0]  w11;
logic [10:0] ta_p;                               // 1024 - timer A value
logic [12:0] tb_p, tb_pd;                        // 16 * (256 - timer B value), minus the free-running x16 phase
logic        busy;

always_comb begin
    w10 = ev_rs ? 8'd0 : r10;
    w11 = ev_rs ? 2'd0 : r11;
    w12 = ev_rs ? 8'd0 : r12;
    if (ev_dw && addr == 8'h10)
        w10 = d_h;
    if (ev_dw && addr == 8'h11)
        w11 = d_h[1:0];
    if (ev_dw && addr == 8'h12)
        w12 = d_h;
    ta_p  = 11'd1024 - {1'b0, w10, w11};
    tb_p  = {w12 == 8'd0, ~w12 + 8'd1, 4'd0};
    tb_pd = tb_p - {9'd0, tclk};
end

always_comb begin
    n_r10 = w10;
    n_r11 = w11;
    n_r12 = w12;
    n_r14 = r14;
    n_fa  = fa;
    n_fb  = fb;
    n_ra  = ra;
    n_rb  = rb;
    n_ca  = ca;
    n_cb  = cb;
    ev_cx = 1'b0;
    if (ev_rs) begin                             // reset: status 0, registers 0, mode write 0 (timers off)
        n_r14 = 8'd0;
        n_fa  = 1'b0;
        n_fb  = 1'b0;
        n_ra  = 1'b0;
        n_rb  = 1'b0;
    end
    if (ev_dw && addr == 8'h14) begin            // engine_mode_write
        n_r14 = d_h;
        if (d_h[5])
            n_fb = 1'b0;
        if (d_h[4])
            n_fa = 1'b0;
        if (!d_h[1])
            n_rb = 1'b0;
        else if (!n_rb) begin                    // timer B: 16 * (256 - value) - (samples & 15) samples
            n_rb = 1'b1;
            n_cb = {tb_pd, 6'd0};
        end
        if (!d_h[0])
            n_ra = 1'b0;
        else if (!n_ra) begin                    // timer A: 1024 - value samples
            n_ra = 1'b1;
            n_ca = {ta_p, 6'd0};
        end
    end
    if (ce) begin
        if (n_ra) begin
            if (n_ca == 17'd1) begin             // expiry: flag if enabled, CSM key on, re-arm from the expiry
                if (n_r14[2])
                    n_fa = 1'b1;
                ev_cx = n_r14[7];
                n_ca  = {ta_p, 6'd0};
            end else
                n_ca = n_ca - 17'd1;
        end
        if (n_rb) begin
            if (n_cb == 19'd1) begin
                if (n_r14[3])
                    n_fb = 1'b1;
                n_cb = {tb_p, 6'd0};
            end else
                n_cb = n_cb - 19'd1;
        end
    end
end

always_ff @(posedge clk) begin
    if (rst) begin
        r10  <= 8'd0;
        r11  <= 2'd0;
        r12  <= 8'd0;
        r14  <= 8'd0;
        fa   <= 1'b0;
        fb   <= 1'b0;
        ra   <= 1'b0;
        rb   <= 1'b0;
        ca   <= 17'd0;
        cb   <= 19'd0;
        tclk <= 4'd0;
    end else begin
        r10 <= n_r10;
        r11 <= n_r11;
        r12 <= n_r12;
        r14 <= n_r14;
        fa  <= n_fa;
        fb  <= n_fb;
        ra  <= n_ra;
        rb  <= n_rb;
        ca  <= n_ca;
        cb  <= n_cb;
        if (ev_tk)
            tclk <= tclk + 4'd1;
    end
end

assign busy  = (bcnt != 7'd0);
assign irq_n = ~(fa | fb);
assign dout  = a0 ? {busy, 5'b00000, fb, fa} : 8'hff;

// ---------------------------------------------------------------------------------------------------------------
// synthesizer state
// ---------------------------------------------------------------------------------------------------------------
// global registers (only the bits the synthesizer uses are kept)
logic        lfo_rst;                            // 01 bit 1
logic        nen;                                // 0F bit 7: noise on (channel 7 operator 4)
logic [4:0]  nfrq;                               // 0F bits 4:0
logic [7:0]  r18;                                // LFO rate
logic [6:0]  amd, pmd;                           // 19: AM depth (bit 7 = 0), PM depth (bit 7 = 1)
logic [1:0]  wv;                                 // 1B bits 1:0: LFO waveform
logic [31:0] kon;                                // key-on source per operator (register 08)

// globals
logic [15:0] egcnt;                              // envelope counter (bits 1:0 = sub-count 0..2)
logic        modified;                           // a register was written since the last prepare
logic [12:0] pcount;                             // samples since the last prepare
logic [7:0]  active;                             // channels that produce output
logic        prep;                               // this sample prepares (key changes, active mask)
logic        csm_pend;                           // CSM key-on source (all operators), cleared by a prepare
logic        cx_after;                           // a CSM timer A expiry queued right after this sample's tick
logic [2:0]  ch_cur;                             // channel being computed
logic [1:0]  k_cur;                              // operator of the channel in ymfm's order: offsets ch, +16, +8, +24

// register RAMs (M10K, one byte lane per register group, byte enables):
//   regc (by channel):  lane 0 = 20 RL / FB / CON, 1 = 28 KC, 2 = 30 KF (bits 7:2), 3 = 38 PMS (6:4) / AMS (1:0)
//   rega (by operator): lane 0 = 40 DT1 / MUL, 1 = 60 TL, 2 = 80 KS (7:6) / AR, 3 = A0 AMS-EN (7) / D1R
//   regb (by operator): lane 0 = C0 DT2 (7:6) / D2R, 1 = E0 D1L / RR
(* ramstyle = "M10K, no_rw_check" *) logic [3:0][7:0] regc [0:7];
(* ramstyle = "M10K, no_rw_check" *) logic [3:0][7:0] rega [0:31];
(* ramstyle = "M10K, no_rw_check" *) logic [1:0][7:0] regb [0:31];
logic [3:0][7:0] rc_q, ra_q, rc_wd, ra_wd;
logic [1:0][7:0] rb_q, rb_wd;
logic [3:0]  rc_be, ra_be;
logic [1:0]  rb_be;
logic [2:0]  rc_wa;
logic [4:0]  ra_wa;
logic [7:0]  q20, q38;
logic [6:0]  q28;
logic [5:0]  q30;
logic [6:0]  q40, q60, q80, qc0;
logic [5:0]  qa0;
logic [7:0]  qe0;
logic        bk_we;
logic [7:0]  bk_a;
logic [7:0]  bk_d;

// operator state RAM: phase (20) | attenuation (10) | envelope state (2) | key (1), indexed by operator
(* ramstyle = "MLAB, no_rw_check" *) logic [32:0] opmem [0:31];
logic [4:0]  op_ra, op_wa;
logic [32:0] op_rq, op_wd;
logic        op_we;

// channel RAM: feedback[1] (14) | feedback_in (14); feedback[0] is always the previous sample's feedback[1]
(* ramstyle = "MLAB, no_rw_check" *) logic [27:0] chmem [0:7];
logic [2:0]  ch_ra, ch_wa;
logic [27:0] ch_rq, ch_wd;
logic        ch_we;

// clear sweep: rst and /IC write every register / state RAM entry with its reset value, one address per clk
logic        clr, clr_ic;
logic [4:0]  ccnt;

assign bk_we = pop && qhead[18];
assign bk_a  = qhead[15:8];
assign bk_d  = qhead[7:0];

// register RAM write ports: the clear sweep (all lanes, reset values) or a queued data write (one lane)
always_comb begin
    rc_wa = clr ? ccnt[2:0] : bk_a[2:0];
    ra_wa = clr ? ccnt : bk_a[4:0];
    rc_wd = clr ? {8'd0, 8'd0, 8'd0, 8'hc0} : {{3'd0, bk_d[6:4], bk_d[1:0]}, {2'd0, bk_d[7:2]}, {1'b0, bk_d[6:0]}, bk_d};
    ra_wd = clr ? 32'd0 : {{2'd0, bk_d[7], bk_d[4:0]}, {1'b0, bk_d[7:6], bk_d[4:0]}, {1'b0, bk_d[6:0]}, {1'b0, bk_d[6:0]}};
    rb_wd = clr ? 16'd0 : {bk_d, {1'b0, bk_d[7:6], bk_d[4:0]}};
    rc_be = 4'd0;
    ra_be = 4'd0;
    rb_be = 2'd0;
    if (clr) begin
        rc_be = (ccnt[4:3] == 2'b00) ? 4'hf : 4'h0;
        ra_be = 4'hf;
        rb_be = 2'h3;
    end else if (bk_we) begin
        if (bk_a[7:5] == 3'd1)
            rc_be[bk_a[4:3]] = 1'b1;
        if (bk_a[7:5] >= 3'd2 && bk_a[7:5] <= 3'd5)
            ra_be[bk_a[6:5] ^ 2'b10] = 1'b1;          // 40 / 60 / 80 / A0 -> lanes 0-3
        if (bk_a[7:5] == 3'd6)
            rb_be[0] = 1'b1;
        if (bk_a[7:5] == 3'd7)
            rb_be[1] = 1'b1;
    end
end

always_ff @(posedge clk) begin
    if (rc_be[0]) regc[rc_wa][0] <= rc_wd[0];
    if (rc_be[1]) regc[rc_wa][1] <= rc_wd[1];
    if (rc_be[2]) regc[rc_wa][2] <= rc_wd[2];
    if (rc_be[3]) regc[rc_wa][3] <= rc_wd[3];
    rc_q <= regc[ch_ra];
end

always_ff @(posedge clk) begin
    if (ra_be[0]) rega[ra_wa][0] <= ra_wd[0];
    if (ra_be[1]) rega[ra_wa][1] <= ra_wd[1];
    if (ra_be[2]) rega[ra_wa][2] <= ra_wd[2];
    if (ra_be[3]) rega[ra_wa][3] <= ra_wd[3];
    ra_q <= rega[op_ra];
end

always_ff @(posedge clk) begin
    if (rb_be[0]) regb[ra_wa][0] <= rb_wd[0];
    if (rb_be[1]) regb[ra_wa][1] <= rb_wd[1];
    rb_q <= regb[op_ra];
end

always_ff @(posedge clk) begin
    if (op_we)
        opmem[op_wa] <= op_wd;
    op_rq <= opmem[op_ra];
    if (ch_we)
        chmem[ch_wa] <= ch_wd;
    ch_rq <= chmem[ch_ra];
end

always_comb begin
    q20 = rc_q[0];
    q28 = rc_q[1][6:0];
    q30 = rc_q[2][5:0];
    q38 = {rc_q[3][4:2], 3'b000, rc_q[3][1:0]};
    q40 = ra_q[0][6:0];
    q60 = ra_q[1][6:0];
    q80 = ra_q[2][6:0];
    qa0 = ra_q[3][5:0];
    qc0 = rb_q[0][6:0];
    qe0 = rb_q[1];
end

// ---------------------------------------------------------------------------------------------------------------
// sequencer indices and RAM addresses
// ---------------------------------------------------------------------------------------------------------------
logic [4:0]  opn, opn_nx;
logic [2:0]  ch_nx;
logic [1:0]  k_nx;

always_comb begin
    opn = {k_cur[0], k_cur[1], ch_cur};
    if (k_cur == 2'd3) begin
        ch_nx = ch_cur + 3'd1;
        k_nx  = 2'd0;
    end else begin
        ch_nx = ch_cur;
        k_nx  = k_cur + 2'd1;
    end
    opn_nx = {k_nx[0], k_nx[1], ch_nx};
    if (st == S_B || st == S_C || st == S_D || st == S_D2)
        op_ra = opn_nx;
    else if (st == S_E)
        op_ra = {2'b00, ch_cur + 3'd1};
    else
        op_ra = opn;
    ch_ra = (st == S_E) ? ch_cur + 3'd1 : ch_cur;
end

// ---------------------------------------------------------------------------------------------------------------
// LFO + noise
// ---------------------------------------------------------------------------------------------------------------
logic [7:0]  lfo_am;
logic signed [7:0] lfo_pm;
logic        nst;

ym2151sv_lfo u_lfo (
    .clk(clk), .rst(rst), .step(st == S_G1), .lat(st == S_G2), .lfo_rst(lfo_rst), .nfrq(nfrq), .rate(r18),
    .wave(wv), .amd(amd), .pmd(pmd), .am(lfo_am), .pm(lfo_pm), .nst(nst)
);

// ---------------------------------------------------------------------------------------------------------------
// operator: key state (S_A) + envelope (S_B), phase step (S_A -> S_B), output (S_C -> the next S_B, or S_D2)
// ---------------------------------------------------------------------------------------------------------------
logic [19:0] o_ph;
logic [9:0]  o_att;
logic [1:0]  o_st;
logic        o_key;
logic [9:0]  e_att;
logic [1:0]  e_st;
logic        e_key, e_phz, e_act, e_invn, e_dpn, e_phz2;
logic [19:0] pg_step;

always_comb begin
    o_ph  = op_rq[32:13];
    o_att = op_rq[12:3];
    o_st  = op_rq[2:1];
    o_key = op_rq[0];
end

// envelope rates (OPM: AR / D1R / D2R x 2, RR x 4 + 2, each + the key code >> (3 - KS))
logic [4:0]  ksr;
logic [5:0]  r_ar, r_dr, r_sr, r_rr;

assign ksr = q28[6:2] >> (q80[6:5] ^ 2'd3);

fmsv_rate u_rar (.raw({q80[4:0], 1'b0}), .ksr(ksr), .rate(r_ar));
fmsv_rate u_rdr (.raw({qa0[4:0], 1'b0}), .ksr(ksr), .rate(r_dr));
fmsv_rate u_rsr (.raw({qc0[4:0], 1'b0}), .ksr(ksr), .rate(r_sr));
fmsv_rate u_rrr (.raw({qe0[3:0], 2'b10}), .ksr(ksr), .rate(r_rr));

fmsv_eg #(.HELD(0)) u_eg (
    .clk(clk), .att(o_att), .st(o_st), .key(o_key), .inv(1'b0), .dp(1'b0), .prep(prep), .keyin(kon[opn] | csm_pend), .ar(r_ar), .dr(r_dr),
    .sr(r_sr), .rr(r_rr), .sl4(qe0[7:4]), .ssg(4'd0), .key_n(e_key), .phz(e_phz), .act(e_act), .egclk(egcnt[1:0] == 2'd0),
    .egc(egcnt[15:2]), .att_n(e_att), .st_n(e_st), .inv_n(e_invn), .dp_n(e_dpn), .phz2(e_phz2)
);

ym2151sv_pg u_pg (
    .clk(clk), .kc(q28), .kf(q30), .dt1(q40[6:4]), .dt2(qc0[6:5]), .mul(q40[3:0]), .pms(q38[7:5]), .pm(lfo_pm),
    .step(pg_step)
);

// working operator (registered in S_A; w_ph = the new phase from S_B on)
logic [19:0] w_ph, ph_n;
logic [9:0]  w_att;
logic [1:0]  w_st;
logic        w_key;
logic [6:0]  w_tl;
logic        w_amen;
logic        actacc;                             // OR of the channel's operators' active results (prepare)

// channel values
logic signed [13:0] f0n, f1n;                    // feedback[0], feedback[1] after this sample's shift
logic signed [13:0] o1, o2, o3, o4;              // operator outputs of the channel
logic [9:0]  alg;
logic [9:0]  amoff;
logic signed [14:0] fsum, s12, s13, s23;
logic [9:0]  mod10;
logic signed [13:0] ov;

always_comb begin
    f0n   = ch_rq[27:14];
    f1n   = ch_rq[13:0];
    alg   = alg_ops(q20[2:0]);
    case (q38[1:0])
        2'd1:    amoff = {2'b00, lfo_am};
        2'd2:    amoff = {1'b0, lfo_am, 1'b0};
        2'd3:    amoff = {lfo_am, 2'b00};
        default: amoff = 10'd0;
    endcase
    ph_n = w_ph + pg_step;
    fsum = {f0n[13], f0n} + {f1n[13], f1n};
    s12  = {o1[13], o1} + {o2[13], o2};
    s13  = {o1[13], o1} + {o3[13], o3};
    s23  = {o2[13], o2} + {o3[13], o3};
    mod10 = 10'd0;
    case (k_cur)
        2'd0: begin                              // operator 1: self-feedback (f0 + f1) >> (10 - FB)
            case (q20[5:3])
                3'd1:    mod10 = {{4{fsum[14]}}, fsum[14:9]};
                3'd2:    mod10 = {{3{fsum[14]}}, fsum[14:8]};
                3'd3:    mod10 = {{2{fsum[14]}}, fsum[14:7]};
                3'd4:    mod10 = {fsum[14], fsum[14:6]};
                3'd5:    mod10 = fsum[14:5];
                3'd6:    mod10 = fsum[13:4];
                3'd7:    mod10 = fsum[12:3];
                default: mod10 = 10'd0;
            endcase
        end
        2'd1:
            if (alg[0])
                mod10 = o1[10:1];
        2'd2:
            case (alg[3:1])
                3'd1:    mod10 = o1[10:1];
                3'd2:    mod10 = o2[10:1];
                3'd5:    mod10 = s12[10:1];
                default: mod10 = 10'd0;
            endcase
        default:
            case (alg[6:4])
                3'd1:    mod10 = o1[10:1];
                3'd3:    mod10 = o3[10:1];
                3'd6:    mod10 = s13[10:1];
                3'd7:    mod10 = s23[10:1];
                default: mod10 = 10'd0;
            endcase
    endcase
end

// operator output: index = phase + modulation, total level in attenuation units, AM when enabled
logic [9:0]  op_idx, op_tl, op_am;

assign op_idx = w_ph[19:10] + mod10;
assign op_tl  = {w_tl, 3'b000};
assign op_am  = w_amen ? amoff : 10'd0;

fmsv_op u_op (
    .clk(clk), .idx(op_idx), .ws(2'd0), .att(w_att), .inv(1'b0), .tl(op_tl), .am(op_am),
    .noise(nen && ch_cur == 3'd7 && k_cur == 2'd3), .nst(nst), .val(ov)
);

// channel sum (S_E): operator 4 plus the operators the algorithm sends to the output (never clips: 4 x 8168 < 32768)
logic signed [15:0] csum;
logic        chact;

always_comb begin
    csum = {{2{o4[13]}}, o4};
    if (alg[7])
        csum = csum + {{2{o1[13]}}, o1};
    if (alg[8])
        csum = csum + {{2{o2[13]}}, o2};
    if (alg[9])
        csum = csum + {{2{o3[13]}}, o3};
    chact = prep ? actacc : active[ch_cur];
end

// RAM write ports
always_comb begin
    clr   = (st == S_CLR);
    op_we = (st == S_C) || clr;
    op_wa = clr ? ccnt : opn;
    op_wd = clr ? {20'd0, 10'h3ff, EG_RL, 1'b0} : {w_ph, w_att, w_st, w_key};
    ch_we = (st == S_E) || (clr && ccnt[4:3] == 2'b00);
    ch_wa = clr ? ccnt[2:0] : ch_cur;
    ch_wd = clr ? 28'd0 : {f1n, chact ? o1 : f1n};
end

// output
logic signed [19:0] acc_l, acc_r;
logic signed [15:0] fp_l, fp_r;

fmsv_fp u_fpl (.x(acc_l), .y(fp_l));
fmsv_fp u_fpr (.x(acc_r), .y(fp_r));

// ---------------------------------------------------------------------------------------------------------------
// sequencer
// ---------------------------------------------------------------------------------------------------------------
always_ff @(posedge clk) begin
    sample_ce <= 1'b0;
    if (rst) begin
        st       <= S_CLR;
        ccnt     <= 5'd0;
        clr_ic   <= 1'b0;
        rs_swept <= 1'b0;
        lfo_rst  <= 1'b0;
        nen      <= 1'b0;
        nfrq     <= 5'd0;
        r18      <= 8'd0;
        amd      <= 7'd0;
        pmd      <= 7'd0;
        wv       <= 2'd0;
        kon      <= 32'd0;
        egcnt    <= 16'd0;
        modified <= 1'b1;
        pcount   <= 13'd0;
        active   <= 8'hff;
        prep     <= 1'b0;
        csm_pend <= 1'b0;
        cx_after <= 1'b0;
        ch_cur   <= 3'd0;
        k_cur    <= 2'd0;
        actacc   <= 1'b0;
        acc_l    <= 20'sd0;
        acc_r    <= 20'sd0;
        left     <= 16'sd0;
        right    <= 16'sd0;
    end else begin
        case (st)
            S_IDLE: begin
                if (qcnt != 0 && qhead[19] && !rs_swept) begin   // /IC at the head: clear the RAMs first
                    clr_ic <= 1'b1;
                    ccnt   <= 5'd0;
                    st     <= S_CLR;
                end
                if (pop)
                    rs_swept <= 1'b0;
                if (pop) begin
                    if (qhead[19]) begin                 // /IC: registers and voices reset
                        lfo_rst  <= 1'b0;
                        nen      <= 1'b0;
                        nfrq     <= 5'd0;
                        r18      <= 8'd0;
                        amd      <= 7'd0;
                        pmd      <= 7'd0;
                        wv       <= 2'd0;
                        kon      <= 32'd0;
                        csm_pend <= 1'b0;
                        modified <= 1'b1;
                    end
                    if (qhead[18]) begin                 // data write (address from the latch at the pins)
                        modified <= 1'b1;
                        if (bk_a == 8'h01)
                            lfo_rst <= bk_d[1];
                        if (bk_a == 8'h08) begin
                            kon[{2'b00, bk_d[2:0]}] <= bk_d[3];
                            kon[{2'b10, bk_d[2:0]}] <= bk_d[4];
                            kon[{2'b01, bk_d[2:0]}] <= bk_d[5];
                            kon[{2'b11, bk_d[2:0]}] <= bk_d[6];
                        end
                        if (bk_a == 8'h0f) begin
                            nen  <= bk_d[7];
                            nfrq <= bk_d[4:0];
                        end
                        if (bk_a == 8'h18)
                            r18 <= bk_d;
                        if (bk_a == 8'h19) begin
                            if (bk_d[7])
                                pmd <= bk_d[6:0];
                            else
                                amd <= bk_d[6:0];
                        end
                        if (bk_a == 8'h1b)
                            wv <= bk_d[1:0];
                    end
                    if (qhead[17]) begin                 // sample tick
                        cx_after <= qhead[16];
                        st       <= S_G1;
                    end else if (qhead[16]) begin        // CSM timer A expiry between samples
                        csm_pend <= 1'b1;
                        modified <= 1'b1;
                    end
                end
            end
            S_G1: begin                                  // clock(): prepare decision, envelope counter, LFO step
                if (modified || pcount >= 13'd4096) begin
                    prep   <= 1'b1;
                    pcount <= 13'd0;
                end else begin
                    prep   <= 1'b0;
                    pcount <= pcount + 13'd1;
                end
                modified <= 1'b0;
                egcnt    <= (egcnt[1:0] == 2'd2) ? egcnt + 16'd2 : egcnt + 16'd1;
                ch_cur   <= 3'd0;
                k_cur    <= 2'd0;
                actacc   <= 1'b0;
                acc_l    <= 20'sd0;
                acc_r    <= 20'sd0;
                st       <= S_G2;
            end
            S_G2:
                st <= S_A;
            S_A: begin                                   // key state, envelope; phase step table read; previous output
                w_ph   <= e_phz ? 20'd0 : o_ph;
                w_key  <= e_key;
                w_tl   <= q60;
                w_amen <= qa0[5];
                actacc <= actacc | e_act;
                st     <= S_B;
            end
            S_B: begin                                   // envelope step, phase step; previous operator's output
                case (k_cur)
                    2'd1:    o1 <= ov;
                    2'd2:    o2 <= ov;
                    2'd3:    o3 <= ov;
                    default: ;
                endcase
                w_att <= e_att;
                w_st  <= e_st;
                w_ph  <= ph_n;
                st    <= S_C;
            end
            S_C: begin                                   // state written back; operator output stage 1 (value next clk)
                if (k_cur == 2'd3)
                    st <= S_D;
                else begin
                    k_cur <= k_cur + 2'd1;
                    st    <= S_A;
                end
            end
            S_D:                                         // operator 4: power table read
                st <= S_D2;
            S_D2: begin                                  // operator 4 output
                o4 <= ov;
                st <= S_E;
            end
            S_E: begin                                   // channel output, feedback written back
                if (prep)
                    active[ch_cur] <= actacc;
                if (chact && q20[6])
                    acc_l <= acc_l + {{4{csum[15]}}, csum};
                if (chact && q20[7])
                    acc_r <= acc_r + {{4{csum[15]}}, csum};
                actacc <= 1'b0;
                ch_cur <= ch_cur + 3'd1;
                k_cur  <= 2'd0;
                st     <= (ch_cur == 3'd7) ? S_FIN : S_A;
            end
            S_FIN: begin
                left      <= fp_l;
                right     <= fp_r;
                sample_ce <= 1'b1;
                if (prep)
                    csm_pend <= 1'b0;
                if (cx_after) begin
                    csm_pend <= 1'b1;
                    modified <= 1'b1;
                end
                cx_after <= 1'b0;
                st       <= S_IDLE;
            end
            S_CLR: begin                                 // RAM clear sweep
                ccnt <= ccnt + 5'd1;
                if (ccnt == 5'd31) begin
                    rs_swept <= clr_ic;
                    clr_ic   <= 1'b0;
                    st       <= S_IDLE;
                end
            end
            default:
                st <= S_IDLE;
        endcase
    end
end

// bits computed but not needed
logic unused_bits;
assign unused_bits = ^{rd_n, e_invn, e_dpn, e_phz2, q38[4:2], rc_q[1][7], rc_q[2][7:6], rc_q[3][7:5], ra_q[0][7], ra_q[1][7], ra_q[2][7],
                       ra_q[3][7:6], rb_q[0][7], fsum[2:0], s12[14:11], s12[0], s13[14:11], s13[0], s23[14:11], s23[0]};

endmodule
