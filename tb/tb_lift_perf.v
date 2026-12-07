// -----------------------------------------------------------------------------
// tb_lift_perf : analisis performa lift_core dengan model penumpang.
//
//  Waktu memakai parameter board sebenarnya: 1 tick = 0,1 s (tick 10 Hz),
//  TRAVEL 20 tick (2 s/lantai), DOOR_OPEN 30 tick (3 s), DOOR_CLOSE 10 tick
//  (1 s). Agar cepat, tick diikat 1 sehingga 1 siklus simulasi = 1 tick.
//
//  Model penumpang (kapasitas kabin dianggap tidak terbatas):
//   - Penumpang datang acak (rata-rata RATE_PPM orang/menit) di lantai asal,
//     tujuan acak != asal. LOBBY_PCT % penumpang berasal dari lantai 1
//     (lantai 0 di core) untuk meniru jam sibuk pagi (up-peak).
//   - Saat datang ia menekan tombol hall sesuai arah tujuan.
//   - Ia naik saat pintu terbuka di lantainya dengan arah layanan yang sama,
//     lalu menekan tombol kabin tujuan; turun saat pintu terbuka di tujuan.
//
//  Metrik (istilah standar analisis lalu lintas lift):
//   AWT  waktu tunggu rata-rata  : tekan hall -> naik kabin
//   ATT  waktu tempuh rata-rata  : naik kabin -> pintu terbuka di tujuan
//   AJT  waktu perjalanan total  : AWT + ATT
//   throughput, jumlah berhenti, jarak tempuh, fraksi waktu motor jalan.
// -----------------------------------------------------------------------------
`timescale 1ns/1ps
module tb_lift_perf;

    parameter RATE_PPM   = 2;        // kedatangan penumpang per menit
    parameter LOBBY_PCT  = 0;        // % penumpang dari lantai 1 (0 = seragam)
    parameter SIM_MIN    = 60;       // lama kedatangan (menit)
    parameter SEED       = 1;

    localparam TICK_S  = 0.1;        // detik per tick
    localparam TRAVEL  = 20, T_OPEN = 30, T_CLOSE = 10;
    localparam SIM_TICKS = SIM_MIN * 600;
    localparam MAXP = 4096;

    reg        clk = 1'b0, rst_n = 1'b0;
    reg  [2:0] car_call = 3'b000;
    reg  [1:0] hall_up = 2'b00, hall_dn = 2'b00;
    wire [1:0] floor, up_lamp, dn_lamp;
    wire       dir_up, motor_up, motor_dn, door_open, door_closing;
    wire [2:0] car_lamp, state_dbg;

    lift_core #(
        .TMR_W(5), .TRAVEL_TICKS(TRAVEL),
        .DOOR_OPEN_TICKS(T_OPEN), .DOOR_CLOSE_TICKS(T_CLOSE)
    ) dut (
        .clk(clk), .rst_n(rst_n), .tick(1'b1),
        .car_call(car_call), .hall_up(hall_up), .hall_dn(hall_dn),
        .door_hold(1'b0),
        .floor(floor), .dir_up(dir_up), .motor_up(motor_up), .motor_dn(motor_dn),
        .door_open(door_open), .door_closing(door_closing),
        .car_lamp(car_lamp), .up_lamp(up_lamp), .dn_lamp(dn_lamp),
        .state_dbg(state_dbg)
    );

    always #5 clk = ~clk;

    // ---------------- data penumpang ----------------
    integer p_org   [0:MAXP-1];
    integer p_dst   [0:MAXP-1];
    integer p_arr   [0:MAXP-1];
    integer p_board [0:MAXP-1];
    integer p_st    [0:MAXP-1];     // 0 menunggu, 1 di kabin, 2 selesai
    integer np = 0, n_done = 0;

    integer now = 0, seed_v, r, i, org, dst, f;
    integer sum_w = 0, sum_t = 0, max_w = 0, max_j = 0, n_w60 = 0;
    integer stops = 0, moves = 0, motor_ticks = 0, door_ticks = 0;
    reg     door_q = 1'b0;
    reg     [1:0] floor_q = 2'd0;
    reg     gen_on;

    // ---------------- satu langkah per tick ----------------
    always @(negedge clk) if (rst_n) begin
        now = now + 1;
        car_call = 3'b000; hall_up = 2'b00; hall_dn = 2'b00;

        // statistik mesin
        if (motor_up || motor_dn) motor_ticks = motor_ticks + 1;
        if (door_open || door_closing) door_ticks = door_ticks + 1;
        if ((door_open || door_closing) && !door_q) stops = stops + 1;
        if (floor != floor_q) moves = moves + 1;
        door_q  = door_open || door_closing;
        floor_q = floor;

        // turun lalu naik saat pintu terbuka
        if (door_open) begin
            f = floor;
            for (i = 0; i < np; i = i + 1) begin
                if (p_st[i] == 1 && p_dst[i] == f) begin
                    p_st[i] = 2;
                    n_done  = n_done + 1;
                    sum_t   = sum_t + (now - p_board[i]);
                    if (now - p_arr[i] > max_j) max_j = now - p_arr[i];
                end
            end
            for (i = 0; i < np; i = i + 1) begin
                if (p_st[i] == 0 && p_org[i] == f &&
                    ((p_dst[i] > f) == dir_up)) begin
                    p_st[i]    = 1;
                    p_board[i] = now;
                    sum_w      = sum_w + (now - p_arr[i]);
                    if (now - p_arr[i] > max_w) max_w = now - p_arr[i];
                    if (now - p_arr[i] > 600) n_w60 = n_w60 + 1;
                    car_call[p_dst[i]] = 1'b1;
                end
            end
        end

        // kedatangan penumpang baru (peluang per tick = RATE_PPM / 600)
        r = $random(seed_v);
        if (gen_on && np < MAXP && ((r & 32'h7fffffff) % 60000) < RATE_PPM * 100) begin
            r = $random(seed_v);
            if (((r & 32'h7fffffff) % 100) < LOBBY_PCT) org = 0;
            else org = (r & 32'h7fffffff) % 3;
            r   = $random(seed_v);
            dst = (org + 1 + ((r & 32'h7fffffff) % 2)) % 3;
            p_org[np] = org; p_dst[np] = dst; p_arr[np] = now; p_st[np] = 0;
            np = np + 1;
            if (dst > org) hall_up[org]   = 1'b1;   // org 0..1
            else           hall_dn[org-1] = 1'b1;   // org 1..2
        end
    end

    // ---------------- jalannya simulasi ----------------
    integer drain;
    real awt, att, ajt;

    initial begin
        seed_v = SEED;
        gen_on = 1'b1;
        repeat (3) @(negedge clk);
        rst_n = 1'b1;

        wait (now >= SIM_TICKS);
        gen_on = 1'b0;
        // tunggu semua penumpang sampai (maks 10 menit)
        drain = 0;
        while (n_done < np && drain < 6000) begin
            @(negedge clk); drain = drain + 1;
        end

        awt = (np > 0) ? sum_w * TICK_S / np : 0.0;
        att = (np > 0) ? sum_t * TICK_S / np : 0.0;
        ajt = awt + att;

        $display("PERF rate=%0d/min lobby=%0d%% seed=%0d durasi=%0d menit", RATE_PPM, LOBBY_PCT, SEED, SIM_MIN);
        $display("PERF penumpang=%0d selesai=%0d", np, n_done);
        $display("PERF AWT=%0.1f s  maxW=%0.1f s  tunggu>60s=%0d", awt, max_w * TICK_S, n_w60);
        $display("PERF ATT=%0.1f s  AJT=%0.1f s  maxJ=%0.1f s", att, ajt, max_j * TICK_S);
        $display("PERF throughput=%0.1f org/jam  berhenti=%0d  jarak=%0d lantai  motor=%0.1f%%  pintu=%0.1f%%",
                 n_done * 60.0 / SIM_MIN, stops, moves,
                 100.0 * motor_ticks / now, 100.0 * door_ticks / now);
        if (n_done == np) $display("PERF STATUS=OK semua penumpang terlayani");
        else              $display("PERF STATUS=SATURASI %0d penumpang belum terlayani", np - n_done);
        $finish;
    end

endmodule
