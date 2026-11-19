/*
 * enemy.v
 * A chaser. Every time it lands exactly on a tile it looks at the open
 * directions (never turning straight back unless it has to) and picks the one
 * whose next tile is closest (Manhattan distance) to its target tile.
 *
 * MODE 0 : target = the player's tile                      (direct chaser)
 * MODE 1 : target = 4 tiles ahead of the player            (ambusher)
 * MODE 2 : random direction at every intersection          (wanderer)
 *
 * dir encoding: 0 = up, 1 = down, 2 = left, 3 = right
 */
module enemy #(
    parameter [4:0] START_COL      = 5'd9,
    parameter [3:0] START_ROW      = 4'd7,
    parameter [1:0] MODE           = 2'd0,
    parameter [9:0] RELEASE_FRAMES = 10'd0     // frames to wait before leaving the start
)(
    input            clk,
    input            reset_pos,
    input            frame_tick,
    input            move_en,
    input      [4:0] p_col,       // player's tile
    input      [3:0] p_row,
    input      [1:0] p_dir,
    input      [1:0] rnd,         // random bits for MODE 2 / tie-breaking
    output reg [9:0] x,
    output reg [9:0] y
);

localparam UP = 2'd0, DOWN = 2'd1, LEFT = 2'd2, RIGHT = 2'd3;

reg  [1:0] dir;
reg  [9:0] wait_cnt;

wire [4:0] col = x[9:5];
wire [3:0] row = y[8:5];
wire aligned   = (x[4:0] == 5'd0) && (y[4:0] == 5'd0);

/* walls around the current tile */
wire wall_up, wall_down, wall_left, wall_right;
maze_rom m_up    (col,         row - 4'd1, wall_up);
maze_rom m_down  (col,         row + 4'd1, wall_down);
maze_rom m_left  (col - 5'd1,  row,        wall_left);
maze_rom m_right (col + 5'd1,  row,        wall_right);
wire [3:0] wall_n = {wall_right, wall_left, wall_down, wall_up};

/* target tile (signed so "4 ahead" can go off the board without wrapping) */
reg signed [7:0] tc, tr;
always @(*) begin
    tc = {3'b000,  p_col};
    tr = {4'b0000, p_row};
    if (MODE == 2'd1) begin
        case (p_dir)
            UP:    tr = tr - 8'sd4;
            DOWN:  tr = tr + 8'sd4;
            LEFT:  tc = tc - 8'sd4;
            RIGHT: tc = tc + 8'sd4;
        endcase
    end
end

/* distance from each neighbouring tile to the target */
function [7:0] mdist(input signed [7:0] ac, input signed [7:0] ar,
                     input signed [7:0] bc, input signed [7:0] br);
    reg signed [7:0] dc, dr;
    begin
        dc = ac - bc;
        dr = ar - br;
        if (dc < 0) dc = -dc;
        if (dr < 0) dr = -dr;
        mdist = dc + dr;
    end
endfunction

wire signed [7:0] c_s = {3'b000,  col};
wire signed [7:0] r_s = {4'b0000, row};

wire [7:0] d_up    = mdist(c_s,          r_s - 8'sd1, tc, tr);
wire [7:0] d_down  = mdist(c_s,          r_s + 8'sd1, tc, tr);
wire [7:0] d_left  = mdist(c_s - 8'sd1,  r_s,         tc, tr);
wire [7:0] d_right = mdist(c_s + 8'sd1,  r_s,         tc, tr);
reg  [31:0] dist_n;
always @(*) begin
    if (MODE == 2'd2)
        dist_n = 32'd0;                              // wanderer ignores distance
    else
        dist_n = {d_right, d_left, d_down, d_up};
end

/* pick the best legal direction (first one found wins ties, start point is random) */
reg  [1:0] best;
reg  [7:0] best_d;
reg        found;
reg  [2:0] k;
reg  [1:0] cand;
always @(*) begin
    found  = 1'b0;
    best   = dir ^ 2'b01;      // dead end fallback: turn around
    best_d = 8'hFF;
    for (k = 3'd0; k < 3'd4; k = k + 3'd1) begin
        cand = rnd + k[1:0];
        if (!wall_n[cand] && (cand != (dir ^ 2'b01))) begin
            if (!found || (dist_n[cand*8 +: 8] < best_d)) begin
                found  = 1'b1;
                best   = cand;
                best_d = dist_n[cand*8 +: 8];
            end
        end
    end
end

reg  [1:0] next_dir;
always @(*) begin
    if (aligned)
        next_dir = best;
    else
        next_dir = dir;
end
/* store the decision in a register every clock; the move uses the stored
 * value, so the long direction-choosing logic never has to finish in one clock */
reg  [1:0] move_dir = UP;
always @(posedge clk)
    move_dir <= next_dir;

wire       blocked  = aligned && wall_n[move_dir];

initial begin
    x        = START_COL * 32;
    y        = START_ROW * 32;
    dir      = UP;
    wait_cnt = 10'd0;
end

always @(posedge clk) begin
    if (reset_pos) begin
        x        <= START_COL * 32;
        y        <= START_ROW * 32;
        dir      <= UP;
        wait_cnt <= 10'd0;
    end else if (frame_tick && move_en) begin
        if (wait_cnt < RELEASE_FRAMES)
            wait_cnt <= wait_cnt + 10'd1;
        else begin
            dir <= move_dir;
            if (!blocked) begin
                case (move_dir)
                    UP:    y <= y - 10'd2;
                    DOWN:  y <= y + 10'd2;
                    LEFT:  x <= x - 10'd2;
                    RIGHT: x <= x + 10'd2;
                endcase
            end
        end
    end
end

endmodule
