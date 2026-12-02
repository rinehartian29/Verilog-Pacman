/*
 * enemy.v
 * A chaser. Every time it lands exactly on a tile it looks at the open
 * directions (never turning straight back unless it has to) and picks the one
 * whose next tile is closest (Manhattan distance) to its target tile.
 *
 * MODE 0 (red)    : target = the player's tile
 * MODE 1 (pink)   : target = 2 tiles ahead of the player, in the player's direction
 * MODE 2 (cyan)   : take the point 2 tiles ahead of the player, draw a line from
 *                   red to that point and double it; the end is the target
 *                   (target = 2 * point - red)
 * MODE 3 (orange) : more than 8 tiles from the player -> target the player like red;
 *                   within 8 tiles -> run to his corner (bottom-left)
 *
 * SCARED (after the player eats a power pellet): every enemy turns around and
 * then picks the direction that takes it FARTHEST from the player.  If the
 * player catches it, go_home sends it back to its start tile.
 *
 * GHOST HOUSE: the box in the middle of the maze (rows 13-15, columns 11-16)
 * is where enemies start and rest.  The door is the top of the box at row 12,
 * columns 13-14.  Only enemies can use the house, and only to leave it: while an
 * enemy is inside it heads for the tile just above the door (13, 11); once out,
 * the door counts as a wall so it never wanders back in.
 *
 * Position is a tile (col, row) plus a pixel offset inside it, like the player.
 * The tunnel on row 14 wraps from column 0 to column 27 and back.
 *
 * dir encoding: 0 = up, 1 = down, 2 = left, 3 = right
 */
module enemy #(
    parameter [4:0] START_COL      = 5'd13,
    parameter [4:0] START_ROW      = 5'd11,
    parameter [1:0] MODE           = 2'd0,
    parameter [9:0] RELEASE_FRAMES = 10'd0,    // frames to wait before moving
    parameter [9:0] XOFF           = 10'd110,  // screen position of the maze
    parameter [9:0] YOFF           = 10'd7
)(
    input            clk,
    input            reset_pos,
    input            frame_tick,
    input            move_en,
    input      [4:0] p_col,       // player's tile
    input      [4:0] p_row,
    input      [1:0] p_dir,
    input      [4:0] red_col,     // red enemy's tile (used by cyan)
    input      [4:0] red_row,
    input      [1:0] rnd,         // random bits for tie-breaking
    input            scared,      // 1 = run away from the player
    input            go_home,     // 1 clock pulse: caught while scared, back to start
    output reg [4:0] col,         // tile this enemy is in
    output reg [4:0] row,
    output reg [1:0] dir,         // direction it is moving (the face looks this way)
    output     [9:0] x,           // top-left corner of the sprite on the screen
    output     [9:0] y
);

localparam UP = 2'd0, DOWN = 2'd1, LEFT = 2'd2, RIGHT = 2'd3;

reg  [3:0] subx, suby;
reg  [9:0] wait_cnt;

