/*
 * maze_chase.v  -- top level, DE1-SoC
 *
 * A Pac-Man style maze game on a VGA monitor.
 *
 *   SW[0]   up = play, down = reset the whole game
 *   SW[1]   up = hard mode (enemies run at full speed)
 *   KEY[3]  left     KEY[2]  up     KEY[1]  down     KEY[0]  right
 *           (press any KEY to start / to continue after losing a life)
 *
 *   HEX2..HEX0  score (dots eaten)        HEX5  lives left
 *   LEDR[2:0]   lives    LEDR[7] playing    LEDR[8] win    LEDR[9] game over
 *
 * Needs: maze_rom.v, vga_timing.v, player.v, enemy.v, renderer.v, seven_segment.v
 */
module maze_chase (
    input              CLOCK_50,

    output      [6:0]  HEX0,
    output      [6:0]  HEX1,
    output      [6:0]  HEX2,
    output      [6:0]  HEX3,
    output      [6:0]  HEX4,
    output      [6:0]  HEX5,

    input       [3:0]  KEY,
    output      [9:0]  LEDR,
    input       [9:0]  SW,

    output             VGA_BLANK_N,
    output reg  [7:0]  VGA_B,
    output             VGA_CLK,
    output reg  [7:0]  VGA_G,
    output reg         VGA_HS,
    output reg  [7:0]  VGA_R,
    output             VGA_SYNC_N,
    output reg         VGA_VS
);

localparam UP = 2'd0, DOWN = 2'd1, LEFT = 2'd2, RIGHT = 2'd3;

/* -------------------------------------------------------------
 * 25 MHz pixel clock: VGA_CLK toggles every 50 MHz clock.
 * Pixel data changes on the 50 MHz edge where VGA_CLK falls, so it is
 * stable when the video DAC samples on VGA_CLK's rising edge.
 * ------------------------------------------------------------- */
reg clk25 = 1'b0;
always @(posedge CLOCK_50) clk25 <= ~clk25;
wire pix_en = clk25;

assign VGA_CLK    = clk25;
assign VGA_SYNC_N = 1'b0;

wire [9:0] h, v;
wire hs_n, vs_n, visible, frame_tick;
vga_timing timing (CLOCK_50, pix_en, h, v, hs_n, vs_n, visible, frame_tick);

/* -------------------------------------------------------------
 * Inputs: synchronise the buttons (active low) and remember the last direction
 * ------------------------------------------------------------- */
reg [3:0] key_s1 = 4'hF, key_s2 = 4'hF;
always @(posedge CLOCK_50) begin
    key_s1 <= KEY;
    key_s2 <= key_s1;
end
wire [3:0] pressed = ~key_s2;          // 1 = button held
wire       any_key = |pressed;

reg [1:0] want_dir = LEFT;
always @(posedge CLOCK_50) begin
    if      (pressed[3]) want_dir <= LEFT;
    else if (pressed[2]) want_dir <= UP;
    else if (pressed[1]) want_dir <= DOWN;
    else if (pressed[0]) want_dir <= RIGHT;
end

/* power-on reset: hold the whole game in reset for the first 16 clocks after the
 * board is programmed, so the player and enemies always start lined up on their tiles */
reg [3:0] por_cnt  = 4'd0;
reg       por_done = 1'b0;
always @(posedge CLOCK_50) begin
    if (por_cnt == 4'd15)
        por_done <= 1'b1;
    else
        por_cnt <= por_cnt + 4'd1;
end

/* synchronise the switches to the clock (same as the buttons) */
reg [1:0] sw_s1 = 2'b00, sw_s2 = 2'b00;
always @(posedge CLOCK_50) begin
    sw_s1 <= SW[1:0];
    sw_s2 <= sw_s1;
end

wire game_reset = ~sw_s2[0] | ~por_done;
wire hard_mode  =  sw_s2[1];

/* free-running random numbers (LFSR) */
reg [15:0] lfsr = 16'hACE1;
always @(posedge CLOCK_50)
    lfsr <= {lfsr[14:0], lfsr[15] ^ lfsr[13] ^ lfsr[12] ^ lfsr[10]};

/* random bits for the enemies: only change once per frame, so the enemy
 * logic has a whole frame to settle instead of one 20 ns clock */
reg [5:0] rnd = 6'd0;
always @(posedge CLOCK_50)
    if (frame_tick)
        rnd <= lfsr[5:0];

/* -------------------------------------------------------------
 * Game state
 * ------------------------------------------------------------- */
localparam S_READY = 3'd0,   // waiting for a key press
           S_PLAY  = 3'd1,
           S_DYING = 3'd2,   // short pause after getting caught
           S_OVER  = 3'd3,
           S_WIN   = 3'd4;

localparam [299:0] DOT_INIT   = 300'h000007fffe6a0566fff6489127f9fe0a0507ef7e489127b9de4a0527fffe489127f9fe00000;
localparam [7:0]   TOTAL_DOTS = 8'd150;

reg [2:0]   state     = S_READY;
reg [1:0]   lives     = 2'd3;
reg [7:0]   score     = 8'd0;
reg [7:0]   dots_left = TOTAL_DOTS;
reg [299:0] dots      = DOT_INIT;
reg [6:0]   timer     = 7'd0;
reg [7:0]   frame_cnt = 8'd0;
reg         respawn   = 1'b0;

wire reset_pos = game_reset | respawn;
wire move_en   = (state == S_PLAY);
wire enemy_en  = move_en && (hard_mode || (frame_cnt[1:0] != 2'b00)); // 75% speed normally

/* -------------------------------------------------------------
 * Player and enemies
 * ------------------------------------------------------------- */
wire [9:0] px, py;
wire [1:0] pdir;
player #(.START_COL(5'd9), .START_ROW(4'd13)) pl (
    CLOCK_50, reset_pos, frame_tick, move_en, want_dir, px, py, pdir);

// tile under the centre of the player (for the enemies to chase)
wire [9:0] pcx = px + 10'd16;
wire [9:0] pcy = py + 10'd16;
wire [4:0] p_col = pcx[9:5];
wire [3:0] p_row = pcy[8:5];

wire [9:0] e0x, e0y, e1x, e1y, e2x, e2y;
enemy #(.START_COL(5'd9),  .START_ROW(4'd7), .MODE(2'd0), .RELEASE_FRAMES(10'd0)) en0 (
    CLOCK_50, reset_pos, frame_tick, enemy_en, p_col, p_row, pdir, rnd[1:0], e0x, e0y);
enemy #(.START_COL(5'd10), .START_ROW(4'd7), .MODE(2'd1), .RELEASE_FRAMES(10'd120)) en1 (
    CLOCK_50, reset_pos, frame_tick, enemy_en, p_col, p_row, pdir, rnd[3:2], e1x, e1y);
