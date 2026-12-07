// -----------------------------------------------------------------------------
// debounce : sinkronisasi 2-FF + debounce untuk N masukan mekanik (tombol,
//            switch) di board FPGA.
//
//  Masukan disampel setiap STROBE_CYCLES clock (default 100_000 = 1 ms pada
//  100 MHz). Keluaran baru berubah jika 4 sampel berturut-turut bernilai sama
//  (~3-4 ms stabil), sehingga pantulan kontak tidak lolos ke core.
//  `ready` naik setelah 4 sampel pertama sejak reset (nilai keluaran valid).
// -----------------------------------------------------------------------------
`timescale 1ns/1ps
module debounce #(
    parameter N             = 1,
    parameter STROBE_CYCLES = 100_000,
    parameter CNT_W         = 17
) (
    input  wire         clk,
    input  wire         rst_n,
    input  wire [N-1:0] din,      // asinkron dari pin
    output reg  [N-1:0] dout,     // tersinkron & bersih
    output reg          ready
);

    // ---------- sinkronizer 2 flip-flop ----------
    (* ASYNC_REG = "TRUE" *) reg [N-1:0] sync0;
    (* ASYNC_REG = "TRUE" *) reg [N-1:0] sync1;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            sync0 <= {N{1'b0}};
            sync1 <= {N{1'b0}};
        end else begin
            sync0 <= din;
            sync1 <= sync0;
        end
    end

    // ---------- strobe sampling ----------
    localparam [CNT_W-1:0] STROBE_LAST = STROBE_CYCLES - 1;

    reg [CNT_W-1:0] div;
    wire            strobe = (div == STROBE_LAST);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)      div <= {CNT_W{1'b0}};
        else if (strobe) div <= {CNT_W{1'b0}};
        else             div <= div + 1'b1;
    end

    // ---------- riwayat 3 sampel + sampel baru ----------
    reg [N-1:0] h0, h1, h2;
    reg [1:0]   n_samp;

    wire [N-1:0] all1 =   sync1 &  h0 &  h1 &  h2;
    wire [N-1:0] all0 = ~(sync1 |  h0 |  h1 |  h2);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            h0     <= {N{1'b0}};
            h1     <= {N{1'b0}};
            h2     <= {N{1'b0}};
            dout   <= {N{1'b0}};
            n_samp <= 2'd0;
            ready  <= 1'b0;
        end else if (strobe) begin
            h2 <= h1;
            h1 <= h0;
            h0 <= sync1;
            if (n_samp == 2'd3) begin
                ready <= 1'b1;
                dout  <= (dout | all1) & ~all0;
            end else begin
                n_samp <= n_samp + 2'd1;
            end
        end
    end

endmodule
