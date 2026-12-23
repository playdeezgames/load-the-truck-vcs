// Plays the cartridge in the VCS Emulator next to the real game's rules and compares them after every move.
// play random MOVES SEED, or play load PART [folder for pictures]
package main

import "core:fmt"
import "core:math/rand"
import "core:os"
import "core:strconv"
import "ltt:game"
import "vcs:vcs"

c: vcs.Console
g: game.Game
frames_bad, moves, slowest, total: int
seen: int
folder: string
held_color :: #config(HELD, 0)
was_late: bool
late_count, screens, first, playing: int
low_sp: u8 = 255
blit_at :: #config(BLIT, 0xFD00) // where the code after show and vertical starts

PX :: 0
BUSY :: 7
READY :: 6

ram :: proc(i: int) -> int {return int(c.riot.ram[i])}

frame :: proc() {
	start := c.frames
	for c.frames == start {
		vcs.run_lines(&c, 1)
		// The timer may only run out inside show and vertical: anywhere else, a stretch of code needed a `poll`.
		late := c.riot.expired && !was_late && (c.cpu.pc & 0x1FFF < 0x1A00 || int(c.cpu.pc) >= blit_at) && c.frames > 2
		if late {
			late_count += 1
			if late_count < 6 {fmt.printfln("late at $%04X after move %d", c.cpu.pc, moves)}
		}
		was_late = c.riot.expired
		if c.frames > 2 {low_sp = min(low_sp, c.cpu.sp)}
	}
	if ram(4) == 0 {playing += 1}
	c.audio_count = 0
	if c.frames > 3 && c.frame_lines != 262 {
		frames_bad += 1
		if frames_bad < 10 {fmt.println("frame", c.frames, "has", c.frame_lines, "lines, after move", moves)}
	}
}

// Waits for the picture to be finished; returns the frames it took.
settle :: proc() -> int {
	n := 0
	swinging := ram(4) == 1
	for ram(BUSY) != 0 || ram(READY) != 0 {
		frame()
		n += 1
		if swinging && n == 25 {picture("swing")}
		if n > 400 || c.cpu.jammed {
			fmt.println("STUCK after move", moves, "pc", c.cpu.pc)
			os.exit(1)
		}
	}
	return n
}

picture :: proc(name: string) {
	if folder == "" {return}
	frame()
	frame()
	pixels: [vcs.VIEW_MAX * vcs.WIDTH]u32
	h := vcs.render(&c, pixels[:], .NTSC)
	file: [dynamic]u8
	append(&file, fmt.tprintf("P6 %d %d 255\n", vcs.WIDTH, h))
	for p in pixels[:h * vcs.WIDTH] {append(&file, u8(p), u8(p >> 8), u8(p >> 16))}
	_ = os.write_entire_file(fmt.tprintf("%s/%s.ppm", folder, name), file[:])
}

// Every block on the screen must be what the cartridge drew: a playfield write a cycle late shows up here.
decimal :: proc(at: int) -> int {return ram(at) >> 4 * 10 + ram(at) & 15}

check_screen :: proc(what: string) {
	frame()
	frame()
	half := 0x100 * ram(0x0E)
	if first == 0 { // the first time: find the line the picture starts on, from the first row with a colour
		row := 0
		for c.cart.ram[half + 0x100 + 40 + row] == 0 {row += 1}
		for c.frame[first][0] == 0 {first += 1}
		first -= row * 4
		fmt.println("the picture starts on line", first)
	}
	for row in 0 ..< 40 {
		for col in 0 ..< 40 {
			b := col if col < 20 else 39 - col
			at, bit := 0, uint(4 + b)
			if b >= 4 {at, bit = 1, uint(11 - b)}
			if b >= 12 {at, bit = 2, uint(b - 12)}
			if col >= 20 {at = 5 - at}
			lit := c.cart.ram[half + at * 40 + row] >> bit & 1 != 0
			want := c.cart.ram[half + 0x100 + (0 if lit else 40) + row]
			for line in 0 ..< 4 {
				for x in 0 ..< 4 {
					if got := c.frame[first + row * 4 + line][col * 4 + x]; got != want && got != 14 && got != held_color { // 14 and held_color are the sprites

						fmt.println("SCREEN WRONG after move", moves, what, "row", row, "line", line, "column", col, "clock", x, "is", got, "not", want)
						os.exit(1)
					}
				}
			}
		}
	}
	screens += 1
}

