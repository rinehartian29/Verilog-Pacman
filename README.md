# Verilog Pac-Man

A Pac-Man-style maze game written entirely in Verilog hardware, with no processor and
no software, for the Terasic **DE1-SoC** FPGA board. The game is drawn on a VGA monitor
and played with the board's push buttons.

ECE 287 Digital System Design, Miami University, Fall 2026.

> **Status: work in progress.** The newest snapshot is
> [`versions/v5-keyboard`](versions/v5-keyboard). The project report
> will be in this repository's Wiki.

## What's in it so far (v5)

- 640 × 480 VGA output from the board's 50 MHz clock
- A 28 × 31 tile maze with a wrap-around tunnel, drawn with thin wall lines
- A player that moves with the KEY buttons and remembers a turn until the next corner
- Four enemies, each with its own way of choosing where to go, starting from a
  ghost house in the middle of the maze
- Dots, power pellets, a scared mode (enemies flash just before it ends), lives and a
  score on the seven-segment displays
- Play with the board's buttons or a PS/2 keyboard (W A S D or the arrow keys)
- Sprites with per-direction faces and a hop animation

## Repository layout

| Folder | What's in it |
|---|---|
| [`working/`](working) | The Quartus project we compile and edit day to day |
| [`versions/`](versions) | Saved snapshots of the design, one folder per milestone (see below) |
| [`experiments/`](experiments) | Ideas we tried that aren't part of the main design |
| [`tools/`](tools) | Helper scripts, such as the sprite generator |

### Versions

| Snapshot | What changed |
|---|---|
| [`v0-setup`](versions/v0-setup) | Board setup notes (pin dump) |
| [`v1`](versions/v1) | First playable version: maze, player, enemies, score |
| [`v2-maze-update`](versions/v2-maze-update) | New 28 × 31 maze with a wrap tunnel and four enemies |
| [`v3-models-animations`](versions/v3-models-animations) | Line walls, new sprites with animation, power pellets |
| [`v4-ghost-house`](versions/v4-ghost-house) | Enemies start in a ghost house and leave through a one-way door; scared enemies flash before they recover |
| [`v5-keyboard`](versions/v5-keyboard) | PS/2 keyboard control (W A S D or arrow keys) alongside the buttons |

Each snapshot folder is a complete Quartus project. It has the `.v` files, the
`.qpf` project file and the `.qsf` pin assignments.

## Building and running

You need Intel Quartus Prime (we use 23.1 Lite), a DE1-SoC board and a VGA monitor.
For keyboard control (v5), use a PS/2 keyboard in the board's PS/2 port. The DE1-SoC's
USB ports connect to the ARM processor, not the FPGA, so a USB keyboard won't work.

1. Open `maze_chase.qpf` from `working/` or from any folder in `versions/`.
2. Compile with **Processing → Start Compilation**.
3. Open **Tools → Programmer**, select `output_files/maze_chase.sof` on the
   `5CSEMA5` device, and click **Start**.
4. Plug a monitor into the board's VGA port and flip **SW[0]** up.

## Controls (v5)

| Input | Action |
|---|---|
| KEY[3] / KEY[2] / KEY[1] / KEY[0] | Left / up / down / right. Any key starts the game. |
| PS/2 keyboard: W A S D or arrow keys | Same as the buttons |
| SW[0] | Up = play, down = reset |
| SW[1] | Up = hard mode (faster enemies) |
| HEX2–HEX0 | Score |
| HEX5 | Lives left |
| LEDR | Lives, scared enemies, and game state |

## Changing the sprites

The sprites are drawn as text pictures in [`tools/sprites.txt`](tools/sprites.txt).
Edit a picture, run `python make_sprite_rom.py` in the `tools` folder, and copy the
generated `sprite_rom.v` into the project folder you're building.
