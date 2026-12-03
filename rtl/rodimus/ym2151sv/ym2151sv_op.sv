// Copyright (C) 2026 Rodimus
// ym2151sv_op: output of one operator (ymfm fm_operator::compute_volume / compute_noise_volume): the phase plus the
// modulation indexes the log-sine table, the envelope (attenuation + LFO AM + total level, clamped to 0x3FF) is added
// in the log domain, the power table converts to a 13-bit magnitude, bit 9 of the index gives the sign. An operator
// above 0x380 attenuation is silent. The noise operator (channel 7, operator 4 with noise on) outputs the inverted
// envelope x 2, signed by the noise state, with no silence test. Two stages: inputs of one clk, value the next clk.
// Based on MAME 3rdparty/ymfm/src/ymfm_fm.ipp (Aaron Giles, BSD-3-Clause)

module ym2151sv_op (
    input  logic               clk,
    // stage 1
    input  logic         [9:0] ph10,            // operator phase bits 19:10
    input  logic         [9:0] mod10,           // phase modulation, low 10 bits
    input  logic         [9:0] att,             // envelope attenuation (after this sample's step)
    input  logic         [6:0] tl,              // total level (register 60)
    input  logic               amen,            // AM enable (register A0 bit 7)
    input  logic         [9:0] amoff,           // LFO AM offset of the channel
    input  logic               noise,           // this is the noise operator
    input  logic               nst,             // noise state
    // stage 2 (the next clk)
    output logic signed [13:0] val
);

logic [9:0]  idx;
logic [7:0]  qi;
logic [11:0] sq;
logic [11:0] es;
logic [9:0]  env;

ym2151sv_sin u_sin (.a(qi), .q(sq));

always_comb begin
    idx = ph10 + mod10;
    qi  = idx[8] ? ~idx[7:0] : idx[7:0];
    es  = {2'b00, att} + (amen ? {2'b00, amoff} : 12'd0) + {2'b00, tl, 3'b000};
    env = (es > 12'h3ff) ? 10'h3ff : es[9:0];
end

logic [11:0] s_q;
logic [9:0]  env_q;
logic        sgn_q, quiet_q, noise_q, nst_q;

always_ff @(posedge clk) begin
    s_q     <= sq;
    env_q   <= env;
    sgn_q   <= idx[9];
    quiet_q <= (att > 10'h380);
    noise_q <= noise;
    nst_q   <= nst;
end

logic [12:0] tot;
logic [9:0]  pq;
logic [12:0] mag;
logic [10:0] nv;

ym2151sv_pow u_pow (.a(tot[7:0]), .q(pq));

assign tot = {1'b0, s_q} + {1'b0, env_q, 2'b00};

always_comb begin
    mag = {1'b1, pq, 2'b00} >> tot[12:8];
    nv  = {~env_q, 1'b0};
    if (noise_q)
        val = nst_q ? -$signed({3'b000, nv}) : $signed({3'b000, nv});
    else if (quiet_q)
        val = 14'sd0;
    else
        val = sgn_q ? -$signed({1'b0, mag}) : $signed({1'b0, mag});
end

endmodule
