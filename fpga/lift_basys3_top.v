// -----------------------------------------------------------------------------
// lift_basys3_top : wrapper board Digilent Basys 3 (Artix-7 xc7a35tcpg236-1)
//                   untuk lift_core.
//
//  Core di src/ dipakai apa adanya; wrapper ini hanya menambahkan hal yang
//  khusus board: reset + power-on reset, sinkronisasi & debounce tombol /
//  switch, prescaler tick, dan tampilan LED + seven-segment.
//
//  Pemetaan (lantai ditampilkan 1..3 = lantai core 0..2):
//    btnD / btnC / btnU : tombol kabin lantai 1 / 2 / 3 (ditahan = ditekan)
//    btnL               : tombol buka pintu (door_hold)
//    btnR               : reset
//    SW0 / SW1          : panggilan NAIK lantai 1 / 2   (geser = tekan sekali)
//    SW2 / SW3          : panggilan TURUN lantai 2 / 3  (geser = tekan sekali)
//    SW15               : mode demo cepat (tick 40 Hz, normal 10 Hz)
//
//    LD0 / LD1          : lampu panggilan naik lantai 1 / 2
//    LD2 / LD3          : lampu panggilan turun lantai 2 / 3
//    LD4 / LD5 / LD6    : lampu panggilan kabin lantai 1 / 2 / 3
//    LD9..LD7           : state FSM (biner)
//    LD10 / LD11        : pintu menutup / pintu terbuka
//    LD12 / LD13        : motor turun / motor naik
//    LD14               : arah layanan naik
//    LD15               : mode cepat aktif
//
//    7-segment (kiri -> kanan): [pintu][pintu][arah][lantai]
//      pintu : "OP" terbuka, "CL" menutup, kosong bila tertutup
//      arah  : "U" motor naik, "d" motor turun, "-" diam
//      lantai: 1 / 2 / 3
// -----------------------------------------------------------------------------
`timescale 1ns/1ps
module lift_basys3_top #(
    // debounce: sampel tiap 1 ms
    parameter STROBE_CYCLES    = 100_000,
    parameter STROBE_W         = 17,
    // tick: 10 Hz normal, 40 Hz mode cepat (clock 100 MHz)
    parameter TICK_W           = 24,
    parameter TICK_DIV_NORMAL  = 10_000_000,
    parameter TICK_DIV_FAST    = 2_500_000,
    // seven-segment refresh
    parameter REFRESH_W        = 18,
    // waktu lift (dalam tick): 2 s jalan / lantai, 3 s pintu buka, 1 s menutup
    parameter TRAVEL_TICKS     = 20,
    parameter DOOR_OPEN_TICKS  = 30,
    parameter DOOR_CLOSE_TICKS = 10
) (
    input  wire        clk,      // 100 MHz
    input  wire        btnC,
    input  wire        btnU,
    input  wire        btnL,
    input  wire        btnR,
    input  wire        btnD,
    /* verilator lint_off UNUSEDSIGNAL */
    input  wire [15:0] sw,       // hanya SW0..SW3 dan SW15 yang dipakai
    /* verilator lint_on UNUSEDSIGNAL */
    output wire [15:0] led,
    output wire [6:0]  seg,
    output wire        dp,
    output wire [3:0]  an
);

    // ------------------------------------------------------------------
    // Reset: tombol btnR (assert asinkron, deassert sinkron) + power-on
    // reset dari nilai awal flip-flop setelah konfigurasi FPGA.
    // ------------------------------------------------------------------
    (* ASYNC_REG = "TRUE" *) reg [1:0] rst_sync = 2'b00;

    always @(posedge clk or posedge btnR) begin
        if (btnR) rst_sync <= 2'b00;
        else      rst_sync <= {rst_sync[0], 1'b1};
    end

    wire rst_n = rst_sync[1];

    // ------------------------------------------------------------------
    // Debounce tombol dan switch
    // ------------------------------------------------------------------
    // Satu debouncer untuk 9 masukan (berbagi counter sampling).
    // Keluaran tombol bernilai 0 sampai valid; 0 berarti "tidak ditekan".
    wire [3:0] btn_d;   // {btnL, btnU, btnC, btnD}
    wire [4:0] sw_d;    // {SW15, SW3, SW2, SW1, SW0}
    wire       sw_ready;

    debounce #(
        .N(9), .STROBE_CYCLES(STROBE_CYCLES), .CNT_W(STROBE_W)
    ) u_db (
        .clk(clk), .rst_n(rst_n),
        .din({sw[15], sw[3:0], btnL, btnU, btnC, btnD}),
        .dout({sw_d, btn_d}), .ready(sw_ready)
    );

    // Switch hall: setiap perubahan posisi (ke arah mana pun) = satu
    // tekanan tombol selama 1 clock. `arm` menunda deteksi sampai nilai
    // debounce valid, sehingga posisi switch saat power-on/reset tidak
    // dianggap sebagai panggilan.
    reg [3:0] hall_sw_q;
    reg       arm;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            hall_sw_q <= 4'b0000;
            arm       <= 1'b0;
        end else begin
            hall_sw_q <= sw_d[3:0];
            arm       <= sw_ready;
        end
    end

    wire [3:0] hall_evt = arm ? (sw_d[3:0] ^ hall_sw_q) : 4'b0000;
    wire       fast     = sw_d[4];

    // ------------------------------------------------------------------
    // Basis waktu
    // ------------------------------------------------------------------
    wire tick;

    tick_gen #(
        .W(TICK_W), .DIV_NORMAL(TICK_DIV_NORMAL), .DIV_FAST(TICK_DIV_FAST)
    ) u_tick (
        .clk(clk), .rst_n(rst_n), .fast(fast), .tick(tick)
    );

    // ------------------------------------------------------------------
    // Core lift (portabel, sama dengan yang dipakai untuk ASIC)
    // ------------------------------------------------------------------
    wire [1:0] floor;
    wire       dir_up, motor_up, motor_dn, door_open, door_closing;
    wire [2:0] car_lamp, state_dbg;
    wire [1:0] up_lamp, dn_lamp;

    lift_core #(
        .TMR_W            (5),
        .TRAVEL_TICKS     (TRAVEL_TICKS),
        .DOOR_OPEN_TICKS  (DOOR_OPEN_TICKS),
        .DOOR_CLOSE_TICKS (DOOR_CLOSE_TICKS)
    ) u_core (
        .clk          (clk),
        .rst_n        (rst_n),
        .tick         (tick),
        .car_call     (btn_d[2:0]),      // {btnU, btnC, btnD} = lantai 3,2,1
        .hall_up      (hall_evt[1:0]),   // SW1, SW0
        .hall_dn      (hall_evt[3:2]),   // SW3, SW2
        .door_hold    (btn_d[3]),        // btnL
        .floor        (floor),
        .dir_up       (dir_up),
        .motor_up     (motor_up),
        .motor_dn     (motor_dn),
        .door_open    (door_open),
        .door_closing (door_closing),
        .car_lamp     (car_lamp),
        .up_lamp      (up_lamp),
        .dn_lamp      (dn_lamp),
        .state_dbg    (state_dbg)
    );

    // ------------------------------------------------------------------
    // LED
    // ------------------------------------------------------------------
    assign led[1:0]   = up_lamp;
    assign led[3:2]   = dn_lamp;
    assign led[6:4]   = car_lamp;
    assign led[9:7]   = state_dbg;
    assign led[10]    = door_closing;
    assign led[11]    = door_open;
    assign led[12]    = motor_dn;
    assign led[13]    = motor_up;
    assign led[14]    = dir_up;
    assign led[15]    = fast;

    // ------------------------------------------------------------------
    // Seven-segment: pola {g,f,e,d,c,b,a}, aktif tinggi
    // ------------------------------------------------------------------
    localparam [6:0] CH_1     = 7'h06,
                     CH_2     = 7'h5B,
                     CH_3     = 7'h4F,
                     CH_O     = 7'h3F,
                     CH_P     = 7'h73,
                     CH_C     = 7'h39,
                     CH_L     = 7'h38,
                     CH_U     = 7'h3E,
                     CH_d     = 7'h5E,
                     CH_DASH  = 7'h40,
                     CH_BLANK = 7'h00;

    reg [6:0] d_floor, d_dir, d_door_hi, d_door_lo;

    always @* begin
        case (floor)
            2'd0:    d_floor = CH_1;
            2'd1:    d_floor = CH_2;
            2'd2:    d_floor = CH_3;
            default: d_floor = CH_DASH;
        endcase

        if (motor_up)      d_dir = CH_U;
        else if (motor_dn) d_dir = CH_d;
        else               d_dir = CH_DASH;

        if (door_open) begin
            d_door_hi = CH_O; d_door_lo = CH_P;
        end else if (door_closing) begin
            d_door_hi = CH_C; d_door_lo = CH_L;
        end else begin
            d_door_hi = CH_BLANK; d_door_lo = CH_BLANK;
        end
    end

    sevenseg_mux #(
        .REFRESH_W(REFRESH_W)
    ) u_7seg (
        .clk(clk), .rst_n(rst_n),
        .dig0(d_floor), .dig1(d_dir), .dig2(d_door_lo), .dig3(d_door_hi),
        .seg(seg), .an(an)
    );

    assign dp = 1'b1;   // titik desimal mati

endmodule
