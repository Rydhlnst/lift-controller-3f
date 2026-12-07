// -----------------------------------------------------------------------------
// sevenseg_mux : driver 4 digit seven-segment multiplex (anoda & katoda aktif
//                rendah, seperti Basys 3).
//
//  Tiap digit menerima pola segmen {g,f,e,d,c,b,a} aktif tinggi; modul ini
//  memilih digit bergiliran setiap 2^(REFRESH_W-2) clock (default 2^16 =
//  0,65 ms per digit pada 100 MHz, ~380 Hz satu putaran, tanpa kedip).
// -----------------------------------------------------------------------------
`timescale 1ns/1ps
module sevenseg_mux #(
    parameter REFRESH_W = 18
) (
    input  wire       clk,
    input  wire       rst_n,
    input  wire [6:0] dig0,   // paling kanan (an[0])
    input  wire [6:0] dig1,
    input  wire [6:0] dig2,
    input  wire [6:0] dig3,   // paling kiri  (an[3])
    output reg  [6:0] seg,    // seg[0] = a ... seg[6] = g, aktif rendah
    output reg  [3:0] an      // aktif rendah
);

    reg [REFRESH_W-1:0] cnt;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) cnt <= {REFRESH_W{1'b0}};
        else        cnt <= cnt + 1'b1;
    end

    wire [1:0] sel = cnt[REFRESH_W-1:REFRESH_W-2];

    // keluaran diregister agar bebas glitch di pin
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            seg <= 7'h7F;
            an  <= 4'hF;
        end else begin
            case (sel)
                2'd0: begin seg <= ~dig0; an <= 4'b1110; end
                2'd1: begin seg <= ~dig1; an <= 4'b1101; end
                2'd2: begin seg <= ~dig2; an <= 4'b1011; end
                default: begin seg <= ~dig3; an <= 4'b0111; end
            endcase
        end
    end

endmodule
