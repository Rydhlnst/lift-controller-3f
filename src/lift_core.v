// -----------------------------------------------------------------------------
// lift_core : Digital core pengendali lift 3 lantai dengan penjadwalan
//             permintaan berbasis FSM (algoritma collective / SCAN).
//
//  Core ini portabel (Verilog-2005, tanpa primitif vendor) dan dipakai apa
//  adanya untuk FPGA (dibungkus wrapper di fpga/) maupun ASIC (LibreLane).
//
//  Hierarki:
//    lift_core
//     |-- u_req   : lift_req_reg  (datapath: latch permintaan)
//     |-- u_sched : lift_sched    (datapath: logika penjadwalan, kombinasional)
//     |-- u_tmr   : lift_timer    (datapath: penghitung tick)
//     `-- u_ctrl  : lift_ctrl     (control : FSM + register lantai & arah)
//
//  Asumsi antarmuka:
//    - Semua masukan sudah sinkron terhadap `clk` dan bebas bouncing
//      (sinkronisasi + debounce tombol fisik dilakukan di wrapper FPGA).
//    - `tick` adalah pulsa enable 1 siklus sebagai basis waktu. Di FPGA
//      dibangkitkan prescaler (mis. 10 Hz); untuk ASIC/simulasi boleh
//      diikat 1 sehingga satu tick = satu siklus clock.
//    - Waktu tempuh 1 lantai, pintu terbuka, dan pintu menutup diukur dalam
//      tick (parameter *_TICKS, 1 .. 2^TMR_W).
//    - Posisi lift dimodelkan oleh timer perjalanan (tanpa sensor lantai).
// -----------------------------------------------------------------------------
`timescale 1ns/1ps
module lift_core #(
    parameter TMR_W            = 5,
    parameter TRAVEL_TICKS     = 20,  // tick per perpindahan 1 lantai
    parameter DOOR_OPEN_TICKS  = 30,  // tick pintu terbuka
    parameter DOOR_CLOSE_TICKS = 10   // tick pintu menutup
) (
    input  wire       clk,
    input  wire       rst_n,        // reset asinkron, aktif rendah
    input  wire       tick,         // enable basis waktu
    input  wire [2:0] car_call,     // tombol kabin lantai 0..2
    input  wire [1:0] hall_up,      // tombol hall NAIK  lantai 0..1
    input  wire [1:0] hall_dn,      // tombol hall TURUN lantai 1..2 (bit0 = lantai 1)
    input  wire       door_hold,    // tombol buka pintu / sensor halangan
    output wire [1:0] floor,        // posisi lantai saat ini (0..2)
    output wire       dir_up,       // arah layanan: 1 naik, 0 turun
    output wire       motor_up,
    output wire       motor_dn,
    output wire       door_open,
    output wire       door_closing,
    output wire [2:0] car_lamp,     // lampu permintaan kabin
    output wire [1:0] up_lamp,      // lampu hall naik  lantai 0..1
    output wire [1:0] dn_lamp,      // lampu hall turun lantai 1..2
    output wire [2:0] state_dbg     // state FSM (debug / LED)
);

    wire [2:0]       car_q, up_q, dn_q;
    wire             eff_dir, serve_here, go_ahead, press_here;
    wire             svc, tmr_clr, tmr_done;
    wire [TMR_W-1:0] tmr_lim;
    wire             dir;

    lift_req_reg u_req (
        .clk      (clk),
        .rst_n    (rst_n),
        .car_call (car_call),
        .hall_up  (hall_up),
        .hall_dn  (hall_dn),
        .svc      (svc),
        .floor    (floor),
        .dir      (dir),
        .car_q    (car_q),
        .up_q     (up_q),
        .dn_q     (dn_q)
    );

    lift_sched u_sched (
        .floor      (floor),
        .dir        (dir),
        .car_q      (car_q),
        .up_q       (up_q),
        .dn_q       (dn_q),
        .car_call   (car_call),
        .hall_up    (hall_up),
        .hall_dn    (hall_dn),
        .eff_dir    (eff_dir),
        .serve_here (serve_here),
        .go_ahead   (go_ahead),
        .press_here (press_here)
    );

    lift_timer #(
        .W (TMR_W)
    ) u_tmr (
        .clk   (clk),
        .rst_n (rst_n),
        .clr   (tmr_clr),
        .tick  (tick),
        .lim   (tmr_lim),
        .done  (tmr_done)
    );

    lift_ctrl #(
        .TMR_W            (TMR_W),
        .TRAVEL_TICKS     (TRAVEL_TICKS),
        .DOOR_OPEN_TICKS  (DOOR_OPEN_TICKS),
        .DOOR_CLOSE_TICKS (DOOR_CLOSE_TICKS)
    ) u_ctrl (
        .clk          (clk),
        .rst_n        (rst_n),
        .eff_dir      (eff_dir),
        .serve_here   (serve_here),
        .go_ahead     (go_ahead),
        .press_here   (press_here),
        .door_hold    (door_hold),
        .tmr_done     (tmr_done),
        .state        (state_dbg),
        .floor        (floor),
        .dir          (dir),
        .tmr_clr      (tmr_clr),
        .tmr_lim      (tmr_lim),
        .svc          (svc),
        .motor_up     (motor_up),
        .motor_dn     (motor_dn),
        .door_open    (door_open),
        .door_closing (door_closing)
    );

    assign dir_up   = dir;
    assign car_lamp = car_q;
    assign up_lamp  = up_q[1:0];
    assign dn_lamp  = dn_q[2:1];

endmodule
