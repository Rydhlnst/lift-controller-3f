// -----------------------------------------------------------------------------
// tick_gen : prescaler basis waktu untuk lift_core.
//
//  Menghasilkan pulsa `tick` selebar 1 clock setiap DIV_NORMAL clock
//  (default 10_000_000 -> 10 Hz pada 100 MHz), atau setiap DIV_FAST clock
//  saat `fast` = 1 (default 2_500_000 -> 40 Hz, mode demo 4x lebih cepat).
// -----------------------------------------------------------------------------
`timescale 1ns/1ps
module tick_gen #(
    parameter W          = 24,
    parameter DIV_NORMAL = 10_000_000,
    parameter DIV_FAST   = 2_500_000
) (
    input  wire clk,
    input  wire rst_n,
    input  wire fast,
    output reg  tick
);

    localparam [W-1:0] LAST_NORMAL = DIV_NORMAL - 1;
    localparam [W-1:0] LAST_FAST   = DIV_FAST   - 1;

    reg  [W-1:0] cnt;
    wire [W-1:0] last = fast ? LAST_FAST : LAST_NORMAL;
    // >= agar pergantian mode di tengah hitungan tidak membuat counter "lewat"
    wire         wrap = (cnt >= last);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            cnt  <= {W{1'b0}};
            tick <= 1'b0;
        end else begin
            cnt  <= wrap ? {W{1'b0}} : cnt + 1'b1;
            tick <= wrap;
        end
    end

endmodule