assign x = XOFF + {col, 4'b0000} - col + subx;
assign y = YOFF + {row, 4'b0000} - row + suby;

wire aligned = (subx == 4'd0) && (suby == 4'd0);

/* neighbouring columns, wrapping around through the tunnel */
reg [4:0] col_left, col_right;
always @(*) begin
    if (col == 5'd0)
        col_left = 5'd27;
    else
        col_left = col - 5'd1;

    if (col == 5'd27)
        col_right = 5'd0;
    else
        col_right = col + 5'd1;
end

/* walls around the current tile, as the maze draws them */
wire rom_up, rom_down, rom_left, rom_right;
maze_rom m_up    (col,       row - 5'd1, rom_up);
maze_rom m_down  (col,       row + 5'd1, rom_down);
maze_rom m_left  (col_left,  row,        rom_left);
maze_rom m_right (col_right, row,        rom_right);

/* 1 while this enemy is inside the ghost house or standing in its door */
wire in_house = (row >= 5'd12) && (row <= 5'd15) && (col >= 5'd11) && (col <= 5'd16);

/* house tiles an enemy may walk on: the inside of the box always, and the
 * door only while leaving (so nobody walks back in) */
function house_open(input [4:0] c, input [4:0] r, input leaving);
    reg interior, door;
    begin
        interior   = (r >= 5'd13) && (r <= 5'd15) && (c >= 5'd11) && (c <= 5'd16);
        door       = (r == 5'd12) && ((c == 5'd13) || (c == 5'd14));
        house_open = interior || (door && leaving);
    end
endfunction

wire wall_up    = rom_up    && !house_open(col,       row - 5'd1, in_house);
wire wall_down  = rom_down  && !house_open(col,       row + 5'd1, in_house);
wire wall_left  = rom_left  && !house_open(col_left,  row,        in_house);
wire wall_right = rom_right && !house_open(col_right, row,        in_house);
wire [3:0] wall_n = {wall_right, wall_left, wall_down, wall_up};

/* distance between two tiles */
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

wire signed [7:0] c_s  = {3'b000, col};
wire signed [7:0] r_s  = {3'b000, row};
wire signed [7:0] pc_s = {3'b000, p_col};
wire signed [7:0] pr_s = {3'b000, p_row};

wire [7:0] dist_to_player = mdist(c_s, r_s, pc_s, pr_s);

/* the point 2 tiles ahead of the player (signed so it can go off the board) */
reg signed [7:0] ahead_c, ahead_r;
always @(*) begin
    ahead_c = pc_s;
    ahead_r = pr_s;
    case (p_dir)
        UP:    ahead_r = pr_s - 8'sd2;
        DOWN:  ahead_r = pr_s + 8'sd2;
        LEFT:  ahead_c = pc_s - 8'sd2;
        RIGHT: ahead_c = pc_s + 8'sd2;
    endcase
end

wire signed [7:0] redc_s = {3'b000, red_col};
wire signed [7:0] redr_s = {3'b000, red_row};

/* target tile for each behaviour */
reg signed [7:0] tc, tr;
always @(*) begin
    case (MODE)
        2'd1: begin                           // pink: 2 ahead of the player
            tc = ahead_c;
            tr = ahead_r;
        end
        2'd2: begin                           // cyan: red -> point, doubled
            tc = (ahead_c <<< 1) - redc_s;    // red + 2*(point - red) = 2*point - red
            tr = (ahead_r <<< 1) - redr_s;
        end
        2'd3: begin                           // orange: chase far away, retreat up close
            if (dist_to_player > 8'd8) begin
                tc = pc_s;
                tr = pr_s;
            end else begin
                tc = 8'sd1;                   // bottom-left corner
                tr = 8'sd29;
            end
        end
        default: begin                        // red: the player's tile
            tc = pc_s;
            tr = pr_s;
        end
    endcase
    if (in_house) begin                       // inside the house: head for the door
        tc = 8'sd13;
        tr = 8'sd11;
    end
end

/* distance from each neighbouring tile to the target */
wire signed [7:0] cl_s = {3'b000, col_left};
wire signed [7:0] cr_s = {3'b000, col_right};

wire [7:0] d_up    = mdist(c_s,  r_s - 8'sd1, tc, tr);
wire [7:0] d_down  = mdist(c_s,  r_s + 8'sd1, tc, tr);
wire [7:0] d_left  = mdist(cl_s, r_s,         tc, tr);
wire [7:0] d_right = mdist(cr_s, r_s,         tc, tr);

/* normally the smallest distance wins; when scared, flip the distances so the
 * largest one wins and the enemy runs away (except inside the house, where it
 * always heads out) */
reg  [31:0] dist_n;
always @(*) begin
    if (scared && !in_house)
        dist_n = {8'hFF - d_right, 8'hFF - d_left, 8'hFF - d_down, 8'hFF - d_up};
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
    col      = START_COL;
    row      = START_ROW;
    subx     = 4'd0;
    suby     = 4'd0;
    dir      = UP;
    wait_cnt = 10'd0;
end

/* remember last clock's scared value, to spot the moment it turns on */
reg scared_d = 1'b0;
always @(posedge clk)
    scared_d <= scared;

always @(posedge clk) begin
    if (reset_pos || go_home) begin
        col      <= START_COL;
        row      <= START_ROW;
        subx     <= 4'd0;
        suby     <= 4'd0;
        dir      <= UP;
        wait_cnt <= 10'd0;
    end else if (frame_tick && move_en) begin
        if (wait_cnt < RELEASE_FRAMES)
            wait_cnt <= wait_cnt + 10'd1;
        else begin
            dir <= move_dir;
            if (!blocked) begin
                case (move_dir)
                    RIGHT: begin
                        if (subx == 4'd14) begin
                            subx <= 4'd0;
                            col  <= col_right;
                        end else
                            subx <= subx + 4'd1;
                    end
                    LEFT: begin
                        if (subx == 4'd0) begin
                            subx <= 4'd14;
                            col  <= col_left;
                        end else
                            subx <= subx - 4'd1;
                    end
                    DOWN: begin
                        if (suby == 4'd14) begin
                            suby <= 4'd0;
                            row  <= row + 5'd1;
                        end else
                            suby <= suby + 4'd1;
                    end
                    UP: begin
                        if (suby == 4'd0) begin
                            suby <= 4'd14;
                            row  <= row - 5'd1;
                        end else
                            suby <= suby - 4'd1;
                    end
                endcase
            end
        end
    end else if (scared && !scared_d) begin
        dir <= dir ^ 2'b01;                 // just got scared: turn around
    end
end

endmodule
