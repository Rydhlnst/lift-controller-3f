// -----------------------------------------------------------------------------
// lift_timer : penghitung tick untuk state bertimer (jalan antar lantai,
//              pintu terbuka, pintu menutup).               [DATAPATH]
//
//  - `clr`  : mulai ulang hitungan (dipicu FSM saat masuk state / perpanjang).
//  - `tick` : enable basis waktu (1 siklus clock per tick).
//  - `lim`  : jumlah tick yang dibutuhkan dikurangi satu.
//  - `done` : aktif pada tick ke-(lim+1) sejak clr terakhir.
// -----------------------------------------------------------------------------
`timescale 1ns/1ps
module lift_timer #(
    parameter W = 5
) (
    input  wire         clk,
    input  wire         rst_n,
    input  wire         clr,
    input  wire         tick,
    input  wire [W-1:0] lim,
    output wire         done
);

    reg [W-1:0] cnt;

    assign done = tick && (cnt >= lim);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            cnt <= {W{1'b0}};
        else if (clr)
            cnt <= {W{1'b0}};
        else if (tick && !done)
            cnt <= cnt + 1'b1;
    end

endmodule
