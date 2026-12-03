// Copyright (C) 2026 Rodimus
// ym2151sv_lfo: the YM2151 noise generator and LFO, one step per output sample (ymfm opm_registers::
// clock_noise_and_lfo). Noise: a 17-bit LFSR clocked twice per sample, its output latched at the noise frequency.
// LFO: a 4.4 floating-point rate added to a counter whose bits 29:22 index 256-step waveforms (sawtooth, square,
// triangle, noise); AM and PM are scaled by their 7-bit depths. The noise waveform is a 256 x 8 RAM written one
// entry ahead of the LFO index, so the value read holds for a whole LFO step (as ymfm does).
// None of this state is reset by /IC (MAME's reset() does not touch it); rst clears it.
// Based on MAME 3rdparty/ymfm/src/ymfm_opm.cpp (Aaron Giles, BSD-3-Clause)

module ym2151sv_lfo (
    input  logic              clk,
    input  logic              rst,              // power-on reset (MAME's constructor)
    input  logic              step,             // one clk per sample: noise + LFO counter step, waveform RAM access
    input  logic              lat,              // the clk after step: AM / PM outputs
    input  logic              lfo_rst,          // register 01 bit 1: LFO held at 0
    input  logic        [4:0] nfrq,             // register 0F bits 4:0 (noise frequency = value ^ 0x1F)
    input  logic        [7:0] rate,             // register 18
    input  logic        [1:0] wave,             // register 1B bits 1:0
    input  logic        [6:0] amd,              // AM depth (register 19, bit 7 = 0)
    input  logic        [6:0] pmd,              // PM depth (register 19, bit 7 = 1)
    output logic        [7:0] am,               // ymfm m_lfo_am
    output logic signed [7:0] pm,               // ymfm clock_noise_and_lfo() return value (raw PM)
    output logic              nst               // ymfm m_noise_state (bit 0 used)
);

logic [29:0] lc;                                 // ymfm m_lfo_counter (bits 31:30 never read)
logic [24:0] lfsr;                               // ymfm m_noise_lfsr (bits 24:0: history 7:0, LFSR 24:8)
logic [4:0]  ncnt;                               // ymfm m_noise_counter
logic        z0;                                 // noise waveform entry 0 written since rst
logic [7:0]  idx;                                // LFO index of this sample
logic [7:0]  nwq;

(* ramstyle = "no_rw_check" *) logic [7:0] nw [0:255];  // ymfm m_lfo_waveform[3] (AM byte == PM byte)

// noise: two LFSR steps; the counter compares its old value with the frequency
logic [4:0]  nf;
logic [24:0] s1, s2;
logic [4:0]  c1, c2;
logic        n1, n2;
logic [29:0] lc_n;
logic [29:0] radd;
logic [7:0]  idx_n, widx;

always_comb begin
    nf = nfrq ^ 5'h1f;
    s1 = {lfsr[23:0], lfsr[16] ^ lfsr[13] ^ 1'b1};
    if (ncnt >= nf) begin
        c1 = 5'd0;
        n1 = s1[17];
    end else begin
        c1 = ncnt + 5'd1;
        n1 = nst;
    end
    s2 = {s1[23:0], s1[16] ^ s1[13] ^ 1'b1};
    if (c1 >= nf) begin
        c2 = 5'd0;
        n2 = s2[17];
    end else begin
        c2 = c1 + 5'd1;
        n2 = n1;
    end
    radd = {25'd0, 1'b1, rate[3:0]} << rate[7:4];
    lc_n = lfo_rst ? 30'd0 : lc + radd;
    idx_n = lc_n[29:22];
    widx  = idx_n + 8'd1;
end

always_ff @(posedge clk) begin
    if (step)
        nw[widx] <= s2[24:17];
    nwq <= nw[idx_n];
end

// waveforms (the pictures in the application manual, as ymfm builds them)
logic [7:0]  am_r, pm_r, t2, wq;
logic [14:0] amp;
logic signed [15:0] pmp;
logic signed [15:0] pms;

always_comb begin
    wq = (idx == 8'd0 && !z0) ? 8'd0 : nwq;
    t2 = idx[7] ? {idx[6:0], 1'b0} : {~idx[6:0], 1'b0};
    case (wave)
        2'd0: begin am_r = ~idx;                   pm_r = idx;                    end
        2'd1: begin am_r = idx[7] ? 8'h00 : 8'hff; pm_r = idx[7] ? 8'h80 : 8'h7f; end
        2'd2: begin am_r = t2;                     pm_r = idx[6] ? t2 : ~t2;      end
        default: begin am_r = wq;                  pm_r = wq;                     end
    endcase
    // (am * depth) >> 7, (signed pm * depth) >> 7 (arithmetic): shift-and-add
    amp = 15'd0;
    pmp = 16'sd0;
    pms = {{8{pm_r[7]}}, pm_r};
    for (int k = 0; k < 7; k++) begin
        if (amd[k])
            amp = amp + ({7'd0, am_r} << k);
        if (pmd[k])
            pmp = pmp + (pms <<< k);
    end
end

always_ff @(posedge clk) begin
    if (rst) begin
        lc   <= 30'd0;
        lfsr <= 25'd1;
        ncnt <= 5'd0;
        nst  <= 1'b0;
        z0   <= 1'b0;
        idx  <= 8'd0;
        am   <= 8'd0;
        pm   <= 8'sd0;
    end else begin
        if (step) begin
            lfsr <= s2;
            ncnt <= c2;
            nst  <= n2;
            lc   <= lc_n;
            idx  <= idx_n;
            if (widx == 8'd0)
                z0 <= 1'b1;
        end
        if (lat) begin
            am <= amp[14:7];
            pm <= pmp[14:7];
        end
    end
end

// bits kept for the state comparison with MAME but never read
logic unused_bits;
assign unused_bits = ^{lfsr[24], s1[24]};

endmodule
