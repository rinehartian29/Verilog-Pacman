/*
 * renderer.v
 * Purely combinational: given the pixel being drawn (h, v) and the game state,
 * output the 24-bit colour for that pixel.
 *
 * Draw order (top wins): player, enemies, dots, walls, black background.
 */
module renderer (
    input      [9:0]   h,
    input      [9:0]   v,
    input              visible,
    input      [299:0] dots,
    input      [9:0]   px, py,
    input      [1:0]   pdir,
    input              player_show,   // used to blink the player when it dies
    input      [9:0]   e0x, e0y,
    input      [9:0]   e1x, e1y,
    input      [9:0]   e2x, e2y,
    input              game_over,
    input              win_flash,
    output reg [23:0]  rgb
);

localparam UP = 2'd0, DOWN = 2'd1, LEFT = 2'd2, RIGHT = 2'd3;

/* ---------- maze tiles ---------- */
wire [4:0] col = h[9:5];
wire [3:0] row = v[8:5];
wire [4:0] lx  = h[4:0];          // position inside the 32x32 tile
wire [4:0] ly  = v[4:0];

wire is_wall;
maze_rom m_pix (col, row, is_wall);

wire [8:0] tile_idx = row * 5'd20 + col;
wire is_dot = dots[tile_idx] && (lx >= 5'd14) && (lx <= 5'd17) && (ly >= 5'd14) && (ly <= 5'd17);

/* ---------- sprite helpers ---------- */
// signed offset of this pixel from the centre of a 32x32 sprite at (sx,sy)
function signed [10:0] off(input [9:0] p, input [9:0] s);
    off = $signed({1'b0, p}) - $signed({1'b0, s}) - 11'sd16;
endfunction

function in_circle(input signed [10:0] dx, input signed [10:0] dy, input [8:0] r2);
    in_circle = (dx > -11'sd16) && (dx < 11'sd16) && (dy > -11'sd16) && (dy < 11'sd16) &&
                ((dx*dx + dy*dy) < $signed({2'b00, r2}));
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

        in_diamond = (ax + ay) <= 11'sd14;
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
    look_x = 11'sd0; look_y = 11'sd0;
    case (pdir)
        UP:    look_y = -11'sd3;
        DOWN:  look_y =  11'sd3;
        LEFT:  look_x = -11'sd3;
        RIGHT: look_x =  11'sd3;
    endcase
end

wire p_body = player_show && in_circle(pdx, pdy, 9'd182);          // radius ~13.5
wire p_eye  = in_box(pdx, pdy, -11'sd7 + look_x, -11'sd6 + look_y, 11'sd4) ||
              in_box(pdx, pdy,  11'sd3 + look_x, -11'sd6 + look_y, 11'sd4);

/* ---------- enemies: diamonds with a dark core ---------- */
wire signed [10:0] e0dx = off(h, e0x), e0dy = off(v, e0y);
wire signed [10:0] e1dx = off(h, e1x), e1dy = off(v, e1y);
wire signed [10:0] e2dx = off(h, e2x), e2dy = off(v, e2y);

wire e0 = in_diamond(e0dx, e0dy);
wire e1 = in_diamond(e1dx, e1dy);
wire e2 = in_diamond(e2dx, e2dy);
wire e_core = (e0 && in_box(e0dx, e0dy, -11'sd2, -11'sd2, 11'sd4)) ||
              (e1 && in_box(e1dx, e1dy, -11'sd2, -11'sd2, 11'sd4)) ||
              (e2 && in_box(e2dx, e2dy, -11'sd2, -11'sd2, 11'sd4));

/* ---------- final colour ---------- */
always @(*) begin
    if (!visible)
        rgb = 24'h000000;
    else if (p_body)
    begin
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
        rgb = 24'hC040FF;                                // purple
    else if (e2)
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
