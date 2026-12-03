// Copyright (C) 2026 Rodimus
// ym2151sv_eg: key state and envelope step of one operator (ymfm fm_operator::clock_keystate / start_attack /
// start_release in prepare(), then clock_envelope): OPM rates (AR, D1R, D2R x 2, RR x 4 + 2, each + the KS-scaled key
// code), sustain level (15 means 31), ymfm's increment table and attack step, rates 62 / 63 frozen after the key on.
// The attenuation is 10 bits, 0x3FF = silent. Two stages: key state, rates and sustain level from the inputs of one
// clk (key_n / phz / act out in that clk), the envelope step from them in the next clk (att_n / st_n).
// Based on MAME 3rdparty/ymfm/src/ymfm_fm.ipp, ymfm_fm.h, ymfm_opm.cpp (Aaron Giles, BSD-3-Clause)

module ym2151sv_eg (
    input  logic        clk,
    // stage 1: operator state
    input  logic [9:0]  att,                    // attenuation
    input  logic [1:0]  st,                     // envelope state: 0 attack, 1 decay, 2 sustain, 3 release
    input  logic        key,                    // key state
    // prepare (key on / off), only when prep
    input  logic        prep,
    input  logic        keyin,                  // OR of the key-on sources
    // registers
    input  logic [4:0]  ar,                     // register 80 bits 4:0
    input  logic [4:0]  d1r,                    // register A0 bits 4:0
    input  logic [4:0]  d2r,                    // register C0 bits 4:0
    input  logic [3:0]  rr,                     // register E0 bits 3:0
    input  logic [3:0]  d1l,                    // register E0 bits 7:4
    input  logic [1:0]  ks,                     // register 80 bits 7:6
    input  logic [4:0]  kcode,                  // block + key code bits 3:2 (register 28 bits 6:2)
    // stage 1 results
    output logic        key_n,
    output logic        phz,                    // phase reset (key on)
    output logic        act,                    // operator active (prepare's return value), after the key state
    // stage 2 (the next clk): envelope clock, results
    input  logic        egclk,                  // this sample clocks the envelope (counter sub-count 0)
    input  logic [13:0] egc,                    // envelope counter >> 2
    output logic [9:0]  att_n,
    output logic [1:0]  st_n
);

localparam logic [1:0] EG_AT = 2'd0;            // ymfm EG_ATTACK (1)
localparam logic [1:0] EG_DC = 2'd1;            // EG_DECAY (2)
localparam logic [1:0] EG_SU = 2'd2;            // EG_SUSTAIN (3)
localparam logic [1:0] EG_RL = 2'd3;            // EG_RELEASE (4)

