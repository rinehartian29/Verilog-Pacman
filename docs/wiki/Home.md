# Verilog Pac-Man on the DE1-SoC

**ECE 287 Digital System Design · Miami University · Fall 2026**<br>
**Team:** Ian Rinehart, Gabe Dershem<br>
**Code:** [github.com/rinehartian29/Verilog-Pacman](https://github.com/rinehartian29/Verilog-Pacman) (final design in [`working/`](https://github.com/rinehartian29/Verilog-Pacman/tree/main/working))

A Pac-Man-style maze game built entirely in Verilog hardware on a Terasic DE1-SoC FPGA board. There is no processor and no software: every pixel on the VGA monitor, every enemy decision and every point of score is produced by logic we wrote.

![The maze, drawn by the hardware](https://raw.githubusercontent.com/rinehartian29/Verilog-Pacman/main/docs/images/maze_full.png)
*The maze as the hardware draws it: 28 × 31 tiles, 300 dots, 4 power pellets, a ghost house with a pink door, and the wrap-around tunnel on the left and right. The characters are left out of this picture; see the demo video for gameplay.*

---

## Contents

1. [Demo video](#demo-video)
2. [The problem](#the-problem)
3. [Background](#background)
4. [Design](#design)
   - [Block diagram](#block-diagram)
   - [Clock and VGA timing](#clock-and-vga-timing)
   - [The maze and tiles](#the-maze-and-tiles)
   - [Movement](#movement)
   - [Game state machine](#game-state-machine)
   - [Enemy behaviour](#enemy-behaviour)
   - [Ghost house and scared mode](#ghost-house-and-scared-mode)
   - [Drawing the screen](#drawing-the-screen)
   - [Sprites](#sprites)
   - [PS/2 keyboard](#ps2-keyboard)
   - [Making it reliable on the board](#making-it-reliable-on-the-board)
   - [How to extend the design](#how-to-extend-the-design)
5. [Results](#results)
6. [Conclusion](#conclusion)
7. [Citations](#citations)

---

## Demo video

[![Watch the demo on YouTube](https://img.youtube.com/vi/a7CH3e4OLRo/0.jpg)](https://www.youtube.com/watch?v=a7CH3e4OLRo)

**▶ [Watch the demo on YouTube](https://www.youtube.com/watch?v=a7CH3e4OLRo)**

### On the board

| | |
|---|---|
| ![The game running on the board, enemies spread out](https://raw.githubusercontent.com/rinehartian29/Verilog-Pacman/main/docs/images/board_gameplay_1.jpg) | ![The game running on the board, player eating dots](https://raw.githubusercontent.com/rinehartian29/Verilog-Pacman/main/docs/images/board_gameplay_2.jpg) |
| *All four enemies have left the ghost house and are hunting the player. A power pellet blinks in the top-left corner.* | *The player clears the top corridor; the dots it has eaten are gone. The pink ghost-house door is in the middle.* |

---

## The problem

The goal of the project was to build a complete, playable arcade game on the DE1-SoC using only digital logic: finite state machines, combinational logic, counters and memories. We chose Pac-Man because it needs a bit of everything:

- **Video:** a steady 640 × 480 VGA signal, with the maze, dots and five moving characters drawn in real time.
- **Movement:** characters that move smoothly but stay locked to the corridors of a maze.
- **Decisions:** four enemies, each with its own rule for chasing the player.
- **Game rules:** dots, power pellets, scared enemies, score, lives, and win and game-over screens.
- **Input:** the board's push buttons, and a PS/2 keyboard.

Everything had to fit timing at the board's 50 MHz clock and behave the same way every time the board is programmed.

## Background

**Pac-Man** (Namco, 1980) is a maze game: the player eats every dot in the maze while four ghosts chase them. Eating one of the four large *power pellets* makes the ghosts scared for a few seconds, and the player can then catch them for extra points. The original ghosts each have a different personality, which comes from how each one picks a *target tile* to head for ([GameInternals](https://gameinternals.com/understanding-pac-man-ghost-behavior); [The Pac-Man Dossier](https://www.gamedeveloper.com/design/the-pac-man-dossier)). We used the same idea.

**VGA** sends a picture one pixel at a time, left to right and top to bottom, with horizontal and vertical sync pulses between lines and frames. For 640 × 480 at 60 Hz the pixel rate is about 25 MHz, and each line and frame has a fixed number of blank pixels around the sync pulse ([TinyVGA](http://tinyvga.com/vga-timing/640x480@60Hz)). The DE1-SoC has a video DAC that turns our 8-bit red, green and blue values into the analog VGA signal ([DE1-SoC User Manual](https://www.terasic.com.tw/cgi-bin/page/archive.pl?Language=English&No=836&PartNo=4)).

The FPGA has **no frame buffer** in our design. Instead, the colour of each pixel is worked out *while the beam is drawing it*, from the pixel's position and the current game state. This is often called "racing the beam", and it shapes the whole design: the renderer is one large block of combinational logic that must give an answer for every pixel in time.

---

## Design

### Block diagram

```mermaid
flowchart LR
    CLK[CLOCK_50] --> TIM[vga_timing<br/>sync + current tile]
    KEY[KEY buttons] --> SYNC[2-FF synchronisers]
    PS2[PS/2 keyboard] --> KB[ps2_keyboard]
    SW[SW switches] --> SYNC
    SYNC --> TOP
    KB --> TOP
    subgraph TOP [maze_chase - top level]
        FSM[Game FSM<br/>score, lives, dots,<br/>scared timer]
        PL[player]
        EN[enemy x4<br/>red, pink, cyan, orange]
        LFSR[LFSR<br/>random tie-breaks]
    end
    ROM[(maze_rom)] --> PL
    ROM --> EN
    TIM --> REN
    FSM --> REN[renderer]
    PL --> REN
    EN --> REN
    SPR[(sprite_rom)] --> REN
    ROM --> REN
    REN --> VGA[VGA DAC → monitor]
    FSM --> HEX[HEX displays + LEDs]
```

| Module | Lines | What it does |
|---|---|---|
| [`maze_chase.v`](https://github.com/rinehartian29/Verilog-Pacman/blob/main/working/maze_chase.v) | 439 | Top level: inputs, game state machine, score, lives, scared timer, collisions, outputs |
| [`vga_timing.v`](https://github.com/rinehartian29/Verilog-Pacman/blob/main/working/vga_timing.v) | 95 | VGA sync counters, plus which maze tile the current pixel is in |
| [`maze_rom.v`](https://github.com/rinehartian29/Verilog-Pacman/blob/main/working/maze_rom.v) | 63 | The maze: one bit per tile, 1 = wall |
| [`player.v`](https://github.com/rinehartian29/Verilog-Pacman/blob/main/working/player.v) | 141 | Player movement, buffered turns, wall checks |
| [`enemy.v`](https://github.com/rinehartian29/Verilog-Pacman/blob/main/working/enemy.v) | 299 | Enemy movement and target choice; one module used four times with a different `MODE` |
| [`renderer.v`](https://github.com/rinehartian29/Verilog-Pacman/blob/main/working/renderer.v) | 206 | Colour of every pixel: wall lines, door, dots, pellets, sprites |
| [`sprite_rom.v`](https://github.com/rinehartian29/Verilog-Pacman/blob/main/working/sprite_rom.v) | 313 | 15 × 15 character pictures, 2 bits per pixel |
| [`ps2_keyboard.v`](https://github.com/rinehartian29/Verilog-Pacman/blob/main/working/ps2_keyboard.v) | 98 | PS/2 receiver and key decoder |
| [`seven_segment.v`](https://github.com/rinehartian29/Verilog-Pacman/blob/main/working/seven_segment.v) | 39 | Digit to seven-segment pattern |
| [`maze_chase.sdc`](https://github.com/rinehartian29/Verilog-Pacman/blob/main/working/maze_chase.sdc) | 6 | Tells the timing analyser the clock is 50 MHz |

Everything runs on the single 50 MHz clock. Slower events use **enable pulses** instead of separate clocks: `pix_en` is high every other clock (25 MHz pixels), and `frame_tick` is high for one clock per frame (60 Hz). All game movement happens on `frame_tick`.

### Clock and VGA timing

`clk25` toggles on every 50 MHz edge and is sent out as `VGA_CLK`. `vga_timing` counts `h` (0–799) and `v` (0–524) on each pixel enable:

|  | Visible | Front porch | Sync | Back porch | Total |
|---|---|---|---|---|---|
| Horizontal (pixels) | 640 | 16 | 96 | 48 | 800 |
| Vertical (lines) | 480 | 10 | 2 | 33 | 525 |

The colour outputs are registered on the pixel enable, so they are stable when the DAC samples them. `frame_tick` fires at `h = 0, v = 480`, the start of the vertical blank, so the game updates while nothing is being drawn.

### The maze and tiles

The maze is 28 × 31 tiles of 15 × 15 pixels (420 × 465 pixels), centred on the screen at `XOFF = 110`, `YOFF = 7`. `maze_rom` stores each row as a 28-bit constant written so that the bits look like the maze:

```verilog
5'd0 : bits = 28'b1111111111111111111111111111;
5'd1 : bits = 28'b1000000000000110000000000001;
5'd2 : bits = 28'b1011110111110110111110111101;
```

Row 14 is open at both ends, which is the wrap tunnel. Rows outside 0–30 read as wall.

Dividing the pixel position by 15 to find the tile would be slow in hardware. Instead, `vga_timing` keeps **tile counters** that step along with the beam: `tx` counts 0–14 inside a tile, and when it wraps `tcol` goes up by one. The same happens vertically with `ty` and `trow`. So for every pixel the renderer already knows which tile it is in (`tcol`, `trow`) and where inside the tile (`tx`, `ty`).

The dots are an 868-bit register (`28 × 31`), one bit per tile, indexed by `row * 28 + col`. It starts as the constant `DOT_INIT` (300 dots), and a bit is cleared when the player eats that dot.

### Movement

The player and enemies store their position as a **tile** (`col`, `row`) plus an **offset** inside it (`subx`, `suby`, 0–14). They move one pixel per frame. Screen position is `XOFF + col × 15 + subx`, where `× 15` is done as `col × 16 − col`, a shift and a subtract.

A character can only **turn when it is exactly on a tile** (`subx = suby = 0`, called `aligned`), and only into a direction where the next tile is not a wall. This is what keeps everyone inside the corridors. The player's last pressed direction is remembered in `want_dir`, so you can press a turn early and the player takes it at the next corner. Reversing is always allowed.

```verilog
if (aligned && !wall_n[want_dir])
    next_dir = want_dir;                 // turn at a corner
else if (want_dir == (dir ^ 2'b01))
    next_dir = want_dir;                 // reversing is always allowed
else
    next_dir = dir;                      // keep going
```

Directions are coded `UP = 0, DOWN = 1, LEFT = 2, RIGHT = 3`, so `dir ^ 2'b01` is always the opposite direction. Each character looks up the four tiles around it with four small copies of `maze_rom`. Moving left from column 0 goes to column 27 (and the other way round), which makes the tunnel work.

### Game state machine

```mermaid
stateDiagram-v2
    [*] --> READY
    READY --> PLAY: any direction pressed
    PLAY --> DYING: touched a normal enemy
    PLAY --> WIN: last dot eaten
    DYING --> READY: after 1.5 s, lives left
    DYING --> OVER: after 1.5 s, no lives left
    WIN --> READY: SW[0] down then up
    OVER --> READY: SW[0] down then up
```

| State | What happens | Screen |
|---|---|---|
| `S_READY` | Everyone waits at their start positions | Normal maze |
| `S_PLAY` | Characters move; dots, pellets, collisions and score are handled | Normal maze, pellets blink |
| `S_DYING` | 90-frame (1.5 s) pause; the player blinks | Player blinks |
| `S_OVER` | Out of lives; waits for reset | Maze turns red |
| `S_WIN` | All 300 dots eaten; waits for reset | Maze flashes white |

Scoring is 1 point per dot, 5 per power pellet and 10 per caught enemy, shown on HEX2–HEX0. Lives (3 at the start) are on HEX5 and LEDR[2:0].

**Collisions** use a simple box test: the player touches an enemy if their screen positions are less than 10 pixels apart on both axes. Touching a scared enemy catches it, and touching a normal one costs a life.

#### One state register, plus flags only where they fit

The overall game state is **one 3-bit register**, not a set of separate flags like `playing`, `dying` and `game_over`:

```verilog
localparam S_READY = 3'd0, S_PLAY = 3'd1, S_DYING = 3'd2, S_OVER = 3'd3, S_WIN = 3'd4;
reg [2:0] state = S_READY;
```

**Why not flags?** With four separate flags there are 2⁴ = 16 combinations, but only 5 mean anything. Nothing would stop `playing` and `game_over` from both being 1, and every piece of logic that reads them could react differently. Each transition would have to set and clear several flags in step, so forgetting one, or a bad power-up value, could leave the game in a combination no transition expects. A single state register avoids all of this:

- The game is always in **exactly one** state.
- Every transition is **one assignment** (`state <= S_DYING;`), and all of them are in one `case` statement, so the whole game flow can be read in one place.
- Signals that look like flags are **decoded from `state`**, not stored: `LEDR[7] = (state == S_PLAY)`, `LEDR[9] = (state == S_OVER)`, and the renderer's `game_over = (state == S_OVER)`. They can never disagree.

**Where we did use flags.** Some conditions really are independent, and there flags are the better fit:

| Flag | Meaning | Why a flag |
|---|---|---|
| `scared[3:0]` | 1 bit per enemy: scared | Catching one enemy ends only its scared mode. One `S_SCARED` state can't say "pink and cyan scared, red and orange not"; covering every mix would take 16 states |
| `resting[3:0]` | 1 bit per enemy: resting after being caught | Independent per enemy. Not stored: it is `rest_timer != 0` |
| `respawn`, `go_home[3:0]` | One-clock pulses | Events, not states |

Scared mode is therefore a flag-based sub-state of `S_PLAY`, kept in `scared[3:0]` plus `scared_timer`. The trade-off is that the bits and the timer are separate state that must stay in step: if the timer ran out and the bits were not cleared, enemies would stay scared forever. To prevent that, `scared_next` and `timer_next` are worked out together in one block and stored on the same `frame_tick`.

The rule we followed: **mutually exclusive conditions go in a state register; independent ones can be flags.**

### Enemy behaviour

All four enemies are the same `enemy` module with a different `MODE` parameter. Each one picks a **target tile**, and at every tile it reaches, it looks at the open directions (never turning straight back) and picks the one whose next tile is **closest to the target**. Distance is Manhattan distance, `|Δcol| + |Δrow|`, which needs only subtractors and an adder.

| Enemy | `MODE` | Target tile |
|---|---|---|
| Red | 0 | The player's tile |
| Pink | 1 | Two tiles ahead of the player, in the direction the player faces |
| Cyan | 2 | Take the point two tiles ahead of the player, draw a line from red to it, and double it: `2 × ahead − red` |
| Orange | 3 | The player's tile when more than 8 tiles away; otherwise its corner, tile (1, 29) |

```verilog
2'd2: begin                           // cyan: red -> point, doubled
    tc = (ahead_c <<< 1) - redc_s;    // red + 2*(point - red) = 2*point - red
    tr = (ahead_r <<< 1) - redr_s;
end
```

Targets can be off the board (for example two tiles ahead of a player at the edge), so they are 8-bit signed numbers. When two directions are equally good, the first one checked wins, and the starting point of the check is chosen by 2 random bits from an LFSR, so the enemies don't always break ties the same way.

Normally the enemies move on 3 out of every 4 frames (75 % of the player's speed). With **SW[1] up (hard mode)** they move every frame.

### Ghost house and scared mode

![Ghost house close-up](https://raw.githubusercontent.com/rinehartian29/Verilog-Pacman/main/docs/images/ghost_house_zoom.png)
*The ghost house: interior rows 13–15, columns 11–16, with the pink door at the top over columns 13–14.*

Red starts just outside the house; pink, cyan and orange start inside and are released after 120, 240 and 360 frames (2, 4 and 6 seconds). Inside the house an enemy always targets tile (13, 11), just above the door. The **door is one-way**: the house tiles are walls in the ROM, and `enemy.v` opens them only while the enemy is inside, so enemies can leave but never walk back in.

```verilog
interior   = (r >= 5'd13) && (r <= 5'd15) && (c >= 5'd11) && (c <= 5'd16);
door       = (r == 5'd12) && ((c == 5'd13) || (c == 5'd14));
house_open = interior || (door && leaving);
```

Eating a **power pellet** sets all four scared bits and loads a 360-frame (6 s) timer. While scared, an enemy:

- turns around at once (in the original game, this is how players can tell the ghosts have just become scared),
- moves at half speed,
- picks the direction **farthest** from its target instead of the closest, by flipping every distance to `255 − distance`,
- for the last 120 frames, flashes between the scared colour and its own colour as a warning.

A caught enemy goes back to its start position and **rests for 2 seconds**: it doesn't move, can't hurt the player, and blinks. This rest was added after testing showed that an enemy caught next to the house could come straight back out and catch the player.

### Drawing the screen

`renderer` is purely combinational. For each pixel it decides, in priority order: **player → enemies → dots and pellets → wall lines → black.**

**Wall lines.** Real Pac-Man draws its walls as thin outlines rather than solid blocks. We get the same look without storing any picture: for a pixel inside a wall tile, the renderer looks at the 8 tiles around it (nine `maze_rom` copies in total) and works out how far the pixel is from the nearest **open** tile:

- `near` = some open tile is less than 3 pixels away
- `band` = some open tile is less than 5 pixels away
- the pixel is part of a line when it is in a wall tile, in the `band` and not `near`

For the four diagonal neighbours the distance is to the corner, so it uses `a² + b² < 9` and `a² + b² < 25`. This rounds the outside corners.

```verilog
wire is_line = in_maze && w_c && band && !near;
```

![Wall lines on the tile grid](https://raw.githubusercontent.com/rinehartian29/Verilog-Pacman/main/docs/images/wall_grid.png)
*Top-left corner of the maze, zoomed in. White lines are tile edges, grey tiles are walls. The blue line sits 3 pixels back from every open tile, is 2 pixels wide, and curves around corners.*

The line on the ghost house's top edge over columns 13–14 is drawn pink: that is the door. Dots are a 3 × 3 square in the middle of the tile, and power pellets are a blinking circle about 7 pixels across.

### Sprites

All characters are 15 × 15 pictures in `sprite_rom`, stored at **2 bits per pixel**:

| Code | Meaning | Colour |
|---|---|---|
| 0 | See-through | Whatever is behind it |
| 1 | Body | Player yellow, or the enemy's colour (scared: blue) |
| 2 | Black | Eyes, mouth |
| 3 | Accent | White highlight, or the scared enemy's sweat drop |

| `sel` | Picture |
|---|---|
| 0–3 | Enemy facing up / down / left / right (eyes look that way) |
| 4 | Enemy, scared |
| 8–11 | Player, normal pose, facing up / down / left / right |
| 12–15 | Player, squashed pose |
| 16–19 | Player, stretched pose |

![Ghost sprites: facing up, down, left, right, and scared](https://raw.githubusercontent.com/rinehartian29/Verilog-Pacman/main/docs/images/sprites_ghost.png)
*The five enemy pictures (sel 0–4), shown in red. The same pictures are used for all four enemies; the renderer picks the colour.*

![Player sprites: normal, squashed and stretched poses in each direction](https://raw.githubusercontent.com/rinehartian29/Verilog-Pacman/main/docs/images/sprites_player.png)
*The twelve player pictures (sel 8–19): normal, squashed and stretched poses, each facing up, down, left and right.*

Each row of a picture is one 30-bit constant, with a text picture of the row in its comment. The colours are not in the ROM; `renderer` turns the codes into colours, so the same enemy picture is used for all four enemies.

The player **animates while moving**: every 4 frames it cycles normal → squashed → normal → stretched, chosen from the frame counter.

**Tools.** To make the sprites easier to change, we wrote [`tools/make_sprite_rom.py`](https://github.com/rinehartian29/Verilog-Pacman/tree/main/tools), which turns text pictures in `sprites.txt` into `sprite_rom.v`, and a browser-based sprite editor that paints the pictures and exports `sprite_rom.v`. The final sprites were edited directly in `sprite_rom.v`.

### PS/2 keyboard

The DE1-SoC's USB ports are wired to the ARM processor, not the FPGA, so a USB keyboard can't be read by FPGA logic without software. The board does have a **PS/2 port** wired to the FPGA (pins `PS2_CLK` = AD7, `PS2_DAT` = AE7), so we used a PS/2 keyboard.

The keyboard drives its own clock (about 10–17 kHz). On each falling edge of `PS2_CLK` there is one bit on `PS2_DAT`. A byte is 11 bits: start (0), 8 data bits (lowest first), odd parity, stop (1) ([Chapweske, *The PS/2 Mouse/Keyboard Protocol*](https://www.burtonsys.com/ps2_chapweske.htm)). `ps2_keyboard`:

1. Synchronises `PS2_CLK` and `PS2_DAT` to the 50 MHz clock and spots falling edges.
2. Shifts in 11 bits, then checks the start, stop and parity bits.
3. If no edge arrives for 1 ms (50,000 clocks), starts the frame over. This recovers from a missed bit.
4. Turns codes into "held" flags. `F0` means the next code is a key release, and `E0` comes before arrow-key codes.

```verilog
if ((frame[1] == 1'b0) && (bit_in == 1'b1) && (^frame[10:2] == 1'b1)) begin
    code <= frame[9:2];
    got  <= 1'b1;
end
```

| Key | Code | Key | Code |
|---|---|---|---|
| W | `1D` | Up arrow | `E0 75` |
| A | `1C` | Left arrow | `E0 6B` |
| S | `1B` | Down arrow | `E0 72` |
| D | `23` | Right arrow | `E0 74` |

The keyboard flags are ORed with the buttons, so both work at the same time. The game only listens; `PS2_CLK` and `PS2_DAT` are never driven.

### Making it reliable on the board

Early versions worked in simulation but misbehaved on the board: the characters started part-way into walls, and the score and lives started at random values until the first death. The causes and fixes:

| Problem | Cause | Fix |
|---|---|---|
| Random score and lives on start-up | Switches went straight into the logic, unsynchronised | Two flip-flop **synchronisers** on SW and KEY, plus a 16-clock **power-on reset** |
| Characters clipping into walls | The enemy's direction choice (target, 4 distances, compare, pick) was about 27 logic levels deep, too slow for one 20 ns clock, and the random bits changed every clock | The random bits are sampled **once per frame**, and the direction decision is **registered** (`move_dir`) so the move uses last clock's stable answer |
| Timing analyser not checking the clock | No timing constraints file | Added `maze_chase.sdc` with `create_clock -period 20.000` |

```verilog
/* random bits for the enemies: only change once per frame, so the enemy
 * logic has a whole frame to settle instead of one 20 ns clock */
always @(posedge CLOCK_50)
    if (frame_tick)
        rnd <= lfsr[7:0];
```

### How to extend the design

| To change… | Edit | Notes |
|---|---|---|
| The maze layout | `maze_rom.v` rows, and `DOT_INIT` / `TOTAL_DOTS` in `maze_chase.v` | Each `1` is a wall. Wall lines update automatically. Keep the ghost house at rows 12–15, columns 11–16, or update `house_open` in `enemy.v` |
| A character's picture | `sprite_rom.v` | Keep every picture 15 × 15; codes 0–3 as in the table above |
| Colours | The `always @(*)` block at the end of `renderer.v` | 24-bit `RRGGBB` |
| Enemy speed | `enemy_en` and `ghost_en` in `maze_chase.v` | Based on `frame_cnt` bits |
| How long scared lasts | `SCARED_FRAMES`, `WARN_FRAMES` in `maze_chase.v` | 60 frames = 1 second |
| A new enemy behaviour | Add a `MODE` case in the target block of `enemy.v` | Set `tc`, `tr` to the target tile |
| Points | The `points` block in `maze_chase.v` | Score is 10 bits (max 999 on the display) |
| Another key | The `case (code)` in `ps2_keyboard.v` | Look up the key's scan code (set 2) |

Ideas we didn't get to: fruit bonuses, the arcade's "scatter" mode where enemies return to their corners for a while, increasing speed with each level, and sound through the board's audio codec.

---

## Results

**The game is complete and runs on the board.** All features listed in [The problem](#the-problem) work on the DE1-SoC with a VGA monitor, using either the buttons or a PS/2 keyboard. See the [demo video](#demo-video).

### Verification

We tested each version in simulation with [Verilator](https://www.veripool.org/verilator/) testbenches before loading it on the board, then played it on the board.

| Test | What it checks | Result on the final code |
|---|---|---|
| Gameplay run (about 900 frames) | Player and all 4 enemies stay on the tile grid and never enter a wall; enemies leave the house and never walk back in; power pellet scares all 4; the warning flash starts in the last 2 s, not before | **0 errors** |
| Keyboard decoder | 12 cases: W, A, S, D and the arrow keys; presses and releases; two keys held at once; an unused key (must be ignored); a byte with bad parity (must be ignored) | **12 / 12 passed** |
| Wall lines | Hardware frame compared pixel by pixel with a Python model of the same rule | **15,750 / 15,750 line pixels match** |
| Board test | Played repeatedly from power-on, through deaths, wins and game overs, both input methods | Works; no clipping or random start values |

### Metrics

| Metric | Value |
|---|---|
| Resolution / refresh | 640 × 480 at 60 Hz |
| Maze | 28 × 31 tiles, 15 × 15 pixels each; 300 dots, 4 power pellets |
| Characters | 1 player + 4 enemies, 20 sprite pictures |
| Verilog | 1,693 lines in 9 modules |
| Player speed | 60 pixels/s (4 tiles/s) |
| Enemy speed | 45 px/s normal, 60 px/s hard mode, 30 px/s scared |
| Scared time | 6 s (last 2 s flashing) |
| Enemy release times | 0, 2, 4, 6 s |
| Clock | 50 MHz (single clock domain, with enables) |
| Logic (ALMs) | 2,523 of 32,070 (8 %) |
| Registers | 769 |
| Pins | 98 of 457 (21 %) |
| Block memory | 0 bits (all ROMs and the dot map are built from logic and registers) |
| DSP blocks | 5 of 87 (6 %), for the multiplies such as `row × 28` and the squared distances |
| Fmax (slow 1100 mV, 85 °C model) | **52.78 MHz**, above the 50 MHz clock, so the design meets timing |

The whole game uses under a tenth of the FPGA. The tightest timing path still has about 1 ns to spare at the worst-case temperature and voltage, after the fixes described in [Making it reliable on the board](#making-it-reliable-on-the-board).

### Development history

| Version | What changed |
|---|---|
| [v1](https://github.com/rinehartian29/Verilog-Pacman/tree/main/versions/v1) | First playable version: maze, player, enemies, score |
| [v2](https://github.com/rinehartian29/Verilog-Pacman/tree/main/versions/v2-maze-update) | 28 × 31 maze with a wrap tunnel, four enemies with their own targets; reliability fixes |
| [v3](https://github.com/rinehartian29/Verilog-Pacman/tree/main/versions/v3-models-animations) | Line walls, sprites with direction and animation, power pellets |
| [v4](https://github.com/rinehartian29/Verilog-Pacman/tree/main/versions/v4-ghost-house) | Ghost house with one-way door, warning flash, rest after being caught |
| [v5](https://github.com/rinehartian29/Verilog-Pacman/tree/main/versions/v5-keyboard) | PS/2 keyboard control |
| [v6 (final)](https://github.com/rinehartian29/Verilog-Pacman/tree/main/versions/v6-final) | Final sprites and colours |

---

## Conclusion

We built a complete Pac-Man-style game in pure hardware: a VGA display drawn in real time, a tile maze with smooth movement, four enemies with distinct chasing rules, a ghost house, scared mode, scoring, lives, and keyboard control.

The biggest lessons:

- **Simulation is not the board.** Our first versions passed simulation but started in random states on the board. Synchronising every input, adding a power-on reset and giving the timing analyser a clock constraint fixed problems that simulation could never show.
- **Long combinational paths need to be broken up.** The enemy decision logic was too deep for one clock. Registering its result cost nothing visible (the decision is only used once per frame) and made the design reliable.
- **Computing instead of storing.** Drawing walls from the tile map, and finding tiles with counters instead of division, kept the design small and let us change the maze by editing one file.
- **Small tools pay off.** The sprite generator and sprite editor made the art much faster to change than editing bit patterns by hand.

---

## Citations

Design elements we borrowed or based our work on:

1. **Pac-Man** (Namco, 1980; © Bandai Namco Entertainment). The game concept, rules, maze layout, ghost colours and personalities, and the designs our final sprites recreate. This is a non-commercial student recreation.

2. **VGA 640 × 480 @ 60 Hz timing**, [TinyVGA](http://tinyvga.com/vga-timing/640x480@60Hz). Used for the sync numbers in `vga_timing.v`:
   ```verilog
   assign hsync_n = ~((h >= 10'd656) && (h < 10'd752));   // 640 + 16 front porch, 96 sync
   assign vsync_n = ~((v >= 10'd490) && (v < 10'd492));   // 480 + 10 front porch, 2 sync
   ```

3. **Ghost targeting**, Chad Birch, [*Understanding Pac-Man Ghost Behavior*](https://gameinternals.com/understanding-pac-man-ghost-behavior), GameInternals, and Jamey Pittman, [*The Pac-Man Dossier*](https://www.gamedeveloper.com/design/the-pac-man-dossier). Used for the target-tile rule and each ghost's target in `enemy.v` (we simplified pink to 2 tiles ahead and used Manhattan distance):
   ```verilog
   2'd2: begin                           // cyan: red -> point, doubled
       tc = (ahead_c <<< 1) - redc_s;
       tr = (ahead_r <<< 1) - redr_s;
   end
   ```

4. **16-bit LFSR**, [Wikipedia: Linear-feedback shift register](https://en.wikipedia.org/wiki/Linear-feedback_shift_register). The taps (16, 14, 13, 11) and the `0xACE1` seed come from the Fibonacci LFSR example there:
   ```verilog
   reg [15:0] lfsr = 16'hACE1;
   always @(posedge CLOCK_50)
       lfsr <= {lfsr[14:0], lfsr[15] ^ lfsr[13] ^ lfsr[12] ^ lfsr[10]};
   ```

5. **PS/2 protocol and scan codes**, Adam Chapweske, [*The PS/2 Mouse/Keyboard Protocol*](https://www.burtonsys.com/ps2_chapweske.htm). Used for the frame format, parity check and set-2 scan codes in `ps2_keyboard.v` (see [PS/2 keyboard](#ps2-keyboard)).

6. **DE1-SoC board**, Terasic, [*DE1-SoC User Manual*](https://www.terasic.com.tw/cgi-bin/page/archive.pl?Language=English&No=836&PartNo=4). Pin assignments (in `maze_chase.qsf`), VGA DAC and PS/2 port details.

7. **`seven_segment.v`**, from our own earlier ECE 287 lab, reused unchanged.

8. **AI assistance.** We used Claude (Anthropic) to help write and debug the Verilog, write the Verilator testbenches, build the sprite tools, and draft this report. All designs were tested by us on the board.
