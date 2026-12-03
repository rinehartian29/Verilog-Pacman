/*
 * maze_chase.v  -- top level, DE1-SoC
 *
 * A Pac-Man style maze game on a VGA monitor.
 *
 *   SW[0]   up = play, down = reset the whole game
 *   SW[1]   up = hard mode (enemies run at full speed)
 *   KEY[3]  left     KEY[2]  up     KEY[1]  down     KEY[0]  right
 *   or a PS/2 keyboard: W A S D or the arrow keys
 *           (press any direction to start / to continue after losing a life)
 *
 *   HEX2..HEX0  score: dot 1, power pellet 5, caught enemy 10      HEX5  lives left
 *   LEDR[2:0]   lives    LEDR[6:3] scared enemies    LEDR[7] playing    LEDR[8] win    LEDR[9] game over
 *
 * Maze: 28 x 31 tiles, 15 x 15 pixels each, with a wrap tunnel on row 14.
 * Four enemies.
 *
 * Power pellets in the 4 corners make every enemy scared for 6 seconds.
 *
 * Needs: maze_rom.v, vga_timing.v, player.v, enemy.v, renderer.v, sprite_rom.v,
 *        ps2_keyboard.v, seven_segment.v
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

    inout              PS2_CLK,       // keyboard port (we only listen)
    inout              PS2_DAT,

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

/* the maze is 28 x 31 tiles of 15 x 15 pixels, centred on the 640 x 480 screen */
localparam [9:0] XOFF = 10'd110;
localparam [9:0] YOFF = 10'd7;

wire [9:0] h, v;
wire hs_n, vs_n, visible, frame_tick;
wire [4:0] tcol, trow;
wire [3:0] tx, ty;
wire in_maze;
vga_timing #(.XOFF(XOFF), .YOFF(YOFF)) timing (
    CLOCK_50, pix_en, h, v, hs_n, vs_n, visible, frame_tick,
    tcol, trow, tx, ty, in_maze);

/* -------------------------------------------------------------
 * Inputs: synchronise the buttons (active low) and remember the last direction
 * ------------------------------------------------------------- */
reg [3:0] key_s1 = 4'hF, key_s2 = 4'hF;
always @(posedge CLOCK_50) begin
    key_s1 <= KEY;
    key_s2 <= key_s1;
end
/* keyboard: W A S D or the arrow keys do the same as the buttons */
assign PS2_CLK = 1'bz;                 // never drive the keyboard lines
assign PS2_DAT = 1'bz;
wire kb_up, kb_down, kb_left, kb_right;
ps2_keyboard keyboard (CLOCK_50, PS2_CLK, PS2_DAT, kb_up, kb_down, kb_left, kb_right);

/* 1 = held, on the buttons or the keyboard.  Bit order matches KEY:
 * [3] left, [2] up, [1] down, [0] right */
wire [3:0] pressed = ~key_s2 | {kb_left, kb_up, kb_down, kb_right};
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
reg [7:0] rnd = 8'd0;
always @(posedge CLOCK_50)
    if (frame_tick)
        rnd <= lfsr[7:0];

/* -------------------------------------------------------------
 * Game state
 * ------------------------------------------------------------- */
localparam S_READY = 3'd0,   // waiting for a key press
           S_PLAY  = 3'd1,
           S_DYING = 3'd2,   // short pause after getting caught
           S_OVER  = 3'd3,
           S_WIN   = 3'd4;

// one bit per tile (index = row * 28 + col), 1 = dot still there
localparam [867:0] DOT_INIT   = 868'h00000007fffffe400900240090027e79e7e1240248124024873fffce420904242090427ff9ffe02402400240240027fe4002402400240240ffc03ff02402400240240027fe40020904002090407e79e7e424024242402427fffffe4209042420904242090427ff9ffe0000000;
localparam [8:0]   TOTAL_DOTS = 9'd300;

/* power pellets: the 4 corner dots at (1,3), (26,3), (1,23), (26,23) */
localparam [9:0] SCARED_FRAMES = 10'd360;   // how long ghosts stay scared (6 s)
localparam [9:0] WARN_FRAMES   = 10'd120;   // last 2 s of scared: flash as a warning

reg [2:0]   state     = S_READY;
reg [1:0]   lives     = 2'd3;
reg [9:0]   score     = 10'd0;
reg [8:0]   dots_left = TOTAL_DOTS;
reg [867:0] dots      = DOT_INIT;
reg [6:0]   timer     = 7'd0;
reg [7:0]   frame_cnt = 8'd0;
reg         respawn   = 1'b0;
reg  [3:0]  scared       = 4'b0000;     // one bit per enemy: 1 = scared
reg  [9:0]  scared_timer = 10'd0;       // frames of scared time left
reg  [3:0]  go_home      = 4'b0000;     // 1 clock pulse: send a caught enemy home

/* a caught enemy rests at home for 2 s: it does not move, cannot hurt the
 * player, and blinks */
