# Verilog Pac-Man

A Pac-Man-style maze game written entirely in Verilog hardware, with no processor and
no software, for the Terasic **DE1-SoC** FPGA board. The game is drawn on a VGA monitor
and played with the board's push buttons or a PS/2 keyboard.

ECE 287 Digital System Design, Miami University, Fall 2026.

![The maze as drawn by the hardware](docs/images/maze_full.png)

**📄 Project report:** [Wiki](https://github.com/rinehartian29/Verilog-Pacman/wiki)
**▶ Demo video:** see the report

## Features

- 640 × 480 VGA output at 60 Hz, generated from the board's 50 MHz clock
- A 28 × 31 tile maze with a wrap-around tunnel, drawn with thin wall lines
- A player that remembers your next turn and takes it at the next corner
- Four enemies, each with its own way of choosing where to go:
  - red chases the player
  - pink aims two tiles ahead of the player
  - cyan works out its target from the player and red together
  - orange chases from far away and runs to its corner up close
- A ghost house in the middle of the maze with a one-way door; the enemies leave it one at a time
- 300 dots and 4 power pellets; the enemies become scared, then flash as a warning before they recover
- Score on the seven-segment displays, 3 lives, win and game-over screens
- Control from the board's buttons or a PS/2 keyboard (W A S D or the arrow keys)

## Quick start

You need Intel Quartus Prime (we use 23.1 Lite), a DE1-SoC board and a VGA monitor.

1. Open `working/maze_chase.qpf` in Quartus.
2. Compile with **Processing → Start Compilation**.
3. Open **Tools → Programmer**, select `output_files/maze_chase.sof` on the
   `5CSEMA5` device, and click **Start**.
4. Plug a monitor into the board's VGA port, flip **SW[0]** up, and press any direction to start.

For keyboard control, plug a **PS/2** keyboard into the board's PS/2 port. The DE1-SoC's
USB ports connect to the ARM processor, not the FPGA, so a USB keyboard won't work.

## Controls

| Input | Action |
|---|---|
| KEY[3] / KEY[2] / KEY[1] / KEY[0] | Left / up / down / right. Any direction starts the game. |
| PS/2 keyboard: W A S D or arrow keys | Same as the buttons |
| SW[0] | Up = play, down = reset the game |
| SW[1] | Up = hard mode (enemies at full speed) |

| Output | Shows |
|---|---|
| HEX2–HEX0 | Score (dot 1, power pellet 5, enemy 10) |
| HEX5 | Lives left |
| LEDR[2:0] | Lives |
| LEDR[6:3] | Which enemies are scared |
| LEDR[7] / LEDR[8] / LEDR[9] | Playing / won / game over |

## Repository layout

| Folder | What's in it |
|---|---|
| [`working/`](working) | The final Quartus project; open this one to build the game |
| [`versions/`](versions) | Saved snapshots of the design, one folder per milestone (see below) |
| [`experiments/`](experiments) | Ideas we tried that aren't part of the final design |
| [`docs/images/`](docs/images) | Pictures used in the report |
| [`tools/`](tools) | The sprite text file and the script that turns it into `sprite_rom.v` |

### Source files

| File | What it does |
|---|---|
| `maze_chase.v` | Top level: inputs, game state machine, score, lives, scared timer, collisions, displays |
| `vga_timing.v` | 640 × 480 sync signals, plus which maze tile the current pixel is in |
| `maze_rom.v` | The maze layout: one bit per tile, 1 = wall |
| `player.v` | Player movement, turning and wall checks |
| `enemy.v` | Enemy movement and target choice (one module, four copies with different `MODE`s) |
| `renderer.v` | Works out the colour of every pixel: wall lines, dots, pellets, sprites |
| `sprite_rom.v` | The 15 × 15 character pictures, 2 bits per pixel |
| `ps2_keyboard.v` | Reads the PS/2 keyboard and reports which direction keys are held |
| `seven_segment.v` | Digit to seven-segment pattern |
| `maze_chase.sdc` | Clock constraint (50 MHz) for the timing analyser |

### Versions

| Snapshot | What changed |
|---|---|
| [`v0-setup`](versions/v0-setup) | Board setup notes (pin dump) |
| [`v1`](versions/v1) | First playable version: maze, player, enemies, score |
| [`v2-maze-update`](versions/v2-maze-update) | New 28 × 31 maze with a wrap tunnel and four enemies |
| [`v3-models-animations`](versions/v3-models-animations) | Line walls, new sprites with animation, power pellets |
| [`v4-ghost-house`](versions/v4-ghost-house) | Enemies start in a ghost house and leave through a one-way door; scared enemies flash before they recover |
| [`v5-keyboard`](versions/v5-keyboard) | PS/2 keyboard control (W A S D or arrow keys) alongside the buttons |
| [`v6-final`](versions/v6-final) | **Final version:** new character sprites and colours, original maze row restored |

Each snapshot folder is a complete Quartus project with the `.v` files, the `.qpf`
project file, the `.qsf` pin assignments and the `.sdc` timing file. `v6-final` and
`working/` hold the same code.

## Changing the sprites

Each sprite is a 15 × 15 picture with 2 bits per pixel (see the comment at the top of
`sprite_rom.v`). There are two ways to change them:

- Edit the `bits` rows in `sprite_rom.v` directly. Each row has a text picture in its comment.
- Draw them as text in [`tools/sprites.txt`](tools/sprites.txt), run
  `python make_sprite_rom.py` in the `tools` folder, and copy the generated
  `sprite_rom.v` into `working/`. (`sprites.txt` holds the v5 designs; the final
  sprites were edited directly in `sprite_rom.v`.)

The [report](https://github.com/rinehartian29/Verilog-Pacman/wiki) explains how to
extend the rest of the design.

## Credits

Pac-Man and its characters, maze and gameplay are © Bandai Namco Entertainment. This is
a student recreation for a class project. Full citations for borrowed design elements
are in the [report](https://github.com/rinehartian29/Verilog-Pacman/wiki#citations).
