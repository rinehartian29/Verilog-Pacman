/*
 * renderer.v
 * Purely combinational: given the pixel being drawn and the game state,
 * output the 24-bit colour for that pixel.
 *
 * Walls:   a thin blue line, 2 pixels wide, 3 pixels back from every corridor.
 *          For a pixel inside a wall tile we look at the 8 tiles around it and
 *          work out how far the pixel is from the nearest open tile:
 *            near = some open tile is less than 3 pixels away
 *            band = some open tile is less than 5 pixels away
 *            line = band and not near
 * Dots:    3 x 3 in the middle of the tile.  Power pellets: a blinking 7 x 7 ball.
 * Sprites: 15 x 15, from sprite_rom.  Draw order (top wins):
 *          player, enemies, pellets, dots, wall lines, black.
 */
module renderer (
    input      [9:0]   h,
    input      [9:0]   v,
    input              visible,
    input      [4:0]   tcol,          // maze tile under this pixel (from vga_timing)
    input      [4:0]   trow,
    input      [3:0]   tx,            // pixel inside that tile, 0..14
    input      [3:0]   ty,
    input              in_maze,
    input      [867:0] dots,
    input              pellet_on,     // blink: 1 = show the power pellets
    input      [9:0]   px, py,        // player
    input      [1:0]   pdir,
    input      [1:0]   ppose,         // 0 normal, 1 squashed, 2 stretched
    input              player_show,   // used to blink the player when it dies
    input      [9:0]   e0x, e0y,      // enemies: position and direction
    input      [9:0]   e1x, e1y,
    input      [9:0]   e2x, e2y,
    input      [9:0]   e3x, e3y,
    input      [1:0]   e0dir, e1dir, e2dir, e3dir,
    input      [3:0]   scared,        // one bit per enemy
    input              scared_flash,  // 1 = scared enemies show their own colour (about to recover)
    input      [3:0]   ghost_show,    // 0 = hide (blinks a caught enemy resting at home)
    input              game_over,
    input              win_flash,
    output reg [23:0]  rgb
);

/* ================= maze walls as lines ================= */

