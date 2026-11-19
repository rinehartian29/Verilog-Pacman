/*
 * player.v
 * Moves 2 pixels per frame. Turns are only allowed when the player is lined up
 * exactly on a tile (x and y are multiples of 32). The last button pressed is
 * remembered (want_dir), so you can press a turn early and it happens at the
 * next corner, like the arcade game.
 *
 * dir encoding: 0 = up, 1 = down, 2 = left, 3 = right  (reverse = dir ^ 1)
 */
module player #(
    parameter [4:0] START_COL = 5'd9,
    parameter [3:0] START_ROW = 4'd13
)(
    input            clk,
    input            reset_pos,   // put the player back at the start tile
    input            frame_tick,
    input            move_en,     // 1 while the game is running
    input      [1:0] want_dir,    // direction from the buttons
    output reg [9:0] x,           // top-left corner of the sprite, in pixels
    output reg [9:0] y,
    output reg [1:0] dir
);

localparam UP = 2'd0, DOWN = 2'd1, LEFT = 2'd2, RIGHT = 2'd3;

wire [4:0] col = x[9:5];
wire [3:0] row = y[8:5];
wire aligned   = (x[4:0] == 5'd0) && (y[4:0] == 5'd0);

/* walls around the current tile */
wire wall_up, wall_down, wall_left, wall_right;
maze_rom m_up    (col,         row - 4'd1, wall_up);
maze_rom m_down  (col,         row + 4'd1, wall_down);
maze_rom m_left  (col - 5'd1,  row,        wall_left);
maze_rom m_right (col + 5'd1,  row,        wall_right);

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
    x   = START_COL * 32;
    y   = START_ROW * 32;
    dir = LEFT;
end

always @(posedge clk) begin
    if (reset_pos) begin
        x   <= START_COL * 32;
        y   <= START_ROW * 32;
        dir <= LEFT;
    end else if (frame_tick && move_en) begin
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

endmodule
