/*
 * ps2_keyboard.v
 * Reads a keyboard plugged into the DE1-SoC's PS/2 port and reports which of
 * the game's direction keys are held down:  W A S D  or the arrow keys.
 *
 * How PS/2 works: the keyboard drives its own clock (about 10-17 kHz).  On each
 * FALLING edge of PS2_CLK one bit is ready on PS2_DAT.  A byte is 11 bits:
 *     start (0), 8 data bits (lowest bit first), odd parity, stop (1)
 * Pressing a key sends its "make" code, e.g. 1D for W.  Releasing it sends F0
 * then the code (F0 1D).  Arrow keys put E0 in front (E0 75 = up arrow).
 *
 *   key         make code            key           make code
 *   W           1D                   up arrow      E0 75
 *   A           1C                   left arrow    E0 6B
 *   S           1B                   down arrow    E0 72
 *   D           23                   right arrow   E0 74
 *
 * (The number-pad 8/4/2/6 keys send the same codes without E0, so they work too.)
 */
module ps2_keyboard (
    input      clk,           // 50 MHz
    input      ps2_clk,       // straight from the PS2_CLK pin
    input      ps2_dat,       // straight from the PS2_DAT pin
    output reg up,            // 1 while the key is held
    output reg down,
    output reg left,
    output reg right
);

/* ---------- bring the keyboard's signals into our clock ---------- */
reg [2:0] clk_s = 3'b111;
reg [1:0] dat_s = 2'b11;
always @(posedge clk) begin
    clk_s <= {clk_s[1:0], ps2_clk};
    dat_s <= {dat_s[0], ps2_dat};
end
wire fall = (clk_s[2:1] == 2'b10);    // PS2_CLK just went from 1 to 0
wire bit_in = dat_s[1];

/* ---------- receive one 11-bit frame ---------- */
reg [3:0]  count   = 4'd0;            // how many bits of this frame we have
reg [10:0] frame   = 11'd0;           // bits arrive lowest first, so shift right
reg [15:0] idle    = 16'd0;           // clocks since the last falling edge
reg [7:0]  code    = 8'd0;
reg        got     = 1'b0;            // 1 for one clock when a good byte arrives

always @(posedge clk) begin
    got <= 1'b0;
    if (fall) begin
        idle  <= 16'd0;
        frame <= {bit_in, frame[10:1]};
        if (count == 4'd10) begin
            count <= 4'd0;
            /* frame[0] is the start bit, the new bit is the stop bit;
             * check start = 0, stop = 1 and odd parity over data + parity */
            if ((frame[1] == 1'b0) && (bit_in == 1'b1) && (^frame[10:2] == 1'b1)) begin
                code <= frame[9:2];
                got  <= 1'b1;
            end
        end else
            count <= count + 4'd1;
    end else begin
        /* no clock edge for about 1 ms: we must be between frames, so start over.
         * This also recovers if we ever miss a bit. */
        if (idle == 16'd50000)
            count <= 4'd0;
        else
            idle <= idle + 16'd1;
    end
end

/* ---------- turn codes into "key is held" flags ---------- */
reg releasing = 1'b0;                 // last byte was F0: the next code is a key release

initial begin
    up = 1'b0; down = 1'b0; left = 1'b0; right = 1'b0;
end

always @(posedge clk) begin
    if (got) begin
        if (code == 8'hF0)
            releasing <= 1'b1;
        else if (code == 8'hE0) begin
            // arrow-key prefix: nothing to do, the next byte says which arrow
        end else begin
            releasing <= 1'b0;
            case (code)
                8'h1D, 8'h75: up    <= !releasing;   // W or up arrow
                8'h1B, 8'h72: down  <= !releasing;   // S or down arrow
                8'h1C, 8'h6B: left  <= !releasing;   // A or left arrow
                8'h23, 8'h74: right <= !releasing;   // D or right arrow
                default: ;                           // any other key: ignore
            endcase
        end
    end
end

endmodule
