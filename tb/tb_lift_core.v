// -----------------------------------------------------------------------------
// tb_lift_core : testbench self-checking untuk lift_core.
//
//  Tiga lapis pengecekan:
//   1. Golden model  : semua keluaran RTL dibandingkan dengan lift_golden
//                      setiap siklus (lockstep).
//   2. Invarian      : motor naik & turun tidak bersamaan, pintu tertutup saat
//                      motor jalan, lantai dalam 0..2, tidak naik dari lantai 2
//                      / turun dari lantai 0, perpindahan lantai maks 1.
//   3. Skenario      : urutan lantai tempat pintu terbuka dibandingkan dengan
//                      urutan yang diturunkan manual dari spesifikasi SCAN,
//                      lalu uji acak dengan batas waktu tunggu (anti-starvation).
//
//  Hasil: "TEST PASSED" atau "TEST FAILED (n error)". Waveform di
//  tb/waves/tb_lift_core.vcd (dijalankan dari root repo).
//
//  Parameter yang bisa di-override dari command line (iverilog -P):
//    TICK_DIV : 1 = tick selalu aktif (mode ASIC), >1 = tick tiap N clock
//    SEED     : seed uji acak
// -----------------------------------------------------------------------------
`timescale 1ns/1ps
module tb_lift_core;

    parameter TICK_DIV   = 3;
    parameter SEED       = 20261207;
    parameter RAND_CYCLES = 20000;

    localparam TMR_W   = 5;
    localparam TRAVEL  = 4;
    localparam T_OPEN  = 3;
    localparam T_CLOSE = 2;

    localparam S_IDLE = 3'd0, S_MOVE_UP = 3'd1, S_MOVE_DN = 3'd2,
               S_ARRIVE = 3'd3, S_DOOR_OPEN = 3'd4, S_DOOR_CLOSE = 3'd5;

    // batas tunggu satu permintaan (siklus) pada uji acak
    localparam MAX_WAIT = 1500;

    // ------------------------------------------------------------------
    reg        clk = 1'b0;
    reg        rst_n = 1'b0;
    reg        tick = 1'b0;
    reg  [2:0] car_call = 3'b000;
    reg  [1:0] hall_up = 2'b00;
    reg  [1:0] hall_dn = 2'b00;
    reg        door_hold = 1'b0;

    wire [1:0] floor,  g_floor;
    wire       dir_up, g_dir_up, motor_up, g_motor_up, motor_dn, g_motor_dn;
    wire       door_open, g_door_open, door_closing, g_door_closing;
    wire [2:0] car_lamp, g_car_lamp, state_dbg, g_state_dbg;
    wire [1:0] up_lamp, g_up_lamp, dn_lamp, g_dn_lamp;

    lift_core #(
        .TMR_W(TMR_W), .TRAVEL_TICKS(TRAVEL),
        .DOOR_OPEN_TICKS(T_OPEN), .DOOR_CLOSE_TICKS(T_CLOSE)
    ) dut (
        .clk(clk), .rst_n(rst_n), .tick(tick),
        .car_call(car_call), .hall_up(hall_up), .hall_dn(hall_dn),
        .door_hold(door_hold),
        .floor(floor), .dir_up(dir_up), .motor_up(motor_up), .motor_dn(motor_dn),
        .door_open(door_open), .door_closing(door_closing),
        .car_lamp(car_lamp), .up_lamp(up_lamp), .dn_lamp(dn_lamp),
        .state_dbg(state_dbg)
    );

    lift_golden #(
        .TRAVEL_TICKS(TRAVEL), .DOOR_OPEN_TICKS(T_OPEN), .DOOR_CLOSE_TICKS(T_CLOSE)
    ) gold (
        .clk(clk), .rst_n(rst_n), .tick(tick),
        .car_call(car_call), .hall_up(hall_up), .hall_dn(hall_dn),
        .door_hold(door_hold),
        .floor(g_floor), .dir_up(g_dir_up), .motor_up(g_motor_up), .motor_dn(g_motor_dn),
        .door_open(g_door_open), .door_closing(g_door_closing),
        .car_lamp(g_car_lamp), .up_lamp(g_up_lamp), .dn_lamp(g_dn_lamp),
        .state_dbg(g_state_dbg)
    );

    always #5 clk = ~clk;   // 100 MHz

    // ---------------- generator tick ----------------
    integer tick_cnt = 0;
    always @(posedge clk) begin
        if (TICK_DIV <= 1) begin
            tick <= 1'b1;
        end else if (tick_cnt == TICK_DIV - 1) begin
            tick_cnt <= 0;
            tick     <= 1'b1;
        end else begin
            tick_cnt <= tick_cnt + 1;
            tick     <= 1'b0;
        end
    end

    // ---------------- pencatat error & cakupan ----------------
    integer errors = 0;
    integer cycle  = 0;
    integer n_state [0:5];
    integer n_reopen = 0, n_extend = 0, n_reverse = 0, n_passby = 0;

    task fail(input [8*80-1:0] msg);
        begin
            errors = errors + 1;
            if (errors <= 20)
                $display("[%0t] ERROR: %0s", $time, msg);
        end
    endtask

    // ---------------- log lantai tempat pintu terbuka ----------------
    reg  [1:0] stop_log [0:31];
    integer    stop_cnt = 0;
    reg        door_any_q = 1'b0;
    reg  [2:0] state_q = 3'd0;
    reg  [1:0] floor_q = 2'd0;
    reg        dir_q   = 1'b1;

    wire [17:0] dut_vec  = {floor, dir_up, motor_up, motor_dn, door_open, door_closing,
                            car_lamp, up_lamp, dn_lamp, state_dbg};
    wire [17:0] gold_vec = {g_floor, g_dir_up, g_motor_up, g_motor_dn, g_door_open,
                            g_door_closing, g_car_lamp, g_up_lamp, g_dn_lamp, g_state_dbg};

    // pengecekan di negedge: semua keluaran sudah stabil
    always @(negedge clk) if (rst_n) begin
        cycle = cycle + 1;

        // 1. lockstep vs golden model
        if (dut_vec !== gold_vec) begin
            fail("RTL berbeda dengan golden model");
            if (errors <= 20)
                $display("         dut=%b gold=%b", dut_vec, gold_vec);
        end

        // 2. invarian keselamatan
        if (motor_up && motor_dn)                       fail("motor naik & turun bersamaan");
        if ((motor_up || motor_dn) && (door_open || door_closing))
                                                        fail("motor jalan saat pintu tidak tertutup");
        if (door_open && door_closing)                  fail("door_open & door_closing bersamaan");
        if (floor > 2'd2)                               fail("lantai di luar 0..2");
        if (motor_up && floor == 2'd2)                  fail("motor naik di lantai teratas");
        if (motor_dn && floor == 2'd0)                  fail("motor turun di lantai terbawah");
        if (floor != floor_q && floor != floor_q + 2'd1 && floor + 2'd1 != floor_q)
                                                        fail("lantai melompat lebih dari 1");
        if (floor != floor_q && state_dbg != S_ARRIVE)  fail("lantai berubah tanpa ARRIVE");
        if (state_dbg > S_DOOR_CLOSE)                   fail("state ilegal");
        if (^dut_vec === 1'bx)                          fail("keluaran X/Z");

        // 3. log berhenti (pintu mulai terbuka dari kondisi tertutup)
        if ((door_open || door_closing) && !door_any_q) begin
            if (stop_cnt < 32) stop_log[stop_cnt] = floor;
            stop_cnt = stop_cnt + 1;
        end

        // cakupan
        n_state[state_dbg] = n_state[state_dbg] + 1;
        if (state_q == S_DOOR_CLOSE && state_dbg == S_DOOR_OPEN) n_reopen  = n_reopen + 1;
        if (dir_up != dir_q)                                     n_reverse = n_reverse + 1;
        if (state_q == S_ARRIVE && (state_dbg == S_MOVE_UP || state_dbg == S_MOVE_DN))
                                                                 n_passby  = n_passby + 1;
        if (state_q == S_DOOR_OPEN && state_dbg == S_DOOR_OPEN && dut.tmr_clr)
                                                                 n_extend  = n_extend + 1;

        door_any_q = door_open || door_closing;
        state_q    = state_dbg;
        floor_q    = floor;
        dir_q      = dir_up;
    end

    // ---------------- task stimulus ----------------
    task press_car(input integer f);
        begin
            @(negedge clk); car_call[f] = 1'b1;
            @(negedge clk); car_call[f] = 1'b0;
        end
    endtask

    task press_up(input integer f);      // f = 0..1
        begin
            @(negedge clk); hall_up[f] = 1'b1;
            @(negedge clk); hall_up[f] = 1'b0;
        end
    endtask

    task press_dn(input integer f);      // f = 1..2
        begin
            @(negedge clk); hall_dn[f-1] = 1'b1;
            @(negedge clk); hall_dn[f-1] = 1'b0;
        end
    endtask

    task wait_cycles(input integer n);
        integer i;
        begin
            for (i = 0; i < n; i = i + 1) @(negedge clk);
        end
    endtask

    // tunggu sampai lift diam, pintu tertutup, dan tidak ada permintaan
    task wait_idle(input integer timeout);
        integer i;
        begin
            i = 0;
            @(negedge clk);
            while (!(state_dbg == S_IDLE && car_lamp == 0 && up_lamp == 0 && dn_lamp == 0)
                   && i < timeout) begin
                @(negedge clk);
                i = i + 1;
            end
            if (i >= timeout) fail("timeout menunggu IDLE");
            wait_cycles(2);
        end
    endtask

    task wait_state(input [2:0] s, input integer f, input integer timeout);
        integer i;
        begin
            i = 0;
            while (!(state_dbg == s && (f < 0 || floor == f)) && i < timeout) begin
                @(negedge clk);
                i = i + 1;
            end
            if (i >= timeout) fail("timeout menunggu state");
        end
    endtask

    task clear_log;
        stop_cnt = 0;
    endtask

    // bandingkan log berhenti dengan urutan harapan (n elemen, 2 bit/elemen,
    // elemen pertama di bit paling rendah)
    task expect_stops(input [8*80-1:0] name, input integer n, input [15:0] seq);
        integer i;
        reg ok;
        begin
            ok = (stop_cnt == n);
            for (i = 0; i < n && i < stop_cnt; i = i + 1)
                if (stop_log[i] !== seq[2*i +: 2]) ok = 1'b0;
            if (ok)
                $display("  [PASS] %0s", name);
            else begin
                fail("urutan berhenti tidak sesuai");
                $write("  [FAIL] %0s : dapat %0d berhenti =", name, stop_cnt);
                for (i = 0; i < stop_cnt && i < 32; i = i + 1) $write(" %0d", stop_log[i]);
                $write(" ; harap =");
                for (i = 0; i < n; i = i + 1) $write(" %0d", seq[2*i +: 2]);
                $write("\n");
            end
        end
    endtask

    task check(input cond, input [8*80-1:0] name);
        begin
            if (cond) $display("  [PASS] %0s", name);
            else begin
                fail("pengecekan langsung gagal");
                $display("  [FAIL] %0s", name);
            end
        end
    endtask

    // ---------------- uji acak dengan pemantau starvation ----------------
    integer age [0:6];      // umur lampu: car0..2, up0..1, dn1..2
    integer max_age = 0;
    reg     rand_on = 1'b0;
    wire [6:0] lamps = {dn_lamp, up_lamp, car_lamp};

    integer k;
    always @(negedge clk) if (rst_n) begin
        for (k = 0; k < 7; k = k + 1) begin
            if (lamps[k]) age[k] = age[k] + 1;
            else          age[k] = 0;
            if (age[k] > max_age) max_age = age[k];
            if (age[k] == MAX_WAIT) fail("permintaan tidak dilayani (starvation)");
        end
    end

    integer seed_v;
    integer r, i, t_hold, t_open, t_start;

    // ---------------- urutan uji ----------------
    initial begin
        for (k = 0; k < 6; k = k + 1) n_state[k] = 0;
        for (k = 0; k < 7; k = k + 1) age[k] = 0;
        seed_v = SEED;

        $dumpfile("tb/waves/tb_lift_core.vcd");
        $dumpvars(0, tb_lift_core);

        $display("=== tb_lift_core : TRAVEL=%0d OPEN=%0d CLOSE=%0d tick/%0d ===",
                 TRAVEL, T_OPEN, T_CLOSE, TICK_DIV);

        // ---- T1 reset ----
        repeat (3) @(negedge clk);
        rst_n = 1'b1;
        @(negedge clk);
        check(floor == 0 && dir_up && state_dbg == S_IDLE && !door_open &&
              !door_closing && !motor_up && !motor_dn &&
              car_lamp == 0 && up_lamp == 0 && dn_lamp == 0,
              "T1 kondisi reset: lantai 0, IDLE, pintu tutup");

        // ---- T2 panggilan kabin ke lantai 2, lewat lantai 1 tanpa berhenti ----
        clear_log;
        press_car(2);
        check(car_lamp == 3'b100, "T2 lampu kabin lantai 2 menyala");
        wait_idle(500);
        expect_stops("T2 kabin 0 -> 2 (lewat lantai 1)", 1, {2'd2});
        check(floor == 2, "T2 posisi akhir lantai 2");

        // ---- T3 dari lantai 2: kabin 1 + hall naik lantai 0 -> berhenti 1 lalu 0 ----
        clear_log;
        @(negedge clk); car_call[1] = 1'b1; hall_up[0] = 1'b1;
        @(negedge clk); car_call[1] = 1'b0; hall_up[0] = 1'b0;
        wait_idle(800);
        expect_stops("T3 turun: berhenti di 1 lalu 0", 2, {2'd0, 2'd1});
        check(floor == 0 && dir_up, "T3 di lantai 0, arah dibalik ke naik (hall naik)");

        // ---- T4 SCAN: hall TURUN lantai 1 saat naik ke 2 tidak dilayani dulu ----
        clear_log;
        press_car(2);
        wait_state(S_MOVE_UP, 0, 200);
        press_dn(1);
        wait_idle(800);
        expect_stops("T4 naik ke 2 dulu, lalu turun ke 1", 2, {2'd1, 2'd2});

        // ---- T5 hall NAIK lantai 1 saat naik ke 2 -> berhenti di 1 dulu ----
        clear_log;
        press_car(0);
        wait_idle(500);
        clear_log;
        press_car(2);
        wait_state(S_MOVE_UP, 0, 200);
        press_up(1);
        wait_idle(800);
        expect_stops("T5 berhenti di 1 (searah) lalu 2", 2, {2'd2, 2'd1});

        // ---- T6 panggilan di lantai sekarang: pintu buka tanpa motor ----
        clear_log;
        n_state[S_MOVE_UP] = 0; n_state[S_MOVE_DN] = 0;
        press_dn(2);
        wait_idle(300);
        expect_stops("T6 hall turun di lantai 2 (lantai sekarang)", 1, {2'd2});
        check(n_state[S_MOVE_UP] == 0 && n_state[S_MOVE_DN] == 0,
              "T6 motor tidak bergerak");

        // ---- T7 door_hold menahan pintu ----
        press_car(2);
        wait_state(S_DOOR_OPEN, 2, 100);
        @(negedge clk); door_hold = 1'b1;
        t_hold = 0;
        for (i = 0; i < 60; i = i + 1) begin
            @(negedge clk);
            if (door_open) t_hold = t_hold + 1;
        end
        door_hold = 1'b0;
        check(t_hold == 60, "T7 pintu tetap terbuka selama door_hold aktif");
        t_open = 0;
        while (door_open && t_open < 200) begin
            @(negedge clk);
            t_open = t_open + 1;
        end
        check(t_open >= (T_OPEN - 1) * TICK_DIV && t_open <= T_OPEN * TICK_DIV + 1,
              "T7 pintu menutup ~DOOR_OPEN_TICKS setelah door_hold dilepas");
        wait_idle(200);

        // ---- T8 pintu sedang menutup dibuka lagi oleh tombol lantai ini ----
        press_car(2);
        wait_state(S_DOOR_CLOSE, 2, 200);
        press_car(2);
        check(door_open && !door_closing, "T8 pintu terbuka kembali saat menutup");
        wait_state(S_DOOR_CLOSE, 2, 200);
        @(negedge clk); door_hold = 1'b1;
        @(negedge clk); door_hold = 1'b0;
        check(door_open, "T8 door_hold juga membuka kembali pintu");
        wait_idle(200);

        // ---- T9 pembalikan arah saat tiba: hall TURUN lantai 1 dari lantai 0 ----
        clear_log;
        press_car(0);
        wait_idle(500);
        clear_log;
        press_dn(1);
        wait_state(S_DOOR_OPEN, 1, 500);
        check(!dir_up, "T9 tiba di 1 dengan arah layanan turun");
        wait_idle(500);
        expect_stops("T9 naik ke 1 untuk melayani panggilan turun", 1, {2'd1});

        // ---- T10 hall NAIK lantai 1 tidak dilayani saat turun ----
        //      Di lantai 1 arah turun: kabin 0 + hall naik 1 -> 0 dulu, lalu 1.
        clear_log;
        @(negedge clk); car_call[0] = 1'b1; hall_up[1] = 1'b1;
        @(negedge clk); car_call[0] = 1'b0; hall_up[1] = 1'b0;
        wait_idle(800);
        expect_stops("T10 turun ke 0 dulu, lalu naik ke 1", 2, {2'd1, 2'd0});

        // ---- T11 dua hall berlawanan di lantai yang sama ----
        //      Di lantai 1, arah naik (setelah T10). Hall naik & turun lantai 1
        //      ditekan bersamaan, tanpa permintaan lain: dilayani naik dulu,
        //      lalu pintu dibuka lagi untuk arah turun.
        clear_log;
        @(negedge clk); hall_up[1] = 1'b1; hall_dn[0] = 1'b1;
        @(negedge clk); hall_up[1] = 1'b0; hall_dn[0] = 1'b0;
        wait_idle(500);
        expect_stops("T11 pintu dibuka 2x di lantai 1 (naik lalu turun)", 2, {2'd1, 2'd1});
        check(!dir_up, "T11 arah akhir turun");

        // ---- T12 semua tombol sekaligus dari lantai 1 ----
        clear_log;
        @(negedge clk); car_call = 3'b111; hall_up = 2'b11; hall_dn = 2'b11;
        @(negedge clk); car_call = 3'b000; hall_up = 2'b00; hall_dn = 2'b00;
        wait_idle(1500);
        // di lantai 1 arah turun: layani kabin1 + turun1, ke 0, naik ke 1 (hall naik), ke 2
        expect_stops("T12 semua tombol: 1, 0, 1, 2", 4, {2'd2, 2'd1, 2'd0, 2'd1});

        // ---- T12b door_hold saat IDLE membuka pintu tanpa bergerak ----
        clear_log;
        n_state[S_MOVE_UP] = 0; n_state[S_MOVE_DN] = 0;
        @(negedge clk); door_hold = 1'b1;
        @(negedge clk); door_hold = 1'b0;
        check(door_open && floor == 2, "T12b door_hold saat diam membuka pintu");
        wait_idle(300);
        expect_stops("T12b pintu dibuka di lantai 2 tanpa permintaan", 1, {2'd2});
        check(n_state[S_MOVE_UP] == 0 && n_state[S_MOVE_DN] == 0,
              "T12b motor tidak bergerak");

        // ---- T12c door_hold tidak menghentikan lift yang sedang lewat ----
        clear_log;
        press_car(0);
        wait_state(S_MOVE_DN, 2, 200);
        @(negedge clk); door_hold = 1'b1;
        wait_state(S_DOOR_OPEN, 0, 500);
        wait_cycles(5);
        door_hold = 1'b0;
        wait_idle(300);
        expect_stops("T12c lewat lantai 1 walau door_hold ditahan", 1, {2'd0});

        // ---- T13 reset asinkron di tengah perjalanan ----
        press_car(2);
        wait_state(S_MOVE_UP, -1, 300);
        #3 rst_n = 1'b0;
        #1 check(state_dbg == S_IDLE && floor == 0 && !motor_up && car_lamp == 0,
                 "T13 reset asinkron langsung mengembalikan ke kondisi awal");
        @(negedge clk); rst_n = 1'b1;
        floor_q = 2'd0;
        wait_cycles(2);

        // ---- T14 uji acak ----
        $display("  ... uji acak %0d siklus (seed %0d)", RAND_CYCLES, SEED);
        $dumpoff;
        rand_on = 1'b1;
        for (i = 0; i < RAND_CYCLES; i = i + 1) begin
            @(negedge clk);
            r = $random(seed_v);
            car_call  = ((r & 63) == 0) ? (3'b001 << ((r >> 6) & 1) + ((r >> 7) & 1)) : 3'b000;
            r = $random(seed_v);
            hall_up   = ((r & 63) == 0) ? (((r >> 6) & 1) ? 2'b10 : 2'b01) : 2'b00;
            r = $random(seed_v);
            hall_dn   = ((r & 63) == 0) ? (((r >> 6) & 1) ? 2'b10 : 2'b01) : 2'b00;
            r = $random(seed_v);
            door_hold = ((r & 255) == 0);
        end
        @(negedge clk);
        car_call = 0; hall_up = 0; hall_dn = 0; door_hold = 0;
        wait_idle(3000);
        rand_on = 1'b0;
        $dumpon;
        check(1'b1, "T14 uji acak selesai (golden + invarian + starvation)");

        // ---- ringkasan ----
        $display("--- cakupan ---");
        $display("  siklus IDLE=%0d MOVE_UP=%0d MOVE_DN=%0d ARRIVE=%0d OPEN=%0d CLOSE=%0d",
                 n_state[0], n_state[1], n_state[2], n_state[3], n_state[4], n_state[5]);
        $display("  pintu dibuka kembali=%0d, pintu diperpanjang=%0d, ganti arah=%0d, lewat lantai=%0d",
                 n_reopen, n_extend, n_reverse, n_passby);
        $display("  tunggu permintaan terlama=%0d siklus (batas %0d)", max_age, MAX_WAIT);
        $display("  total siklus diperiksa=%0d", cycle);
        if (errors == 0) $display("TEST PASSED");
        else             $display("TEST FAILED (%0d error)", errors);
        $finish;
    end

    // pengaman global
    initial begin
        #50_000_000;
        $display("TEST FAILED (global timeout)");
        $finish;
    end

endmodule
