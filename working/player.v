/*
 * player.v
 * Position is kept as a tile (col, row) plus a pixel offset inside it
 * (subx, suby, 0..14).  The player moves 1 pixel per frame.  Turns are only
 * allowed when it is lined up exactly on a tile (subx = suby = 0).  The last
 * button pressed is remembered (want_dir), so a turn pressed early happens at
 * the next corner.
 *
 * Wrap tunnel: going left from column 0 comes out at column 27, and going
 * right from column 27 comes out at column 0.
 *
 * dir encoding: 0 = up, 1 = down, 2 = left, 3 = right  (reverse = dir ^ 1)
 */
module player #(
    parameter [4:0] START_COL = 5'd13,
    parameter [4:0] START_ROW = 5'd23,
    parameter [9:0] XOFF      = 10'd110,   // screen position of the maze
    parameter [9:0] YOFF      = 10'd7
)(
    input            clk,
    input            reset_pos,   // put the player back at the start tile
    input            frame_tick,
    input            move_en,     // 1 while the game is running
    input      [1:0] want_dir,    // direction from the buttons
    output reg [4:0] col,         // tile the player is in
    output reg [4:0] row,
    output reg [1:0] dir,
    output     [9:0] x,           // top-left corner of the sprite on the screen
    output     [9:0] y,
    output           aligned,     // 1 when lined up exactly on a tile
    output reg       moving       // 1 if it moved on the last frame (for the hop animation)
);

localparam UP = 2'd0, DOWN = 2'd1, LEFT = 2'd2, RIGHT = 2'd3;

reg [3:0] subx, suby;             // pixels past the tile's top-left corner

/* screen position = maze corner + tile * 15 + offset   (tile * 15 = tile * 16 - tile) */
assign x = XOFF + {col, 4'b0000} - col + subx;
assign y = YOFF + {row, 4'b0000} - row + suby;

assign aligned = (subx == 4'd0) && (suby == 4'd0);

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

/* walls around the current tile */
wire wall_up, wall_down, wall_left, wall_right;
maze_rom m_up    (col,       row - 5'd1, wall_up);
maze_rom m_down  (col,       row + 5'd1, wall_down);
maze_rom m_left  (col_left,  row,        wall_left);
maze_rom m_right (col_right, row,        wall_right);

wire [3:0] wall_n = {wall_right, wall_left, wall_down, wall_up}; // index by dir

/* choose the direction to move this frame */
reg [1:0] next_dir;
always @(*) begin
    if (aligned && !wall_n[want_dir])
        next_dir = want_dir;                 // turn at a corner
    else if (want_dir == (dir ^ 2'b01))
        next_dir = want_dir;                 // reversing is always allowed
    else
        next_dir = dir;                      // keep going
end

/* store the decision in a register every clock; the move uses the stored
 * value, so the long wall-checking logic never has to finish in one clock */
reg [1:0] move_dir = LEFT;
always @(posedge clk)
    move_dir <= next_dir;

wire blocked = aligned && wall_n[move_dir];

initial begin
    col  = START_COL;
    row  = START_ROW;
    subx = 4'd0;
    suby = 4'd0;
    dir  = LEFT;
    moving = 1'b0;
end

always @(posedge clk) begin
    if (reset_pos) begin
        col  <= START_COL;
        row  <= START_ROW;
        subx <= 4'd0;
        suby <= 4'd0;
        dir  <= LEFT;
        moving <= 1'b0;
    end else if (frame_tick && move_en) begin
        dir    <= move_dir;
        moving <= !blocked;
        if (!blocked) begin
            case (move_dir)
                RIGHT: begin
                    if (subx == 4'd14) begin
                        subx <= 4'd0;
                        col  <= col_right;       // into the next tile
                    end else
                        subx <= subx + 4'd1;
                end
                LEFT: begin
                    if (subx == 4'd0) begin
                        subx <= 4'd14;
                        col  <= col_left;        // into the tile to the left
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
end

endmodule