/* neighbouring columns wrap round through the tunnel, like the movement does */
reg [4:0] cl, cr;
always @(*) begin
    if (tcol == 5'd0)
        cl = 5'd27;
    else
        cl = tcol - 5'd1;

    if (tcol == 5'd27)
        cr = 5'd0;
    else
        cr = tcol + 5'd1;
end
wire [4:0] ru = trow - 5'd1;      // row 0 - 1 = 31: off the board, counts as wall
wire [4:0] rd = trow + 5'd1;

wire w_c, w_n, w_s, w_w, w_e, w_nw, w_ne, w_sw, w_se;
maze_rom m_c  (tcol, trow, w_c);
maze_rom m_n  (tcol, ru,   w_n);
maze_rom m_s  (tcol, rd,   w_s);
maze_rom m_w  (cl,   trow, w_w);
maze_rom m_e  (cr,   trow, w_e);
maze_rom m_nw (cl,   ru,   w_nw);
maze_rom m_ne (cr,   ru,   w_ne);
maze_rom m_sw (cl,   rd,   w_sw);
maze_rom m_se (cr,   rd,   w_se);

/* distance (in pixels) from this pixel to each side of its tile */
wire [4:0] d_w = {1'b0, tx} + 5'd1;           // to the tile on the left
wire [4:0] d_e = 5'd15 - {1'b0, tx};          // to the tile on the right
wire [4:0] d_n = {1'b0, ty} + 5'd1;           // to the tile above
wire [4:0] d_s = 5'd15 - {1'b0, ty};          // to the tile below

/* squared distance to a corner tile is a*a + b*b */
function closer(input [4:0] a, input [4:0] b, input [9:0] limit2);
    closer = ((a * a) + (b * b)) < limit2;
endfunction

wire near = (!w_w  && (d_w < 5'd3)) || (!w_e && (d_e < 5'd3)) ||
            (!w_n  && (d_n < 5'd3)) || (!w_s && (d_s < 5'd3)) ||
            (!w_nw && closer(d_w, d_n, 10'd9))  || (!w_ne && closer(d_e, d_n, 10'd9)) ||
            (!w_sw && closer(d_w, d_s, 10'd9))  || (!w_se && closer(d_e, d_s, 10'd9));

wire band = (!w_w  && (d_w < 5'd5)) || (!w_e && (d_e < 5'd5)) ||
            (!w_n  && (d_n < 5'd5)) || (!w_s && (d_s < 5'd5)) ||
            (!w_nw && closer(d_w, d_n, 10'd25)) || (!w_ne && closer(d_e, d_n, 10'd25)) ||
            (!w_sw && closer(d_w, d_s, 10'd25)) || (!w_se && closer(d_e, d_s, 10'd25));

wire is_line = in_maze && w_c && band && !near;

/* the ghost house door: the top edge of the middle box over columns 13-14 */
wire is_door = is_line && (trow == 5'd12) && ((tcol == 5'd13) || (tcol == 5'd14));

/* ================= dots and power pellets ================= */
wire [9:0] tile_idx = trow * 5'd28 + tcol;
wire       has_dot  = in_maze && dots[tile_idx];

wire pellet_tile = ((tcol == 5'd1)  && (trow == 5'd3))  || ((tcol == 5'd26) && (trow == 5'd3)) ||
                   ((tcol == 5'd1)  && (trow == 5'd23)) || ((tcol == 5'd26) && (trow == 5'd23));

wire small_dot = (tx >= 4'd6) && (tx <= 4'd8) && (ty >= 4'd6) && (ty <= 4'd8);

// 7 x 7 ball: inside the box 4..10, minus the corners
wire signed [7:0] bx = $signed({4'b0000, tx}) - 8'sd7;    // -7..7
wire signed [7:0] by = $signed({4'b0000, ty}) - 8'sd7;
wire big_dot = ((bx * bx) + (by * by)) <= 8'sd10;           // radius about 3

wire is_dot    = has_dot && !pellet_tile && small_dot;
wire is_pellet = has_dot &&  pellet_tile && big_dot && pellet_on;

/* ================= sprites ================= */

/* position of this pixel inside a 15 x 15 sprite whose corner is (sx, sy) */
function signed [10:0] rel(input [9:0] p, input [9:0] s);
    rel = $signed({1'b0, p}) - $signed({1'b0, s});
endfunction

function in_box(input signed [10:0] rx, input signed [10:0] ry);
    in_box = (rx >= 11'sd0) && (rx <= 11'sd14) && (ry >= 11'sd0) && (ry <= 11'sd14);
endfunction

wire signed [10:0] prx = rel(h, px),  pry = rel(v, py);
wire signed [10:0] r0x = rel(h, e0x), r0y = rel(v, e0y);
wire signed [10:0] r1x = rel(h, e1x), r1y = rel(v, e1y);
wire signed [10:0] r2x = rel(h, e2x), r2y = rel(v, e2y);
wire signed [10:0] r3x = rel(h, e3x), r3y = rel(v, e3y);

/* which picture each sprite uses (see sprite_rom.v) */
wire [4:0] p_sel = 5'd8 + {1'b0, ppose, 2'b00} + {3'b000, pdir};

reg [4:0] g0_sel, g1_sel, g2_sel, g3_sel;
always @(*) begin
    if (scared[0]) g0_sel = 5'd4;  else g0_sel = {3'b000, e0dir};
    if (scared[1]) g1_sel = 5'd4;  else g1_sel = {3'b000, e1dir};
    if (scared[2]) g2_sel = 5'd4;  else g2_sel = {3'b000, e2dir};
    if (scared[3]) g3_sel = 5'd4;  else g3_sel = {3'b000, e3dir};
end

wire [1:0] p_code, g0_code, g1_code, g2_code, g3_code;
sprite_rom s_p  (p_sel,  pry[3:0], prx[3:0], p_code);
sprite_rom s_g0 (g0_sel, r0y[3:0], r0x[3:0], g0_code);
sprite_rom s_g1 (g1_sel, r1y[3:0], r1x[3:0], g1_code);
sprite_rom s_g2 (g2_sel, r2y[3:0], r2x[3:0], g2_code);
sprite_rom s_g3 (g3_sel, r3y[3:0], r3x[3:0], g3_code);

wire p_on  = player_show && in_box(prx, pry) && (p_code  != 2'd0);
wire g0_on = ghost_show[0] && in_box(r0x, r0y) && (g0_code != 2'd0);
wire g1_on = ghost_show[1] && in_box(r1x, r1y) && (g1_code != 2'd0);
wire g2_on = ghost_show[2] && in_box(r2x, r2y) && (g2_code != 2'd0);
wire g3_on = ghost_show[3] && in_box(r3x, r3y) && (g3_code != 2'd0);

/* colour of one enemy pixel: body, black, or accent (shine / sweat drop).
 * Near the end of scared mode the body flashes between pale and the enemy's
 * own colour, as a warning that it is about to chase again. */
function [23:0] ghost_rgb(input [1:0] code, input is_scared, input flash,
                          input [23:0] body, input [23:0] shine);
    begin
        if (code == 2'd2)
            ghost_rgb = 24'h000000;                  // eyes and mouth
        else if (is_scared) begin
            if (code == 2'd3)
                ghost_rgb = 24'hFFFFFF;              // sweat drop
            else if (flash)
                ghost_rgb = body;                    // warning flash: own colour
            else
                ghost_rgb = 24'h004CFF;              // pale scared body
        end else begin
            if (code == 2'd3)
                ghost_rgb = shine;                   // shine spot
            else
                ghost_rgb = body;
        end
    end
endfunction

/* ================= final colour ================= */
always @(*) begin
    if (!visible)
        rgb = 24'h000000;
    else if (p_on) begin
        if (p_code == 2'd2)
            rgb = 24'h000000;                        // eyes
        else
            rgb = 24'hFFFF00;                        // Yellow
    end
    else if (g0_on) rgb = ghost_rgb(g0_code, scared[0], scared_flash, 24'hFF2020, 24'hFFFFFF);   // red
    else if (g1_on) rgb = ghost_rgb(g1_code, scared[1], scared_flash, 24'hFF80C0, 24'hFFFFFF);   // pink
    else if (g2_on) rgb = ghost_rgb(g2_code, scared[2], scared_flash, 24'h20E0E0, 24'hFFFFFF);   // cyan
    else if (g3_on) rgb = ghost_rgb(g3_code, scared[3], scared_flash, 24'hFF9000, 24'hFFFFFF);   // orange
    else if (is_pellet || is_dot)
        rgb = 24'hFFE0B0;
    else if (is_line) begin
        if (game_over)      rgb = 24'h901010;        // red maze = game over
        else if (win_flash) rgb = 24'hFFFFFF;        // flashing maze = you won
        else if (is_door)   rgb = 24'hFFB8DE;        // pink ghost house door
        else                rgb = 24'h2121DE;        // blue
    end else
        rgb = 24'h000000;
end

endmodule
