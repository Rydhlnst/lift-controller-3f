// -----------------------------------------------------------------------------
// tb_lift_basys3 : testbench self-checking untuk wrapper FPGA lift_basys3_top.
//
//  Parameter waktu diperkecil (debounce, prescaler, refresh 7-seg) agar
//  simulasi cepat; logika wrapper dan core sama dengan yang disintesis.
//
//  Yang dicek:
//   F1  switch yang sudah ON saat power-on tidak dianggap panggilan
//   F2  tombol kabin dengan bouncing -> tepat 1 tekanan bersih, lift tiba
//   F3  tampilan 7-segment (lantai, arah, status pintu) dan multiplex anoda
//   F4  switch hall dengan bouncing -> tepat 1 panggilan, dilayani
//   F5  btnL (buka pintu) membuka & menahan pintu saat lift diam
//   F6  SW15 mode cepat mengubah periode tick
//   F7  btnR reset di tengah perjalanan
//   +   setiap siklus: LED sesuai sinyal core, tepat satu anoda aktif
// -----------------------------------------------------------------------------
`timescale 1ns/1ps
module tb_lift_basys3;

    localparam STROBE = 4;      // debounce sample tiap 4 clock
    localparam DIV_N  = 8;      // tick normal tiap 8 clock
    localparam DIV_F  = 2;      // tick cepat  tiap 2 clock
    // T_CLOSE dibuat 5 tick (40 clock) agar fase menutup lebih panjang dari
    // satu putaran refresh 7-seg (18 clock) dan tampilan "CL" sempat terbaca.
    localparam TRAVEL = 4, T_OPEN = 3, T_CLOSE = 5;

    localparam [6:0] CH_1 = 7'h06, CH_2 = 7'h5B, CH_3 = 7'h4F, CH_O = 7'h3F,
                     CH_P = 7'h73, CH_C = 7'h39, CH_L = 7'h38, CH_U = 7'h3E,
                     CH_d = 7'h5E, CH_DASH = 7'h40, CH_BLANK = 7'h00;

    reg         clk = 1'b0;
    reg  [4:0]  b   = 5'b0;          // {btnR, btnL, btnU, btnC, btnD}
    reg  [15:0] sw  = 16'h0000;
    wire [15:0] led;
    wire [6:0]  seg;
    wire        dp;
    wire [3:0]  an;

    lift_basys3_top #(
        .STROBE_CYCLES(STROBE), .STROBE_W(3),
        .TICK_W(4), .TICK_DIV_NORMAL(DIV_N), .TICK_DIV_FAST(DIV_F),
        .REFRESH_W(4),
        .TRAVEL_TICKS(TRAVEL), .DOOR_OPEN_TICKS(T_OPEN), .DOOR_CLOSE_TICKS(T_CLOSE)
    ) dut (
        .clk(clk),
        .btnD(b[0]), .btnC(b[1]), .btnU(b[2]), .btnL(b[3]), .btnR(b[4]),
        .sw(sw), .led(led), .seg(seg), .dp(dp), .an(an)
    );

    always #5 clk = ~clk;

    // ---------------- error ----------------
    integer errors = 0;

    task fail(input [8*80-1:0] msg);
        begin
            errors = errors + 1;
            if (errors <= 20) $display("[%0t] ERROR: %0s", $time, msg);
        end
    endtask

    task check(input cond, input [8*80-1:0] name);
        begin
            if (cond) $display("  [PASS] %0s", name);
            else begin
                fail("pengecekan gagal");
                $display("  [FAIL] %0s", name);
            end
        end
    endtask

    // ---------------- monitor setiap siklus ----------------
    wire        rst_n = dut.rst_n;
    wire [15:0] led_exp = {dut.fast, dut.dir_up, dut.motor_up, dut.motor_dn,
                           dut.door_open, dut.door_closing, dut.state_dbg,
                           dut.car_lamp, dut.dn_lamp, dut.up_lamp};

    reg  [6:0] digit [0:3];          // pola terakhir per digit (aktif tinggi)
    integer    car_edges = 0, hall_events = 0;
    reg  [2:0] car_q = 3'b000;

    always @(negedge clk) if (rst_n) begin
        if (led !== led_exp)                         fail("LED tidak sesuai sinyal core");
        if (dp !== 1'b1)                             fail("titik desimal menyala");
        if (an != 4'b1110 && an != 4'b1101 && an != 4'b1011 &&
            an != 4'b0111 && an != 4'b1111)          fail("lebih dari satu anoda aktif");
        case (an)
            4'b1110: digit[0] = ~seg;
            4'b1101: digit[1] = ~seg;
            4'b1011: digit[2] = ~seg;
            4'b0111: digit[3] = ~seg;
            default: ;
        endcase
        // hitung tekanan bersih (naik 0->1) tombol kabin dan event hall
        car_edges   = car_edges + ((dut.btn_d[0] & ~car_q[0]) + (dut.btn_d[1] & ~car_q[1])
                                 + (dut.btn_d[2] & ~car_q[2]));
        car_q       = dut.btn_d[2:0];
        hall_events = hall_events + dut.hall_evt[0] + dut.hall_evt[1]
                                  + dut.hall_evt[2] + dut.hall_evt[3];
    end

    // ---------------- stimulus helper ----------------
    integer seed = 7;
    integer i, t, n, t0, t1;

    task wait_cycles(input integer k);
        begin
            for (i = 0; i < k; i = i + 1) @(negedge clk);
        end
    endtask

    // ubah tombol ke `val` dengan pantulan kontak acak selama 7 siklus
    task bounce_btn(input integer idx, input val);
        integer k;
        begin
            for (k = 0; k < 7; k = k + 1) begin
                @(negedge clk);
                b[idx] = $random(seed);
            end
            @(negedge clk);
            b[idx] = val;
        end
    endtask

    task bounce_sw(input integer idx, input val);
        integer k;
        begin
            for (k = 0; k < 7; k = k + 1) begin
                @(negedge clk);
                sw[idx] = $random(seed);
            end
            @(negedge clk);
            sw[idx] = val;
        end
    endtask

    // tekan tombol (dengan pantulan), tahan `hold` siklus, lepas (dengan pantulan)
    task press_btn(input integer idx, input integer hold);
        begin
            bounce_btn(idx, 1'b1);
            wait_cycles(hold);
            bounce_btn(idx, 1'b0);
        end
    endtask

    // tunggu sampai pintu terbuka di lantai core `f`
    task wait_door(input integer f, input integer timeout);
        begin
            t = 0;
            while (!(dut.door_open && dut.floor == f) && t < timeout) begin
                @(negedge clk); t = t + 1;
            end
            if (t >= timeout) fail("timeout menunggu pintu terbuka");
        end
    endtask

    task wait_idle(input integer timeout);
        begin
            t = 0;
            while (!(dut.state_dbg == 3'd0 && dut.car_lamp == 0 &&
                     dut.up_lamp == 0 && dut.dn_lamp == 0) && t < timeout) begin
                @(negedge clk); t = t + 1;
            end
            if (t >= timeout) fail("timeout menunggu IDLE");
        end
    endtask

    // satu putaran multiplex penuh agar semua digit diperbarui
    task refresh;
        wait_cycles(4 * 4 + 2);
    endtask

    // ---------------- urutan uji ----------------
    initial begin
        $dumpfile("tb/waves/tb_lift_basys3.vcd");
        $dumpvars(0, tb_lift_basys3);
        $display("=== tb_lift_basys3 : wrapper Basys 3 ===");

        // ---- F1: SW0 & SW3 sudah ON saat power-on ----
        sw[0] = 1'b1; sw[3] = 1'b1;
        b[4]  = 1'b1;                 // tahan reset sebentar
        wait_cycles(5);
        b[4]  = 1'b0;
        wait_cycles(60);              // debounce siap + beberapa sampel
        check(dut.arm === 1'b1, "F1 wrapper siap setelah reset");
        check(hall_events == 0 && dut.up_lamp == 0 && dut.dn_lamp == 0,
              "F1 switch ON saat power-on tidak membuat panggilan");
        refresh;
        check(digit[0] == CH_1 && digit[1] == CH_DASH &&
              digit[2] == CH_BLANK && digit[3] == CH_BLANK,
              "F1 7-seg awal: lantai 1, diam, pintu tertutup");

        // ---- F2: tombol kabin lantai 3 (btnU) dengan bouncing ----
        car_edges = 0;
        press_btn(2, 30);
        check(car_edges == 1, "F2 bouncing tombol -> tepat 1 tekanan bersih");
        check(led[6] == 1'b1 || dut.floor != 0, "F2 LD6 (kabin lantai 3) menyala");
        // saat bergerak naik, digit arah = U
        t = 0;
        while (!dut.motor_up && t < 300) begin @(negedge clk); t = t + 1; end
        refresh;
        check(digit[1] == CH_U && led[13] == 1'b1, "F3 7-seg arah 'U' & LD13 saat motor naik");
        wait_door(2, 1500);
        refresh;
        check(digit[0] == CH_3 && digit[3] == CH_O && digit[2] == CH_P,
              "F3 7-seg di lantai 3: '3' dan pintu 'OP'");
        t = 0;
        while (!dut.door_closing && t < 500) begin @(negedge clk); t = t + 1; end
        refresh;
        check(digit[3] == CH_C && digit[2] == CH_L, "F3 7-seg pintu menutup 'CL'");
        wait_idle(1500);
        check(dut.floor == 2 && led[6] == 1'b0, "F2 tiba di lantai 3, LD6 padam");

        // ---- F4: SW0 (naik lantai 1) digeser OFF dengan bouncing ----
        hall_events = 0;
        bounce_sw(0, 1'b0);
        wait_cycles(30);
        check(hall_events == 1, "F4 bouncing switch -> tepat 1 panggilan hall");
        check(led[0] == 1'b1, "F4 LD0 (naik lantai 1) menyala");
        t = 0;
        while (!dut.motor_dn && t < 300) begin @(negedge clk); t = t + 1; end
        refresh;
        check(digit[1] == CH_d, "F4 7-seg arah 'd' saat motor turun");
        wait_door(0, 2000);
        wait_idle(1500);
        check(dut.floor == 0 && led[0] == 1'b0, "F4 tiba di lantai 1, LD0 padam");
        refresh;
        check(digit[0] == CH_1, "F4 7-seg kembali '1'");

        // ---- F5: btnL (buka pintu) saat lift diam ----
        bounce_btn(3, 1'b1);          // tekan & tahan buka pintu
        wait_door(0, 100);
        check(dut.door_open && !dut.motor_up && !dut.motor_dn,
              "F5 btnL membuka pintu saat lift diam");
        n = 0;
        for (i = 0; i < 400; i = i + 1) begin
            @(negedge clk);
            if (dut.door_open) n = n + 1;
        end
        check(n == 400, "F5 pintu tetap terbuka selama btnL ditahan");
        bounce_btn(3, 1'b0);
        wait_idle(600);
        check(!dut.door_open && !dut.door_closing, "F5 pintu menutup setelah btnL dilepas");

        // ---- F6: SW15 mode cepat ----
        while (!dut.tick) @(negedge clk);
        @(negedge clk); t0 = 1;
        while (!dut.tick) begin @(negedge clk); t0 = t0 + 1; end
        bounce_sw(15, 1'b1);
        wait_cycles(40);
        check(led[15] == 1'b1, "F6 LD15 menyala saat SW15 ON");
        while (!dut.tick) @(negedge clk);
        @(negedge clk); t1 = 1;
        while (!dut.tick) begin @(negedge clk); t1 = t1 + 1; end
        check(t0 == DIV_N && t1 == DIV_F, "F6 periode tick: normal 8 clock, cepat 2 clock");
        bounce_sw(15, 1'b0);
        wait_cycles(40);

        // ---- F7: btnR reset di tengah perjalanan ----
        press_btn(2, 10);
        t = 0;
        while (!(dut.motor_up && dut.floor == 1) && t < 1000) begin @(negedge clk); t = t + 1; end
        check(dut.motor_up, "F7 lift sedang naik sebelum reset");
        @(negedge clk); b[4] = 1'b1;
        #2 check(dut.rst_n == 1'b0, "F7 btnR langsung meng-assert reset (asinkron)");
        wait_cycles(5);
        b[4] = 1'b0;
        wait_cycles(60);
        check(dut.floor == 0 && dut.state_dbg == 3'd0 && led[6:0] == 7'b0,
              "F7 setelah reset: lantai 1, IDLE, semua lampu padam");
        check(hall_events == 1, "F7 posisi switch tidak memicu panggilan setelah reset");

        if (errors == 0) $display("TEST PASSED");
        else             $display("TEST FAILED (%0d error)", errors);
        $finish;
    end

    initial begin
        #2_000_000;
        $display("TEST FAILED (global timeout)");
        $finish;
    end

endmodule
