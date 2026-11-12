/*
 * maze_rom.v
 * 20 x 15 tile maze (each tile = 32 x 32 pixels -> 640 x 480 screen).
 * wall = 1 when the tile at (col,row) is a wall.
 * Each row is written MSB = column 0, so the bit patterns "look like" the maze.
 */
module maze_rom (
    input  [4:0] col,   // 0..19
    input  [3:0] row,   // 0..14
    output       wall
);

reg [19:0] bits;

always @(*) begin
    case (row)
        4'd0 : bits = 20'b11111111111111111111;
        4'd1 : bits = 20'b10000000011000000001;
        4'd2 : bits = 20'b10110111011011101101;
        4'd3 : bits = 20'b10000000000000000001;
        4'd4 : bits = 20'b10110101111110101101;
        4'd5 : bits = 20'b10000100011000100001;
        4'd6 : bits = 20'b10110111011011101101;
        4'd7 : bits = 20'b10000001000010000001;
        4'd8 : bits = 20'b11110101111110101111;
        4'd9 : bits = 20'b10000000011000000001;
        4'd10: bits = 20'b10110111011011101101;
        4'd11: bits = 20'b10010000000000001001;
        4'd12: bits = 20'b10010101111110101001;
        4'd13: bits = 20'b10000000000000000001;
        4'd14: bits = 20'b11111111111111111111;
        default: bits = 20'hFFFFF;
    endcase
end

// anything off the board counts as a wall
reg wall_r;
always @(*) begin
    if (col > 5'd19)
        wall_r = 1'b1;
    else
        wall_r = bits[5'd19 - col];
end
assign wall = wall_r;

endmodule
