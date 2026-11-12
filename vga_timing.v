/*
 * vga_timing.v
 * 640 x 480 @ 60 Hz.  Runs on CLOCK_50 and advances one pixel whenever pix_en = 1
 * (pix_en is high every other 50 MHz clock -> 25 MHz pixel rate).
 *
 *            visible  front  sync  back   total
 * horizontal   640     16     96    48     800
 * vertical     480     10      2    33     525
 */
module vga_timing (
    input            clk,
    input            pix_en,
    output reg [9:0] h,
    output reg [9:0] v,
    output           hsync_n,
    output           vsync_n,
    output           visible,
    output           frame_tick   // one 50 MHz pulse per frame, at the start of vertical blank
);

always @(posedge clk) begin
    if (pix_en) begin
        if (h == 10'd799) begin
            h <= 10'd0;
            if (v == 10'd524) v <= 10'd0;
            else              v <= v + 10'd1;
        end else
            h <= h + 10'd1;
    end
end

initial begin
    h = 10'd0;
    v = 10'd0;
end

assign hsync_n    = ~((h >= 10'd656) && (h < 10'd752));
assign vsync_n    = ~((v >= 10'd490) && (v < 10'd492));
assign visible    = (h < 10'd640) && (v < 10'd480);
assign frame_tick = pix_en && (h == 10'd0) && (v == 10'd480);

endmodule
