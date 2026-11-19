/*
 * renderer.v
 * Purely combinational: given the pixel being drawn and the game state,
 * output the 24-bit colour for that pixel.
 *
 * Tiles and sprites are 15 x 15 pixels.
 * Draw order (top wins): player, enemies, dots, walls, black background.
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
    input      [9:0]   px, py,
    input      [1:0]   pdir,
    input              player_show,   // used to blink the player when it dies
    input      [9:0]   e0x, e0y,
    input      [9:0]   e1x, e1y,
    input      [9:0]   e2x, e2y,
    input      [9:0]   e3x, e3y,
    input              game_over,
    input              win_flash,
    output reg [23:0]  rgb
);

localparam UP = 2'd0, DOWN = 2'd1, LEFT = 2'd2, RIGHT = 2'd3;

/* ---------- maze tiles ---------- */
wire is_wall_tile;
maze_rom m_pix (tcol, trow, is_wall_tile);
wire is_wall = in_maze && is_wall_tile;

wire [9:0] tile_idx = trow * 5'd28 + tcol;
wire is_dot = in_maze && dots[tile_idx] &&
              (tx >= 4'd6) && (tx <= 4'd8) && (ty >= 4'd6) && (ty <= 4'd8);

/* ---------- sprite helpers ---------- */
// signed offset of this pixel from the centre of a 15x15 sprite at (sx,sy)
function signed [10:0] off(input [9:0] p, input [9:0] s);
    off = $signed({1'b0, p}) - $signed({1'b0, s}) - 11'sd7;
endfunction

function in_circle(input signed [10:0] dx, input signed [10:0] dy);
    in_circle = (dx >= -11'sd7) && (dx <= 11'sd7) && (dy >= -11'sd7) && (dy <= 11'sd7) &&
                ((dx*dx + dy*dy) <= 11'sd45);                 // radius about 6.7
endfunction

function in_diamond(input signed [10:0] dx, input signed [10:0] dy);
    reg signed [10:0] ax, ay;
    begin
        if (dx < 0)
            ax = -dx;
        else
            ax = dx;

        if (dy < 0)
            ay = -dy;
        else
            ay = dy;

        in_diamond = (ax + ay) <= 11'sd7;
    end
endfunction

function in_box(input signed [10:0] dx, input signed [10:0] dy,
                input signed [10:0] bx, input signed [10:0] by, input signed [10:0] sz);
    in_box = (dx >= bx) && (dx < bx + sz) && (dy >= by) && (dy < by + sz);
endfunction

/* ---------- player: green blob with eyes that look where it's going ---------- */
wire signed [10:0] pdx = off(h, px);
wire signed [10:0] pdy = off(v, py);

reg signed [10:0] look_x, look_y;
always @(*) begin
    look_x = 11'sd0;
    look_y = 11'sd0;
    case (pdir)
        UP:    look_y = -11'sd1;
        DOWN:  look_y =  11'sd1;
        LEFT:  look_x = -11'sd1;
        RIGHT: look_x =  11'sd1;
    endcase
end

wire p_body = player_show && in_circle(pdx, pdy);
wire p_eye  = in_box(pdx, pdy, -11'sd3 + look_x, -11'sd3 + look_y, 11'sd2) ||
              in_box(pdx, pdy,  11'sd1 + look_x, -11'sd3 + look_y, 11'sd2);

/* ---------- enemies: diamonds with a dark core ---------- */
wire signed [10:0] e0dx = off(h, e0x), e0dy = off(v, e0y);
wire signed [10:0] e1dx = off(h, e1x), e1dy = off(v, e1y);
wire signed [10:0] e2dx = off(h, e2x), e2dy = off(v, e2y);
wire signed [10:0] e3dx = off(h, e3x), e3dy = off(v, e3y);

wire e0 = in_diamond(e0dx, e0dy);
wire e1 = in_diamond(e1dx, e1dy);
wire e2 = in_diamond(e2dx, e2dy);
wire e3 = in_diamond(e3dx, e3dy);
wire e_core = (e0 && in_box(e0dx, e0dy, -11'sd1, -11'sd1, 11'sd3)) ||
              (e1 && in_box(e1dx, e1dy, -11'sd1, -11'sd1, 11'sd3)) ||
              (e2 && in_box(e2dx, e2dy, -11'sd1, -11'sd1, 11'sd3)) ||
              (e3 && in_box(e3dx, e3dy, -11'sd1, -11'sd1, 11'sd3));

/* ---------- final colour ---------- */
always @(*) begin
    if (!visible)
        rgb = 24'h000000;
    else if (p_body) begin
        if (p_eye)
            rgb = 24'h000000;                            // eyes
        else
            rgb = 24'hFFFF00;                            // yellow
    end
    else if (e_core)
        rgb = 24'h000000;
    else if (e0)
        rgb = 24'hFF2020;                                // red
    else if (e1)
        rgb = 24'hFF80C0;                                // pink
    else if (e2)
        rgb = 24'h20E0E0;                                // cyan
    else if (e3)
        rgb = 24'hFF9000;                                // orange
    else if (is_dot)
        rgb = 24'hFFE0B0;
    else if (is_wall) begin
        if (game_over)      rgb = 24'h901010;            // red maze = game over
        else if (win_flash) rgb = 24'hFFFFFF;            // flashing maze = you won
        else                rgb = 24'h2020D0;            // blue
    end else
        rgb = 24'h000000;
end

endmodule
