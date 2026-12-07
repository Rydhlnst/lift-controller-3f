// -----------------------------------------------------------------------------
// lift_ctrl : FSM pengendali lift 3 lantai.                    [CONTROL]
//
//  State (Moore):
//    S_IDLE       : diam, pintu tertutup, menunggu permintaan
//                   (door_hold di sini membuka pintu di lantai sekarang)
//    S_MOVE_UP    : motor naik selama TRAVEL_TICKS tick, lalu lantai + 1
//    S_MOVE_DN    : motor turun selama TRAVEL_TICKS tick, lalu lantai - 1
//    S_ARRIVE     : tiba di lantai, putuskan berhenti / lanjut (1 siklus)
//    S_DOOR_OPEN  : pintu terbuka DOOR_OPEN_TICKS tick, permintaan dilayani;
//                   diperpanjang oleh door_hold atau tombol lantai ini
//    S_DOOR_CLOSE : pintu menutup DOOR_CLOSE_TICKS tick; dibuka kembali oleh
//                   door_hold atau tombol lantai ini
//
//  Register `floor` dan `dir` ikut diperbarui oleh FSM.
// -----------------------------------------------------------------------------
`timescale 1ns/1ps
module lift_ctrl #(
    parameter TMR_W            = 5,
    parameter TRAVEL_TICKS     = 20,
    parameter DOOR_OPEN_TICKS  = 30,
    parameter DOOR_CLOSE_TICKS = 10
) (
    input  wire             clk,
    input  wire             rst_n,
    // dari lift_sched
    input  wire             eff_dir,
    input  wire             serve_here,
    input  wire             go_ahead,
    input  wire             press_here,
    // dari luar / timer
    input  wire             door_hold,
    input  wire             tmr_done,
    // status
    output reg  [2:0]       state,
    output reg  [1:0]       floor,
    output reg              dir,
    // ke timer & register permintaan
    output reg              tmr_clr,
    output reg  [TMR_W-1:0] tmr_lim,
    output wire             svc,
    // aktuator
    output wire             motor_up,
    output wire             motor_dn,
    output wire             door_open,
    output wire             door_closing
);

    localparam [2:0] S_IDLE       = 3'd0,
                     S_MOVE_UP    = 3'd1,
                     S_MOVE_DN    = 3'd2,
                     S_ARRIVE     = 3'd3,
                     S_DOOR_OPEN  = 3'd4,
                     S_DOOR_CLOSE = 3'd5;

    localparam [TMR_W-1:0] LIM_TRAVEL = TRAVEL_TICKS     - 1;
    localparam [TMR_W-1:0] LIM_OPEN   = DOOR_OPEN_TICKS  - 1;
    localparam [TMR_W-1:0] LIM_CLOSE  = DOOR_CLOSE_TICKS - 1;

    reg [2:0] state_nxt;
    reg [1:0] floor_nxt;
    reg       dir_nxt;
    reg       extend;

    // ---------------- logika state berikutnya ----------------
    always @* begin
        state_nxt = state;
        floor_nxt = floor;
        dir_nxt   = dir;
        extend    = 1'b0;

        case (state)
            S_IDLE, S_ARRIVE: begin
                if (serve_here) begin
                    state_nxt = S_DOOR_OPEN;
                    dir_nxt   = eff_dir;
                end else if (state == S_IDLE && door_hold) begin
                    // tombol buka pintu saat lift diam: buka tanpa ubah arah
                    // (tidak berlaku di ARRIVE agar lift yang lewat tidak berhenti)
                    state_nxt = S_DOOR_OPEN;
                end else if (go_ahead) begin
                    state_nxt = eff_dir ? S_MOVE_UP : S_MOVE_DN;
                    dir_nxt   = eff_dir;
                end else begin
                    state_nxt = S_IDLE;
                end
            end

            S_MOVE_UP: begin
                if (tmr_done) begin
                    state_nxt = S_ARRIVE;
                    if (floor != 2'd2)
                        floor_nxt = floor + 2'd1;
                end
            end

            S_MOVE_DN: begin
                if (tmr_done) begin
                    state_nxt = S_ARRIVE;
                    if (floor != 2'd0)
                        floor_nxt = floor - 2'd1;
                end
            end

            S_DOOR_OPEN: begin
                if (door_hold || press_here)
                    extend = 1'b1;
                else if (tmr_done)
                    state_nxt = S_DOOR_CLOSE;
            end

            S_DOOR_CLOSE: begin
                if (door_hold || press_here)
                    state_nxt = S_DOOR_OPEN;
                else if (tmr_done)
                    state_nxt = S_IDLE;
            end

            default: state_nxt = S_IDLE;
        endcase
    end

    // ---------------- kontrol timer ----------------
    always @* begin
        case (state)
            S_MOVE_UP, S_MOVE_DN: tmr_lim = LIM_TRAVEL;
            S_DOOR_OPEN:          tmr_lim = LIM_OPEN;
            S_DOOR_CLOSE:         tmr_lim = LIM_CLOSE;
            default:              tmr_lim = {TMR_W{1'b0}};
        endcase
        // Timer di-nol-kan saat pindah state, saat pintu diperpanjang, dan
        // ditahan nol di state tanpa timer (hemat toggle / daya).
        tmr_clr = (state_nxt != state) || extend ||
                  (state == S_IDLE) || (state == S_ARRIVE);
    end

    // ---------------- register ----------------
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= S_IDLE;
            floor <= 2'd0;
            dir   <= 1'b1;
        end else begin
            state <= state_nxt;
            floor <= floor_nxt;
            dir   <= dir_nxt;
        end
    end

    // ---------------- keluaran Moore ----------------
    assign svc          = (state == S_DOOR_OPEN);
    assign motor_up     = (state == S_MOVE_UP);
    assign motor_dn     = (state == S_MOVE_DN);
    assign door_open    = (state == S_DOOR_OPEN);
    assign door_closing = (state == S_DOOR_CLOSE);

endmodule
