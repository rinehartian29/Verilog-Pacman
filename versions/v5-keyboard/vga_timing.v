/*
 * vga_timing.v
 * 640 x 480 @ 60 Hz.  Runs on CLOCK_50 and advances one pixel whenever pix_en = 1
 * (pix_en is high every other 50 MHz clock -> 25 MHz pixel rate).
 *
 *            visible  front  sync  back   total
 * horizontal   640     16     96    48     800
 * vertical     480     10      2    33     525
 *
 * It also keeps track of which maze tile the current pixel is in.  The maze is
 * 28 x 31 tiles of 15 x 15 pixels, with its top-left corner at (XOFF, YOFF).
 * Counting tiles as the beam moves avoids dividing by 15.
 */
module vga_timing #(
    parameter [9:0] XOFF = 10'd110,   // (640 - 28*15) / 2
    parameter [9:0] YOFF = 10'd7      // (480 - 31*15) / 2
)(
    input            clk,
    input            pix_en,
    output reg [9:0] h,
    output reg [9:0] v,
    output           hsync_n,
    output           vsync_n,
    output           visible,
    output           frame_tick,  // one 50 MHz pulse per frame, at the start of vertical blank
    output reg [4:0] tcol,        // maze tile under the current pixel
    output reg [4:0] trow,
    output reg [3:0] tx,          // pixel position inside that tile (0..14)
    output reg [3:0] ty,
    output           in_maze      // 1 when the current pixel is inside the maze
);

reg mx, my;   // inside the maze horizontally / vertically

initial begin
    h = 10'd0;  v = 10'd0;
    tcol = 5'd0; trow = 5'd0; tx = 4'd0; ty = 4'd0;
    mx = 1'b0;  my = 1'b0;
end

always @(posedge clk) begin
    if (pix_en) begin
        /* ---------- pixel counters ---------- */
        if (h == 10'd799) begin
            h <= 10'd0;
            if (v == 10'd524)
                v <= 10'd0;
            else
                v <= v + 10'd1;
        end else
            h <= h + 10'd1;

        /* ---------- horizontal tile counter ---------- */
        if (h == XOFF - 10'd1) begin           // next pixel is the maze's left edge
            mx   <= 1'b1;
            tcol <= 5'd0;
            tx   <= 4'd0;
        end else if (mx) begin
            if (tx == 4'd14) begin
                tx <= 4'd0;
                if (tcol == 5'd27)
                    mx <= 1'b0;                 // past the right edge
                else
                    tcol <= tcol + 5'd1;
            end else
                tx <= tx + 4'd1;
        end

        /* ---------- vertical tile counter (steps once per line) ---------- */
        if (h == 10'd799) begin
            if (v == YOFF - 10'd1) begin       // next line is the maze's top edge
                my   <= 1'b1;
                trow <= 5'd0;
                ty   <= 4'd0;
            end else if (my) begin
                if (ty == 4'd14) begin
                    ty <= 4'd0;
                    if (trow == 5'd30)
                        my <= 1'b0;             // past the bottom edge
                    else
                        trow <= trow + 5'd1;
                end else
                    ty <= ty + 4'd1;
            end
        end
    end
end

assign hsync_n    = ~((h >= 10'd656) && (h < 10'd752));
assign vsync_n    = ~((v >= 10'd490) && (v < 10'd492));
assign visible    = (h < 10'd640) && (v < 10'd480);
assign frame_tick = pix_en && (h == 10'd0) && (v == 10'd480);
assign in_maze    = mx && my;

endmodule