localparam [6:0] REST_FRAMES = 7'd120;
reg  [6:0]  rest_timer [0:3];
reg  [3:0]  resting;
integer ri;
initial
    for (ri = 0; ri < 4; ri = ri + 1)
        rest_timer[ri] = 7'd0;
always @(*)
    for (ri = 0; ri < 4; ri = ri + 1)
        resting[ri] = (rest_timer[ri] != 7'd0);

wire reset_pos = game_reset | respawn;
wire move_en   = (state == S_PLAY);
wire enemy_en  = move_en && (hard_mode || (frame_cnt[1:0] != 2'b00)); // 75% speed normally

/* scared enemies move at half speed */
reg [3:0] ghost_en;
integer gi;
always @(*) begin
    for (gi = 0; gi < 4; gi = gi + 1) begin
        if (resting[gi])
            ghost_en[gi] = 1'b0;                     // resting at home
        else if (scared[gi])
            ghost_en[gi] = move_en && frame_cnt[0];
        else
            ghost_en[gi] = enemy_en;
    end
end

/* -------------------------------------------------------------
 * Player and enemies
 * ------------------------------------------------------------- */
wire [4:0] p_col, p_row;          // the player's tile
wire [1:0] pdir;
wire [9:0] px, py;                 // the player's position on the screen
wire       p_aligned;              // 1 when the player is exactly on a tile
wire       p_moving;               // 1 while the player is actually moving
player #(.START_COL(5'd13), .START_ROW(5'd23), .XOFF(XOFF), .YOFF(YOFF)) pl (
    CLOCK_50, reset_pos, frame_tick, move_en, want_dir, p_col, p_row, pdir, px, py,
    p_aligned, p_moving);

/* four enemies: red starts just outside the ghost house door, the other three
 * start inside the house and leave one after another:
 *   en0 red    - chases the player's tile
 *   en1 pink   - aims 2 tiles ahead of the player
 *   en2 cyan   - aims at (2 tiles ahead of the player) doubled away from red
 *   en3 orange - chases when more than 8 tiles away, otherwise runs to his corner */
wire [9:0] e0x, e0y, e1x, e1y, e2x, e2y, e3x, e3y;
wire [4:0] red_col, red_row;       // red's tile, used by cyan
wire [4:0] e1c, e1r, e2c, e2r, e3c, e3r;
wire [1:0] e0d, e1d, e2d, e3d;     // which way each one is moving (for its face)
enemy #(.START_COL(5'd13), .START_ROW(5'd11), .MODE(2'd0), .RELEASE_FRAMES(10'd0),
        .XOFF(XOFF), .YOFF(YOFF)) en0 (
    CLOCK_50, reset_pos, frame_tick, ghost_en[0], p_col, p_row, pdir, red_col, red_row,
    rnd[1:0], scared[0], go_home[0], red_col, red_row, e0d, e0x, e0y);
enemy #(.START_COL(5'd13), .START_ROW(5'd14), .MODE(2'd1), .RELEASE_FRAMES(10'd120),
        .XOFF(XOFF), .YOFF(YOFF)) en1 (
    CLOCK_50, reset_pos, frame_tick, ghost_en[1], p_col, p_row, pdir, red_col, red_row,
    rnd[3:2], scared[1], go_home[1], e1c, e1r, e1d, e1x, e1y);
enemy #(.START_COL(5'd11), .START_ROW(5'd14), .MODE(2'd2), .RELEASE_FRAMES(10'd240),
        .XOFF(XOFF), .YOFF(YOFF)) en2 (
    CLOCK_50, reset_pos, frame_tick, ghost_en[2], p_col, p_row, pdir, red_col, red_row,
    rnd[5:4], scared[2], go_home[2], e2c, e2r, e2d, e2x, e2y);
enemy #(.START_COL(5'd16), .START_ROW(5'd14), .MODE(2'd3), .RELEASE_FRAMES(10'd360),
        .XOFF(XOFF), .YOFF(YOFF)) en3 (
    CLOCK_50, reset_pos, frame_tick, ghost_en[3], p_col, p_row, pdir, red_col, red_row,
    rnd[7:6], scared[3], go_home[3], e3c, e3r, e3d, e3x, e3y);

/* collision: sprites closer than 10 pixels on both axes */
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

        near = (dx < 10'd10) && (dy < 10'd10);
    end
endfunction

/* which enemies the player is touching */
wire [3:0] hit = {near(px, py, e3x, e3y), near(px, py, e2x, e2y),
                  near(px, py, e1x, e1y), near(px, py, e0x, e0y)} & ~resting;
wire [3:0] eat    = hit & scared;            // touching a scared one: catch it
wire       deadly = |(hit & ~scared);        // touching a normal one: lose a life