check :: proc(what: string) {
	ok := ram(0) == g.px && ram(1) == g.pz && ram(2) == int(g.facing) && (ram(3) != 0) == g.carrying && ram(5) == game.truck_boxes(&g)
	for z in 0 ..< game.GRID_D {
		for x in 0 ..< game.GRID_W {ok &&= c.cart.ram[0x400 | 0x200 | z * 9 + x] == g.stacks[z][x]}
	}
	phase := ram(4)
	switch g.phase {
	case .Title:          ok &&= phase == 2
	case .Play:           ok &&= phase == 0
	case .Closing, .Done: ok &&= phase == 1 || phase == 3
	}
	if g.phase != .Title {
		ok &&= decimal(0x52) + 100 * decimal(0x53) == g.moves && decimal(0x54) + 100 * decimal(0x55) == g.steps && decimal(0x56) == g.trucks
		seconds := decimal(0x57) + 60 * decimal(0x58)
		if abs(seconds - playing / 60) > 1 {
			fmt.println("the clock says", seconds, "after", playing, "frames of play")
			ok = false
		}
	}
	if !ok {
		fmt.println("DIFFERENT after move", moves, what, "cart", c.riot.ram[:6], "game", g.px, g.pz, g.facing, g.carrying, game.truck_boxes(&g), g.phase)
		os.exit(1)
	}
}

do_move :: proc(cmd: game.Command) {
	moves += 1
	j: vcs.Joystick
	switch cmd {
	case .Forward:      j = {.Up}
	case .Back:         j = {.Down}
	case .Turn_Left:    j = {.Left}
	case .Turn_Right:   j = {.Right}
	case .Strafe_Left:  j = {.Fire, .Left}
	case .Strafe_Right: j = {.Fire, .Right}
	case .Action:       j = {.Fire}
	}
	if .Fire in j {
		c.input.joy[0] = {.Fire}
		frame()
		frame()
	}
	c.input.joy[0] = j
	if cmd == .Action {
		frame()
		c.input.joy[0] = {}
	}
	// wait for the command to be seen, then for the picture
	n := 0
	for ram(READY) == 0 && ram(BUSY) == 0 && n < 4 {
		frame()
		n += 1
	}
	n = settle()
	slowest = max(slowest, n)
	total += n
	c.input.joy[0] = {}
	frame()
	settle()
	if g.phase == .Title || g.phase == .Done {playing = 4}
	game.press(&g, cmd)
	if g.phase == .Closing {
		game.update(&g, 1)
	}
	g.sound_count = 0
	check(fmt.tprint(cmd))
	if moves % 5 == 0 {check_screen(fmt.tprint(cmd))}
}

face :: proc(d: game.Dir) {
	for g.facing != d {do_move(.Turn_Right if (int(d) - int(g.facing) + 4) % 4 != 3 else .Turn_Left)}
}

// Walks to a cell, along the clear rows between the pile and the truck.
go :: proc(x, z: int) {
	for g.pz > 7 {step_to(.North)}
	if g.pz < 4 {for g.pz < 4 {step_to(.South)}}
	for g.px < x {step_to(.East)}
	for g.px > x {step_to(.West)}
	for g.pz < z {step_to(.South)}
	for g.pz > z {step_to(.North)}
}

step_to :: proc(d: game.Dir) {
	x, z := g.px, g.pz
	switch (int(d) - int(g.facing) + 4) % 4 {
	case 0: do_move(.Forward)
	case 1: do_move(.Strafe_Right)
	case 2: do_move(.Back)
	case 3: do_move(.Strafe_Left)
	}
	if g.px == x && g.pz == z {
		fmt.println("the player is stuck at", x, z, d)
		os.exit(1)
	}
}

