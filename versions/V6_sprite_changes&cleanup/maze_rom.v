/*
 * maze_rom.v
 * 28 x 31 tile maze (each tile = 15 x 15 pixels -> 420 x 465 pixel maze).
 * wall = 1 when the tile at (col,row) is a wall.
 * Each row is written MSB = column 0, so the bit patterns "look like" the maze.
 * Row 14 is open at both ends: that is the wrap-around tunnel.
 */
module maze_rom (
    input  [4:0] col,   // 0..27
    input  [4:0] row,   // 0..30
    output       wall
);

reg [27:0] bits;

always @(*) begin
    case (row)
        5'd0 : bits = 28'b1111111111111111111111111111;
        5'd1 : bits = 28'b1000000000000110000000000001;
        5'd2 : bits = 28'b1011110111110110111110111101;
        5'd3 : bits = 28'b1011110111110110111110111101;
        5'd4 : bits = 28'b1011110111110110111110111101;
        5'd5 : bits = 28'b1000000000000000000000000001;
        5'd6 : bits = 28'b1011110110111111110110111101;
        5'd7 : bits = 28'b1011110110111111110110111101;
        5'd8 : bits = 28'b1000000110000110000110000001;
        5'd9 : bits = 28'b1111110111110110111110111111;
        5'd10: bits = 28'b1111110111110110111110111111;
        5'd11: bits = 28'b1111110110000000000110111111;
        5'd12: bits = 28'b1111110110111111110110111111;
        5'd13: bits = 28'b1111110110111111110110111111;
        5'd14: bits = 28'b0000000000111111110000000000;
        5'd15: bits = 28'b1111110110111111110110111111;
        5'd16: bits = 28'b1111110110111111110110111111;
        5'd17: bits = 28'b1111110110000000000110111111;
        5'd18: bits = 28'b1111110110111111110110111111;
        5'd19: bits = 28'b1111110110111111110110111111;
        5'd20: bits = 28'b1000000000000110000000000001;
        5'd21: bits = 28'b1011110111110110111110111101;
        5'd22: bits = 28'b1011110111110110111110111101;
        5'd23: bits = 28'b1000110000000000000000110001;
        5'd24: bits = 28'b1110110110111111110110110111;
        5'd25: bits = 28'b1110110110111111110110110111;
        5'd26: bits = 28'b1000000110000110000110000001;
        5'd27: bits = 28'b1011111111110110111111111101;
        5'd28: bits = 28'b1011111111110110111111111101;
        5'd29: bits = 28'b1000000000000000000000000001;
        5'd30: bits = 28'b1111111111111111111111111111;
        default: bits = 28'hFFFFFFF;
    endcase
end

// anything off the board counts as a wall
reg wall_r;
always @(*) begin
    if (col > 5'd27)
        wall_r = 1'b1;
    else
        wall_r = bits[5'd27 - col];
end
assign wall = wall_r;

endmodule