/* eating dots: when the player is exactly on a tile */
wire [9:0] p_idx      = p_row * 5'd28 + p_col;
wire       eat_dot    = p_aligned && dots[p_idx];
wire       pellet_here = ((p_col == 5'd1)  && (p_row == 5'd3))  || ((p_col == 5'd26) && (p_row == 5'd3)) ||
                         ((p_col == 5'd1)  && (p_row == 5'd23)) || ((p_col == 5'd26) && (p_row == 5'd23));

/* points this frame: dot 1, power pellet 5, each caught enemy 10 */
reg [9:0] points;
always @(*) begin
    points = 10'd0;
    if (eat_dot) begin
        if (pellet_here)
            points = 10'd5;
        else
            points = 10'd1;
    end
    if (!deadly)
        points = points + 10'd10 * (eat[0] + eat[1] + eat[2] + eat[3]);
end

/* scared bits and timer for the next frame */
reg [3:0] scared_next;
reg [9:0] timer_next;
always @(*) begin
    scared_next = scared;
    timer_next  = scared_timer;
    if (scared_timer != 10'd0) begin
        timer_next = scared_timer - 10'd1;
        if (scared_timer == 10'd1)
            scared_next = 4'b0000;               // time is up
    end
    scared_next = scared_next & ~eat;            // caught ones go home normal
    if (eat_dot && pellet_here) begin
        scared_next = 4'b1111;                   // power pellet: everyone scared
        timer_next  = SCARED_FRAMES;
    end
end

always @(posedge CLOCK_50) begin
    respawn <= 1'b0;
    go_home <= 4'b0000;
    if (game_reset) begin
        state        <= S_READY;
        lives        <= 2'd3;
        score        <= 10'd0;
        dots         <= DOT_INIT;
        dots_left    <= TOTAL_DOTS;
        timer        <= 7'd0;
        scared       <= 4'b0000;
        scared_timer <= 10'd0;
        for (ri = 0; ri < 4; ri = ri + 1)
            rest_timer[ri] <= 7'd0;
    end else if (frame_tick) begin
        frame_cnt <= frame_cnt + 8'd1;
        case (state)
            S_READY:
                if (any_key) state <= S_PLAY;

            S_PLAY: begin
                if (eat_dot) begin
                    dots[p_idx] <= 1'b0;
                    dots_left   <= dots_left - 9'd1;
                end
                score <= score + points;

                if (deadly) begin
                    timer        <= 7'd0;
                    scared       <= 4'b0000;
                    scared_timer <= 10'd0;
                    state        <= S_DYING;
                end else begin
                    scared       <= scared_next;
                    scared_timer <= timer_next;
                    go_home      <= eat;            // caught enemies back to start
                    for (ri = 0; ri < 4; ri = ri + 1) begin
                        if (eat[ri])
                            rest_timer[ri] <= REST_FRAMES;
                        else if (rest_timer[ri] != 7'd0)
                            rest_timer[ri] <= rest_timer[ri] - 7'd1;
                    end
                    if (dots_left == 9'd0)
                        state <= S_WIN;
                end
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
                        for (ri = 0; ri < 4; ri = ri + 1)
                            rest_timer[ri] <= 7'd0;
                        state   <= S_READY;
                    end
                end
            end

            default: ;                                   // S_OVER / S_WIN: wait for SW[0] reset
        endcase
    end
end

/* player hop: normal, squashed, normal, stretched, 4 frames each, only while moving */
reg [1:0] ppose;
always @(*) begin
    ppose = 2'd0;                                    // normal
    if (move_en && p_moving) begin
        if (frame_cnt[3:2] == 2'd1)
            ppose = 2'd1;                            // squashed
        else if (frame_cnt[3:2] == 2'd3)
            ppose = 2'd2;                            // stretched
    end
end

/* -------------------------------------------------------------
 * Video
 * ------------------------------------------------------------- */
wire [23:0] rgb;
renderer draw (
    .h(h), .v(v), .visible(visible),
    .tcol(tcol), .trow(trow), .tx(tx), .ty(ty), .in_maze(in_maze),
    .dots(dots), .pellet_on(frame_cnt[4] || (state != S_PLAY)),
    .px(px), .py(py), .pdir(pdir), .ppose(ppose),
    .player_show((state != S_DYING) || frame_cnt[2]),
    .e0x(e0x), .e0y(e0y), .e1x(e1x), .e1y(e1y), .e2x(e2x), .e2y(e2y),
    .e3x(e3x), .e3y(e3y),
    .e0dir(e0d), .e1dir(e1d), .e2dir(e2d), .e3dir(e3d), .scared(scared),
    .scared_flash((scared_timer < WARN_FRAMES) && frame_cnt[3]),   // about to recover
    .ghost_show(~resting | {4{frame_cnt[3]}}),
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
assign LEDR[6:3] = scared;          // which enemies are scared
assign LEDR[7]   = (state == S_PLAY);
assign LEDR[8]   = (state == S_WIN);
assign LEDR[9]   = (state == S_OVER);

endmodule
