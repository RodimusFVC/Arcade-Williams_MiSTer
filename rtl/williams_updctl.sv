//  Copyright (C) 2026 Rodimus

module williams_updctl #(parameter logic [5:0] PULSE_FR = 6'd3, parameter logic [5:0] GAP_FR = 6'd3, parameter logic [5:0] TIMEOUT_FR = 6'd30)
(
    input  logic        clk,
    input  logic        reset,
    input  logic        pause,
    input  logic        en,
    input  logic        mode1,
    input  logic        swap56,
    input  logic [15:0] face_addr,
    input  logic  [2:0] face_bit,
    input  logic        face_pol,
    input  logic [15:0] wa,
    input  logic  [7:0] wd,
    input  logic        we,
    input  logic        vblank,
    input  logic [63:0] ctl_in,
    output logic [63:0] ctl_out,
    output logic        pause_btn
);

localparam int ID_L = 3, ID_R = 4, ID_THRUST = 5, ID_B5 = 32, ID_B6 = 33;

logic face_left = 1'b0;
always_ff @(posedge clk) begin
    if (reset)                       face_left <= 1'b0;
    else if (we && wa == face_addr)  face_left <= (wd[face_bit] == face_pol);
end

wire want_l   = ctl_in[ID_L] & ~ctl_in[ID_R];
wire want_r   = ctl_in[ID_R] & ~ctl_in[ID_L];
wire held     = want_l | want_r;
wire mismatch = (want_l & ~face_left) | (want_r & face_left);
wire own_rev  = ~swap56 & ctl_in[ID_B5];

wire rev_pulse = mode1 ? (ctl_in[ID_L] | ctl_in[ID_R]) : mismatch;
wire thrust    = ~mode1 & held & ~mismatch;

always_comb begin
    ctl_out   = ctl_in;
    pause_btn = 1'b0;
    if (en) begin
        ctl_out[ID_THRUST] = ctl_in[ID_THRUST] | thrust;
        ctl_out[ID_B5]     = own_rev | rev_pulse;
        if (swap56) begin
            ctl_out[ID_B6] = ctl_in[ID_B5];
            pause_btn      = ctl_in[ID_B6];
        end
    end
end

endmodule
