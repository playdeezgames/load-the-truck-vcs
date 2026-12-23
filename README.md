# Load the Truck for the VCS

Play it: https://playdeezgames.github.io/load-the-truck-vcs/

[Load the Truck](https://github.com/playdeezgames/load-the-truck) on an Atari 2600, in first person. Carry every box into the truck, shut its doors, and see how long it took. Made to run in the [VCS Emulator](https://github.com/playdeezgames/vcs-emulator); not tried on real hardware.

- **Joystick:** up and down walk, left and right turn. Tap the button to pick up, put down or shut the doors (it acts when let go). Hold it and push left or right to sidestep. Press the button to start, and again after the results for the next truck. Reset starts over.
- **On screen:** the arrow marks the box you would take or the place you would put one. The orange box is in your hands. The bar fills as the truck does, and turns white when it is full. Above it are the time, in minutes and seconds, and which way you face.

## Build

Needs the `vcs-emulator` and `load-the-truck` repos next to this one.

- `tools/build.py` makes `build/load-the-truck.a26` (16K, M Network E7 board, 2K of RAM).
- `tools/test.sh [picture folder]` plays it in the emulator beside the real game's rules: 360 random moves and a whole truck, in six parts side by side. It checks the state and the counts after every move, that every frame is 262 lines, that the stack stays clear of the variables, and every block of the screens it samples. About a minute on an idle machine.
- `tools/pages.sh` builds `docs/`, the page GitHub Pages serves: the emulator with the cartridge already in it. Commit and push `docs/` to update it.

## How it works

- The picture is 40 by 40 playfield blocks. `tools/shapes.py` draws every box stack at every place it can stand relative to the player, ahead of time, with the real game's camera. The left side reuses the right side's pictures, because the playfield is mirrored.
- The cartridge draws walls, then boxes from far to near, into cartridge RAM between frames, and shows the picture when it is whole.
- `tools/cards.py` holds the title, the results and the digits.
- Each row of blocks has one colour for lines and boxes and one behind them. That is why a wall's line turns yellow beside a box.

## Simplified from the real game

- The doors close from the sides toward the middle instead of swinging.
- Seen from the side, the truck's opening is an outline: boxes in the truck do not show through it, nor boxes on the dock from inside the truck.
- No written messages: sounds and the arrow stand in for them.