enemy #(.START_COL(5'd8),  .START_ROW(4'd7), .MODE(2'd2), .RELEASE_FRAMES(10'd240)) en2 (
    CLOCK_50, reset_pos, frame_tick, enemy_en, p_col, p_row, pdir, rnd[5:4], e2x, e2y);

/* collision: sprites closer than 20 pixels on both axes */
function near(input [9:0] ax, input [9:0] ay, input [9:0] bx, input [9:0] by);
    reg [9:0] dx, dy;
    begin
        if (ax > bx)
            dx = ax - bx;
        else
            dx = bx - ax;

        if (ay > by)
            dy = ay - by;
        else
            dy = by - ay;

        near = (dx < 10'd20) && (dy < 10'd20);
    end
endfunction

wire hit = near(px, py, e0x, e0y) || near(px, py, e1x, e1y) || near(px, py, e2x, e2y);

/* eating dots: when the player is exactly on a tile */
wire       p_aligned = (px[4:0] == 5'd0) && (py[4:0] == 5'd0);
wire [8:0] p_idx     = py[8:5] * 5'd20 + px[9:5];

always @(posedge CLOCK_50) begin
    respawn <= 1'b0;
    if (game_reset) begin
        state     <= S_READY;
        lives     <= 2'd3;
        score     <= 8'd0;
        dots      <= DOT_INIT;
        dots_left <= TOTAL_DOTS;
        timer     <= 7'd0;
    end else if (frame_tick) begin
        frame_cnt <= frame_cnt + 8'd1;
        case (state)
            S_READY:
                if (any_key) state <= S_PLAY;

            S_PLAY: begin
                if (p_aligned && dots[p_idx]) begin
                    dots[p_idx] <= 1'b0;
                    score       <= score + 8'd1;
                    dots_left   <= dots_left - 8'd1;
                end
                if (hit) begin
                    timer <= 7'd0;
                    state <= S_DYING;
                end else if (dots_left == 8'd0)
                    state <= S_WIN;
            end

            S_DYING: begin
                timer <= timer + 7'd1;
                if (timer == 7'd90) begin               // ~1.5 s pause
                    if (lives == 2'd1) begin
                        lives <= 2'd0;
                        state <= S_OVER;
                    end else begin
                        lives   <= lives - 2'd1;
                        respawn <= 1'b1;                // everyone back to start
                        state   <= S_READY;
                    end
                end
            end

            default: ;                                   // S_OVER / S_WIN: wait for SW[0] reset
        endcase
    end
end

/* -------------------------------------------------------------
 * Video
 * ------------------------------------------------------------- */
wire [23:0] rgb;
renderer draw (
    .h(h), .v(v), .visible(visible), .dots(dots),
    .px(px), .py(py), .pdir(pdir),
    .player_show((state != S_DYING) || frame_cnt[2]),
    .e0x(e0x), .e0y(e0y), .e1x(e1x), .e1y(e1y), .e2x(e2x), .e2y(e2y),
    .game_over(state == S_OVER),
    .win_flash((state == S_WIN) && frame_cnt[4]),
    .rgb(rgb));

reg blank_n_r = 1'b0;
always @(posedge CLOCK_50) begin
    if (pix_en) begin
        VGA_R     <= rgb[23:16];
        VGA_G     <= rgb[15:8];
        VGA_B     <= rgb[7:0];
        VGA_HS    <= hs_n;
        VGA_VS    <= vs_n;
        blank_n_r <= visible;
    end
end
assign VGA_BLANK_N = blank_n_r;

/* -------------------------------------------------------------
 * Seven-segment displays and LEDs
 * ------------------------------------------------------------- */
wire [3:0] score_ones     = score % 10;
wire [3:0] score_tens     = (score % 100) / 10;
wire [3:0] score_hundreds = score / 100;

seven_segment s0 (score_ones,     HEX0);
seven_segment s1 (score_tens,     HEX1);
seven_segment s2 (score_hundreds, HEX2);
seven_segment s5 ({2'b00, lives}, HEX5);
assign HEX3 = 7'h7F;   // blank
assign HEX4 = 7'h7F;   // blank

reg [2:0] lives_leds;
always @(*) begin
    case (lives)
        2'd3:    lives_leds = 3'b111;
        2'd2:    lives_leds = 3'b011;
        2'd1:    lives_leds = 3'b001;
        default: lives_leds = 3'b000;
    endcase
end
assign LEDR[2:0] = lives_leds;
assign LEDR[6:3] = 4'b0000;
assign LEDR[7]   = (state == S_PLAY);
assign LEDR[8]   = (state == S_WIN);
assign LEDR[9]   = (state == S_OVER);

endmodule
