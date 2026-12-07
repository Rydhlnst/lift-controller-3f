// -----------------------------------------------------------------------------
// lift_golden : golden (reference) model perilaku lift 3 lantai.
//
//  Ditulis langsung dari spesifikasi dalam gaya behavioral (satu blok
//  always, integer, array per lantai, fungsi), TERPISAH dari pembagian
//  datapath/control RTL di src/. Testbench membandingkan semua keluaran
//  RTL dengan model ini setiap siklus. Model ini tidak untuk disintesis.
//
//  Spesifikasi yang dimodelkan:
//   * Permintaan: kabin (lantai 0..2), hall naik (0..1), hall turun (1..2).
//     Ditahan sampai dilayani; dihapus selama pintu terbuka di lantainya
//     (kabin selalu, hall hanya yang searah arah layanan). Clear > set.
//   * Arah layanan (SCAN): pertahankan arah selama ada permintaan di depan
//     atau hall searah di lantai ini; jika tidak, balik bila ada permintaan
//     sebaliknya; jika kosong arah tetap.
//   * Berhenti/buka pintu jika ada panggilan kabin di lantai ini atau hall
//     yang searah arah layanan; selain itu bergerak bila ada permintaan di
//     depan, atau diam.
//   * Waktu: pindah 1 lantai = TRAVEL tick, pintu terbuka = OPEN tick
//     (diulang dari awal selama door_hold / tombol lantai ini ditekan),
//     pintu menutup = CLOSE tick (kembali terbuka bila door_hold / tombol
//     lantai ini). Setelah tiba ada 1 siklus keputusan (ARRIVE).
//   * door_hold saat diam (IDLE) tanpa permintaan di lantai ini membuka
//     pintu tanpa mengubah arah; door_hold tidak menghentikan lift yang
//     sedang lewat (ARRIVE).
// -----------------------------------------------------------------------------
`timescale 1ns/1ps
module lift_golden #(
    parameter TRAVEL_TICKS     = 20,
    parameter DOOR_OPEN_TICKS  = 30,
    parameter DOOR_CLOSE_TICKS = 10
) (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       tick,
    input  wire [2:0] car_call,
    input  wire [1:0] hall_up,
    input  wire [1:0] hall_dn,
    input  wire       door_hold,
    output wire [1:0] floor,
    output wire       dir_up,
    output wire       motor_up,
    output wire       motor_dn,
    output wire       door_open,
    output wire       door_closing,
    output wire [2:0] car_lamp,
    output wire [1:0] up_lamp,
    output wire [1:0] dn_lamp,
    output wire [2:0] state_dbg
);

    // kode state sama dengan RTL agar state_dbg bisa dibandingkan
    localparam IDLE = 0, UP = 1, DOWN = 2, ARRIVE = 3, OPEN = 4, CLOSE = 5;

    integer st, fl, dr, elapsed;      // dr: 1 naik, 0 turun
    reg     car [0:2];
    reg     hup [0:2];
    reg     hdn [0:2];

    // variabel kerja (dihitung dari nilai SEBELUM clock edge)
    integer f, n_st, n_fl, n_dr, eff, limit;
    reg     req_above, req_below, want_up, want_dn, serve, ahead, pressed,
            finished, restart;
    reg     n_car [0:2];
    reg     n_hup [0:2];
    reg     n_hdn [0:2];

    function any_req(input integer lv);
        any_req = car[lv] | hup[lv] | hdn[lv];
    endfunction

    function pressed_car(input integer lv);
        pressed_car = car_call[lv];
    endfunction

    function pressed_up(input integer lv);
        pressed_up = (lv < 2) ? hall_up[lv] : 1'b0;
    endfunction

    function pressed_dn(input integer lv);
        pressed_dn = (lv > 0) ? hall_dn[lv-1] : 1'b0;
    endfunction

    function integer ticks_for(input integer s);
        case (s)
            UP, DOWN: ticks_for = TRAVEL_TICKS;
            OPEN:     ticks_for = DOOR_OPEN_TICKS;
            CLOSE:    ticks_for = DOOR_CLOSE_TICKS;
            default:  ticks_for = 0;
        endcase
    endfunction

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            st = IDLE; fl = 0; dr = 1; elapsed = 0;
            for (f = 0; f < 3; f = f + 1) begin
                car[f] = 0; hup[f] = 0; hdn[f] = 0;
            end
        end else begin
            // ---- analisis permintaan di lantai sekarang ----
            req_above = 0; req_below = 0;
            for (f = 0; f < 3; f = f + 1) begin
                if (f > fl && any_req(f)) req_above = 1;
                if (f < fl && any_req(f)) req_below = 1;
            end
            want_up = req_above | hup[fl];
            want_dn = req_below | hdn[fl];
            if (dr == 1) eff = (want_up || !want_dn) ? 1 : 0;
            else         eff = (want_dn || !want_up) ? 0 : 1;
            serve = car[fl] | (eff ? hup[fl] : hdn[fl]);
            ahead = eff ? req_above : req_below;
            pressed = pressed_car(fl) | (dr ? pressed_up(fl) : pressed_dn(fl));

            limit    = ticks_for(st);
            finished = tick && (limit > 0) && (elapsed + 1 >= limit);

            // ---- transisi ----
            n_st = st; n_fl = fl; n_dr = dr; restart = 0;
            case (st)
                IDLE, ARRIVE: begin
                    if (serve)      begin n_st = OPEN; n_dr = eff; end
                    else if (st == IDLE && door_hold) n_st = OPEN;
                    else if (ahead) begin n_st = eff ? UP : DOWN; n_dr = eff; end
                    else            n_st = IDLE;
                end
                UP:    if (finished) begin n_st = ARRIVE; if (fl < 2) n_fl = fl + 1; end
                DOWN:  if (finished) begin n_st = ARRIVE; if (fl > 0) n_fl = fl - 1; end
                OPEN:  if (door_hold || pressed) restart = 1;
                       else if (finished) n_st = CLOSE;
                CLOSE: if (door_hold || pressed) n_st = OPEN;
                       else if (finished) n_st = IDLE;
                default: n_st = IDLE;
            endcase

            // ---- permintaan: set dari tombol, hapus saat pintu terbuka ----
            for (f = 0; f < 3; f = f + 1) begin
                n_car[f] = car[f] | pressed_car(f);
                n_hup[f] = hup[f] | pressed_up(f);
                n_hdn[f] = hdn[f] | pressed_dn(f);
                if (st == OPEN && f == fl) begin
                    n_car[f] = 0;
                    if (dr) n_hup[f] = 0;
                    else    n_hdn[f] = 0;
                end
            end

            // ---- waktu yang sudah berjalan di state ini (dalam tick) ----
            if (n_st != st || restart || st == IDLE || st == ARRIVE)
                elapsed = 0;
            else if (tick && !finished)
                elapsed = elapsed + 1;

            st = n_st; fl = n_fl; dr = n_dr;
            for (f = 0; f < 3; f = f + 1) begin
                car[f] = n_car[f]; hup[f] = n_hup[f]; hdn[f] = n_hdn[f];
            end
        end
    end

    assign floor        = fl[1:0];
    assign dir_up       = (dr == 1);
    assign motor_up     = (st == UP);
    assign motor_dn     = (st == DOWN);
    assign door_open    = (st == OPEN);
    assign door_closing = (st == CLOSE);
    assign car_lamp     = {car[2], car[1], car[0]};
    assign up_lamp      = {hup[1], hup[0]};
    assign dn_lamp      = {hdn[2], hdn[1]};
    assign state_dbg    = st[2:0];

endmodule
