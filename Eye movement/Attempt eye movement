module character_eyes (
    input wire clk,
    input wire rst,
    input wire move_up,
    input wire move_down,
    input wire move_left,
    input wire move_right,
    
    // 2-bit signed offsets: 2'b00 (0), 2'b01 (+1), 2'b11 (-1)
    output reg [1:0] eye_offset_x,
    output reg [1:0] eye_offset_y
);

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            // Look forward by default on reset
            eye_offset_x <= 2'b00;
            eye_offset_y <= 2'b00;
        end else begin
            // X-axis eye tracking
            if (move_left) begin
                eye_offset_x <= 2'b11; // -1 (shift pupils left)
            end else if (move_right) begin
                eye_offset_x <= 2'b01; // +1 (shift pupils right)
            end 
            // Note: No 'else' condition means the eyes stay looking 
            // left/right when the movement key is released. 
            // Add `else eye_offset_x <= 2'b00;` here if you want them to snap back to center.

            // Y-axis eye tracking
            if (move_up) begin
                eye_offset_y <= 2'b11; // -1 (shift pupils up)
            end else if (move_down) begin
                eye_offset_y <= 2'b01; // +1 (shift pupils down)
            end
            // Similarly, no 'else' condition holds the vertical gaze.
        end
    end

endmodule
