// -----------------------------------------------------------------------------
// lift_sched : logika penjadwalan permintaan (kombinasional).  [DATAPATH]
//
//  Algoritma collective / SCAN ("elevator algorithm"):
//    1. Selama masih ada permintaan di depan arah saat ini, arah dipertahankan.
//    2. Lift berhenti di lantai jika ada panggilan kabin, atau panggilan hall
//       yang SEARAH dengan arah layanan.
//    3. Jika tidak ada lagi permintaan di depan, arah dibalik (bila ada
//       permintaan di belakang).
//
//  Keluaran:
//    eff_dir    : arah layanan efektif di lantai ini (1 = naik)
//    serve_here : ada permintaan yang harus dilayani di lantai ini (buka pintu)
//    go_ahead   : ada permintaan di depan eff_dir (lift harus bergerak)
//    press_here : tombol untuk lantai ini & arah `dir` ditekan sekarang
//                 (dipakai untuk memperpanjang / membuka kembali pintu)
// -----------------------------------------------------------------------------
`timescale 1ns/1ps
module lift_sched (
    input  wire [1:0] floor,
    input  wire       dir,
    input  wire [2:0] car_q,
    input  wire [2:0] up_q,
    input  wire [2:0] dn_q,
    input  wire [2:0] car_call,
    input  wire [1:0] hall_up,
    input  wire [1:0] hall_dn,
    output wire       eff_dir,
    output wire       serve_here,
    output wire       go_ahead,
    output wire       press_here
);

    reg [2:0] here, m_above, m_below;

    always @* begin
        case (floor)
            2'd0:    begin here = 3'b001; m_above = 3'b110; m_below = 3'b000; end
            2'd1:    begin here = 3'b010; m_above = 3'b100; m_below = 3'b001; end
            2'd2:    begin here = 3'b100; m_above = 3'b000; m_below = 3'b011; end
            default: begin here = 3'b000; m_above = 3'b000; m_below = 3'b000; end
        endcase
    end

    wire [2:0] all_q    = car_q | up_q | dn_q;
    wire       above    = |(all_q & m_above);
    wire       below    = |(all_q & m_below);
    wire       car_here = |(car_q & here);
    wire       up_here  = |(up_q  & here);
    wire       dn_here  = |(dn_q  & here);

    // Ada alasan untuk berangkat/melayani ke arah naik atau turun.
    wire want_up = above | up_here;
    wire want_dn = below | dn_here;

    // Arah sekarang dipertahankan bila masih ada yang diinginkan ke arah itu,
    // dibalik bila hanya arah sebaliknya yang diinginkan, tetap bila kosong.
    assign eff_dir    = dir ? (want_up | ~want_dn) : (want_up & ~want_dn);
    assign serve_here = car_here | (eff_dir ? up_here : dn_here);
    assign go_ahead   = eff_dir ? above : below;

    wire press_car = |(car_call & here);
    wire press_up  = |({1'b0, hall_up} & here);
    wire press_dn  = |({hall_dn, 1'b0} & here);
    assign press_here = press_car | (dir ? press_up : press_dn);

endmodule
