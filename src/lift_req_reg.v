// -----------------------------------------------------------------------------
// lift_req_reg : register permintaan (request latch).        [DATAPATH]
//
//  Tombol ditahan sebagai permintaan sampai dilayani. Permintaan di lantai
//  saat ini dihapus selama pintu terbuka (`svc`):
//    - panggilan kabin (car) lantai ini selalu dihapus,
//    - panggilan hall hanya yang searah dengan arah layanan `dir`.
//  Jika set dan clear terjadi bersamaan, clear menang (pintu memang sedang
//  terbuka di lantai itu).
//
//  Pemetaan bit (indeks = nomor lantai 0..2):
//    car_q[2:0] : panggilan dari dalam kabin
//    up_q[2:0]  : panggilan naik  (bit 2 selalu 0, lantai 2 tidak punya tombol naik)
//    dn_q[2:0]  : panggilan turun (bit 0 selalu 0, lantai 0 tidak punya tombol turun)
// -----------------------------------------------------------------------------
`timescale 1ns/1ps
module lift_req_reg (
    input  wire       clk,
    input  wire       rst_n,
    input  wire [2:0] car_call,  // tombol kabin lantai 0..2
    input  wire [1:0] hall_up,   // tombol naik di lantai 0..1
    input  wire [1:0] hall_dn,   // tombol turun di lantai 1..2 (bit0 = lantai 1)
    input  wire       svc,       // FSM sedang melayani lantai ini (pintu terbuka)
    input  wire [1:0] floor,
    input  wire       dir,       // 1 = naik, 0 = turun
    output reg  [2:0] car_q,
    output wire [2:0] up_q,
    output wire [2:0] dn_q
);

    reg [2:0] here;

    always @* begin
        case (floor)
            2'd0:    here = 3'b001;
            2'd1:    here = 3'b010;
            2'd2:    here = 3'b100;
            default: here = 3'b000;
        endcase
    end

    wire [2:0] clr_car = svc           ? here      : 3'b000;
    wire [1:0] clr_up  = (svc &&  dir) ? here[1:0] : 2'b00;   // lantai 0..1
    wire [1:0] clr_dn  = (svc && !dir) ? here[2:1] : 2'b00;   // lantai 1..2

    // Hanya bit yang benar-benar ada yang disimpan di flip-flop
    // (7 FF: 3 kabin + 2 naik + 2 turun).
    reg [1:0] up_r, dn_r;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            car_q <= 3'b000;
            up_r  <= 2'b00;
            dn_r  <= 2'b00;
        end else begin
            car_q <= (car_q | car_call) & ~clr_car;
            up_r  <= (up_r  | hall_up)  & ~clr_up;
            dn_r  <= (dn_r  | hall_dn)  & ~clr_dn;
        end
    end

    assign up_q = {1'b0, up_r};
    assign dn_q = {dn_r, 1'b0};

endmodule
