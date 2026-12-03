// Copyright (C) 2026 Rodimus
// ym2151sv_pg: YM2151 phase step of one operator (ymfm opm_registers::compute_phase_step and
// opm_key_code_to_phase_step): DT2 and LFO PM shift the key code / fraction (with the octave gaps removed), the sum
// indexes the 768-entry phase table one octave wide and is shifted by the octave; then DT1 and MUL. Two stages: the
// table index is computed from the inputs of one clk, the step is out the next clk (registered table read).
// Based on MAME 3rdparty/ymfm/src/ymfm_opm.cpp, ymfm_fm.ipp (Aaron Giles, BSD-3-Clause)

module ym2151sv_pg (
    input  logic              clk,
    // stage 1
    input  logic        [6:0] kc,               // register 28: block (6:4), key code (3:0)
    input  logic        [5:0] kf,               // register 30 bits 7:2: key fraction
    input  logic        [2:0] dt1,              // register 40 bits 6:4
    input  logic        [1:0] dt2,              // register C0 bits 7:6
    input  logic        [3:0] mul,              // register 40 bits 3:0
    input  logic        [2:0] pms,              // register 38 bits 6:4
    input  logic signed [7:0] pm,               // raw LFO PM of this sample
    // stage 2 (the next clk)
    output logic       [19:0] step              // phase step (10.10), low 20 bits
);

// stage 1: delta, octave wrap, table index and shift
logic signed [12:0] dt2v, pmv, eff, ep, e1, e2;
logic [3:0]  adj;
logic [3:0]  b4;
logic [2:0]  blk;
logic [9:0]  pa;
logic [2:0]  sh;
logic [4:0]  dmag;
logic signed [5:0] det;

always_comb begin
    case (dt2)
        2'd0:    dt2v = 13'sd0;
        2'd1:    dt2v = 13'sd384;                 // (600 * 64 + 50) / 100: cents -> 1/64 key code
        2'd2:    dt2v = 13'sd500;                 // (781 * 64 + 50) / 100
        default: dt2v = 13'sd608;                 // (950 * 64 + 50) / 100
    endcase
    case (pms)
        3'd1:    pmv = $signed({{5{pm[7]}}, pm}) >>> 5;
        3'd2:    pmv = $signed({{5{pm[7]}}, pm}) >>> 4;
        3'd3:    pmv = $signed({{5{pm[7]}}, pm}) >>> 3;
        3'd4:    pmv = $signed({{5{pm[7]}}, pm}) >>> 2;
        3'd5:    pmv = $signed({{5{pm[7]}}, pm}) >>> 1;
        3'd6:    pmv = {{4{pm[7]}}, pm, 1'b0};
        3'd7:    pmv = {{3{pm[7]}}, pm, 2'b00};
        default: pmv = 13'sd0;
    endcase
    adj = kc[3:0] - {2'b00, kc[3:2]};             // 16 key codes -> 12 notes (15 bleeds into the next octave)
    eff = $signed({3'b000, adj, kf}) + dt2v + pmv;
    blk = kc[6:4];
    ep  = eff + 13'sd768;
    e1  = eff - 13'sd768;
    e2  = eff - 13'sd1536;
    pa  = eff[9:0];
    sh  = blk ^ 3'd7;
    b4  = {1'b0, blk};
    if (eff < 13'sd0) begin                       // one octave down (or the lowest step)
        pa = ep[9:0];
        if (blk == 3'd0) begin
            pa = 10'd0;
            sh = 3'd7;
        end else
            sh = (blk - 3'd1) ^ 3'd7;
    end else if (eff >= 13'sd768) begin           // one or two octaves up (or the highest step)
        if (e1 >= 13'sd768) begin
            pa = e2[9:0];
            b4 = {1'b0, blk} + 4'd1;
        end else begin
            pa = e1[9:0];
            b4 = {1'b0, blk};
        end
        if (b4 >= 4'd7) begin
            pa = 10'd767;
            sh = 3'd0;
        end else
            sh = 3'd6 - b4[2:0];                 // (b4 + 1) ^ 7 for b4 < 7
    end
end

ym2151sv_dt1 u_dt1 (.a({kc[6:2], dt1[1:0]}), .q(dmag));

always_comb
    det = dt1[2] ? (6'sd0 - $signed({1'b0, dmag})) : $signed({1'b0, dmag});

logic [11:0] tq;
logic [2:0]  sh_q;
logic signed [5:0] det_q;
logic [3:0]  mul_q;

ym2151sv_ptab u_ptab (.clk(clk), .a(pa), .q(tq));

always_ff @(posedge clk) begin
    sh_q  <= sh;
    det_q <= det;
    mul_q <= mul;
end

// stage 2: shift, DT1, MUL (x.1: 0 means 0.5)
logic [16:0] base;
logic [16:0] x;
logic [20:0] prod;

always_comb begin
    base = {tq, 5'b00000} >> sh_q;
    x    = base + {{11{det_q[5]}}, det_q};
    prod = 21'd0;
    if (mul_q == 4'd0)
        prod = {5'd0, x[16:1]};
    else
        for (int k = 0; k < 4; k++)
            if (mul_q[k])
                prod = prod + ({4'd0, x} << k);
    step = prod[19:0];
end

logic unused_bits;
assign unused_bits = ^{ep[12:10], e2[12:10]};

endmodule