// Loads boxes `from` up to `to`; the ones before `from` are put in the truck by hand, so parts can run side by side.
load_truck :: proc(from, to: int) {
	for k in 0 ..< from {
		pile := (9 + k / 12) * 9 + 1 + k / 2 % 6
		bay := k / 6 * 9 + 3 + k / 2 % 3
		g.stacks[pile / 9][pile % 9] -= 1
		g.stacks[bay / 9][bay % 9] += 1
		c.cart.ram[0x600 | pile] -= 1
		c.cart.ram[0x600 | bay] += 1
	}
	c.riot.ram[5] = u8(from)
	n := 0
	for z in 0 ..< 4 {
		for x in 3 ..< 6 {
			for _ in 0 ..< 2 {
				if n < from || n >= to {
					n += 1
					continue
				}
				k := n / 2
				px, pz := 1 + k % 6, 9 + k / 6
				go(px, pz - 1)
				face(.South)
				if n == 3 {picture("pile")}
				do_move(.Action)
				go(x, z + 1)
				face(.North)
				if n == 0 || n == 7 || n == 12 || n == 23 {picture(fmt.tprintf("load%02d", n))}
				do_move(.Action)
				n += 1
			}
		}
	}
}

main :: proc() {
	random := len(os.args) > 3 && os.args[1] == "random"
	if !random && len(os.args) > 3 {folder = os.args[3]}
	rom, err := os.read_entire_file("build/load-the-truck.a26", context.allocator)
	if err != nil || !vcs.cart_load(&c.cart, rom) {
		fmt.println("no cartridge")
		os.exit(1)
	}
	vcs.palette_init()
	vcs.power_on(&c)
	fmt.println("board", c.cart.mapper)
	g = game.new_game()
	for _ in 0 ..< 60 {frame()}
	settle()
	check("start")
	check_screen("start")
	// Noise in the picture on show, so that every column has its own bits to get right.
	shown := 0x100 * ram(0x0E)
	was: [240]u8
	copy(was[:], c.cart.ram[shown:][:240])
	for _ in 0 ..< 8 {
		for &b in c.cart.ram[shown:][:240] {b = u8(rand.int_max(256))}
		check_screen("noise")
	}
	copy(c.cart.ram[shown:][:240], was[:])
	picture("start")
	do_move(.Action)
	picture("begin")
	if random {
		count := strconv.parse_int(os.args[2]) or_else 100
		rand.reset(u64(strconv.parse_int(os.args[3]) or_else 1))
		for _ in 0 ..< count {
			// Walk more than anything else, and use the button often.
			cmds := [?]game.Command{.Forward, .Forward, .Forward, .Back, .Turn_Left, .Turn_Right, .Strafe_Left, .Strafe_Right, .Action, .Action, .Action}
			do_move(rand.choice(cmds[:]))
		}
		fmt.println(count, "random moves agree, seed", os.args[3])
		report()
	}
	do_move(.Forward)
	c.input.switches = {.Reset}
	frame()
	c.input.switches = {}
	frame()
	settle()
	game.reset_truck(&g)
	playing = 0
	check("reset")
	do_move(.Turn_Right)
	picture("east")
	do_move(.Turn_Right)
	picture("south")
	do_move(.Turn_Right)
	for _ in 0 ..< 4 {do_move(.Forward)}
	picture("wall")
	go(1, 4)
	face(.East)
	picture("side_near")
	go(1, 6)
	face(.East)
	picture("side_far")
	check_screen("side")
	go(8, 5)
	face(.West)
	picture("side_west")
	go(4, 5)
	face(.East)
	picture("side_beside")
	face(.West)
	before := moves
	part := (strconv.parse_int(os.args[2]) or_else 1) if len(os.args) > 2 else 1
	load_truck(part * 8 - 8, part * 8)
	if part < 3 {
		fmt.println("part", part, "of the truck loaded in", moves - before, "moves")
		report()
	}
	picture("full")
	go(4, 4)
	face(.North)
	picture("dock")
	if g.stacks[3][4] == 0 {os.exit(1)}
	do_move(.Action)
	check_screen("shut")
	picture("shut")
	for _ in 0 ..< 90 {frame()}
	settle()
	if ram(4) != 3 {
		fmt.println("no results after the doors shut")
		os.exit(1)
	}
	check("results")
	check_screen("results")
	picture("results")
	do_move(.Action)
	picture("again")
	fmt.println("the last part loaded and the doors shut in", moves - before, "moves")
	report()
}

report :: proc() {
	fmt.println("  redraw: average", f32(total) / f32(max(moves, 1)), "frames, slowest", slowest, "of", c.frames, "frames; not 262 lines:", frames_bad, "; screens checked", screens)
	fmt.printfln("  the stack went down to $%02X; $EB is as low as it may go", low_sp + 1)
	os.exit(1 if frames_bad > 0 || low_sp < 0xEA else 0)
}