// effective rate: 0 stays 0, otherwise min(raw + ksr, 63)
function automatic [5:0] eff_rate(input [5:0] raw, input [4:0] k);
    logic [6:0] s;
    s = {1'b0, raw} + {2'b00, k};
    if (raw == 6'd0)
        eff_rate = 6'd0;
    else if (s > 7'd63)
        eff_rate = 6'd63;
    else
        eff_rate = s[5:0];
endfunction

// stage 1: rates, sustain level, key state
logic [4:0]  ksr;
logic [5:0]  r_ar, r_dr, r_sr, r_rr;
logic [9:0]  sl;
logic [9:0]  a;
logic [1:0]  s;

always_comb begin
    ksr  = kcode >> (ks ^ 2'd3);
    r_ar = eff_rate({ar, 1'b0}, ksr);
    r_dr = eff_rate({d1r, 1'b0}, ksr);
    r_sr = eff_rate({d2r, 1'b0}, ksr);
    r_rr = eff_rate({rr, 2'b10}, ksr);
    sl   = (d1l == 4'hf) ? 10'h3e0 : {1'b0, d1l, 5'd0};
    a     = att;
    s     = st;
    key_n = key;
    phz   = 1'b0;
    if (prep && keyin != key) begin
        key_n = keyin;
        if (keyin) begin
            if (s != EG_AT) begin
                s   = EG_AT;
                phz = 1'b1;
                if (r_ar >= 6'd62)
                    a = 10'd0;
            end
        end else
            s = EG_RL;
    end
    act = (s != EG_RL) || (a < 10'h380);
end

logic [9:0]  a_q, sl_q;
logic [1:0]  s_q;
logic [5:0]  ar_q, dr_q, sr_q, rr_q;

always_ff @(posedge clk) begin
    a_q  <= a;
    s_q  <= s;
    sl_q <= sl;
    ar_q <= r_ar;
    dr_q <= r_dr;
    sr_q <= r_sr;
    rr_q <= r_rr;
end

// stage 2: envelope step (only on envelope clocks: the state changes too)
logic [1:0]  s2;
logic [5:0]  rate;
logic        tick;
logic [2:0]  rel;
logic [31:0] word;
logic [3:0]  inc;
logic [13:0] a1, prod;
logic [9:0]  dec;
logic [10:0] sum;
logic [9:0]  a2;

always_comb begin
    s2 = s_q;
    if (egclk && s2 == EG_AT && a_q == 10'd0)
        s2 = EG_DC;
    if (egclk && s2 == EG_DC && a_q >= sl_q)
        s2 = EG_SU;
    case (s2)
        EG_AT:   rate = ar_q;
        EG_DC:   rate = dr_q;
        EG_SU:   rate = sr_q;
        default: rate = rr_q;
    endcase
end

ym2151sv_inc u_inc (.a(rate), .q(word));

always_comb begin
    a2 = a_q;
    case (rate[5:2])
        4'd0:    begin tick = (egc[10:0] == 11'd0); rel = egc[13:11]; end
        4'd1:    begin tick = (egc[9:0] == 10'd0);  rel = egc[12:10]; end
        4'd2:    begin tick = (egc[8:0] == 9'd0);   rel = egc[11:9];  end
        4'd3:    begin tick = (egc[7:0] == 8'd0);   rel = egc[10:8];  end
        4'd4:    begin tick = (egc[6:0] == 7'd0);   rel = egc[9:7];   end
        4'd5:    begin tick = (egc[5:0] == 6'd0);   rel = egc[8:6];   end
        4'd6:    begin tick = (egc[4:0] == 5'd0);   rel = egc[7:5];   end
        4'd7:    begin tick = (egc[3:0] == 4'd0);   rel = egc[6:4];   end
        4'd8:    begin tick = (egc[2:0] == 3'd0);   rel = egc[5:3];   end
        4'd9:    begin tick = (egc[1:0] == 2'd0);   rel = egc[4:2];   end
        4'd10:   begin tick = (egc[0] == 1'b0);     rel = egc[3:1];   end
        default: begin tick = 1'b1;                 rel = egc[2:0];   end
    endcase
    case (rel)
        3'd0:    inc = word[3:0];
        3'd1:    inc = word[7:4];
        3'd2:    inc = word[11:8];
        3'd3:    inc = word[15:12];
        3'd4:    inc = word[19:16];
        3'd5:    inc = word[23:20];
        3'd6:    inc = word[27:24];
        default: inc = word[31:28];
    endcase
    // attack: att += (~att * inc) >> 4  ==  att - ceil((att + 1) * inc / 16)
    a1   = {4'd0, a2} + 14'd1;
    prod = (inc[0] ? a1 : 14'd0) + (inc[1] ? (a1 << 1) : 14'd0) + (inc[2] ? (a1 << 2) : 14'd0)
         + (inc[3] ? (a1 << 3) : 14'd0);
    dec  = prod[13:4] + {9'd0, (prod[3:0] != 4'd0)};
    sum  = {1'b0, a2} + {7'd0, inc};
    if (egclk && tick) begin
        if (s2 == EG_AT) begin
            if (rate < 6'd62)
                a2 = a2 - dec;
        end else
            a2 = sum[10] ? 10'h3ff : sum[9:0];
    end
    att_n = a2;
    st_n  = s2;
end

endmodule
