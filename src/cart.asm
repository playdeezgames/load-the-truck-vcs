; Load the Truck for the VCS: carry every box into the truck, in first person, and shut its doors.
;
; Board: M Network E7, 16K and 2K of RAM.
;   $F000-$F7FF  a 2K bank of ROM, or with "bank 7" 1K of RAM (write $F000, read $F400)
;   $F800-$F9FF  256 bytes of RAM out of four pages (write $F800, read $F900)
;   $FA00-$FFFF  ROM that is always there
; Bank 0 ($F000) is the game, bank 1 ($D000) draws walls and doors, banks 2 to 4 hold the box
; pictures (tools/build.py), bank 5 ($B000) the title and results.
;
; The picture is 40 by 40 playfield blocks of 4 lines. It is drawn a little at a time in RAM page 0, between
; pictures, then copied to whichever half of the 1K RAM is not on show. `sync` must run before the timer runs out:
; it draws the screen or does the vertical sync, whichever is next. Loops check the timer before they start.

VSYNC = $00
VBLANK = $01
WSYNC = $02
NUSIZ0 = $04
NUSIZ1 = $05
COLUP0 = $06
COLUP1 = $07
COLUPF = $08
COLUBK = $09
CTRLPF = $0A
PF0 = $0D
PF1 = $0E
PF2 = $0F
RESP0 = $10
RESP1 = $11
AUDC0 = $15
AUDF0 = $17
AUDV0 = $19
GRP0 = $1B
GRP1 = $1C
HMP0 = $20
HMP1 = $21
HMOVE = $2A
INPT4 = $3C
SWCHA = $280
SWCHB = $282
INTIM = $284
TIM64T = $296

ROM = $FFE0             ; banks of ROM, 7 for the 1K RAM
PAGE = $FFE8            ; pages of RAM

; RAM page 0: the picture being drawn, 6 columns of 40 bytes. Page 2: the warehouse.
PICW = $F800
PICR = $F900
STW = $F800             ; 9 by 13 stacks
STR = $F900
BKW = $F880             ; colours by row
BKR = $F980
PFW = $F8A8
PFR = $F9A8

; zero page
px = $80
pz = $81
facing = $82
carrying = $83
phase = $84             ; 0 playing, 1 doors shut, 2 title, 3 results
loaded = $85            ; boxes in the truck
cmd = $86               ; 1 forward, 2 back, 3 4 turn, 5 6 sidestep, 7 action
busy = $87              ; a new picture is being drawn
beam = $88              ; 0: vertical sync is next, 1: the picture is next
rom = $89               ; banks to go back to after the picture
page = $8A
stick = $8B             ; stick and button now: 1 up 2 down 4 left 8 right 16 fire
held = $8C              ; the button has been used for a sidestep
sound = $8D             ; frames left
front = $8E             ; 0 or 2: which half of the 1K RAM is on show
gauge = $8F             ; 4 bytes
p = $93                 ; 2 bytes
q = $95                 ; 2 bytes
t0 = $97
t1 = $98
t2 = $99
t3 = $9A
n = $9B                 ; wall distance
kl = $9C                ; cells to the side walls
kr = $9D
low = $9E               ; 0 warehouse ceiling, 1 truck roof
top = $9F               ; row under the ceiling line, 0 if out of view
bot = $A0               ; row of the floor line, 40 if out of view
cl = $A1                ; columns of the corners, -1 and 40 if out of view
cr = $A2
row = $A3
side = $A4
off = $A5
d = $A6                 ; box depth being drawn
dlast = $A7
cell = $A8              ; stack index straight ahead at that depth
step = $A9
lefts = $AA             ; cells of room to each side
rights = $AB
l = $AC
mirror = $AD
colbase = $AE
last = $AF
bits = $B0
keep = $B1
mask = $B2              ; 6 bytes
view = $B8              ; 10 pointers into the picture on show
sfxf = $CC
sfxc = $CD
aim = $CE               ; row of the pointer, 255 none
colr = $CF
nx = $D0
nz = $D1
moves = $D2             ; decimal, low byte first
steps = $D4
trucks = $D6
secs = $D7              ; decimal
mins = $D8
ticks = $D9
pause = $DA             ; frames until the results
door = $DB              ; columns the doors have covered
letter = $DC            ; which way, as a place in LETTERS
hudm = $DD              ; the clock as playfield bits, bottom row first: 5 of minutes, 5 of seconds
huds = $E2
ha = $E7                ; for sync alone: the caller's t0 to t3 stay as they are
hb = $E8
stop = $E9              ; the row a roof edge ends on
need = $EA             ; the stack has the rest, $EB up

; ---------------------------------------------------------------------------------------------- bank 0: the game
.org $F000
new_truck:
	lda #26
	jsr poll
	lda #0
	ldx #116
nt_clear:
	sta STW,x
	dex
	bpl nt_clear
	sta carrying
	sta phase
	sta loaded
	sta facing
	sta secs
	sta mins
	sta ticks
	ldx #3
nt_tally:
	sta moves,x
	dex
	bpl nt_tally
	lda #2
	ldx #5
nt_pile:
	sta STW+82,x    ; rows 9 and 10, columns 1 to 6
	sta STW+91,x
	dex
	bpl nt_pile
	lda #4
	sta px
	lda #7
	sta pz
	lda #26
	jsr poll
	jsr clock
	jmp count

main:
	jsr sync
	lda SWCHB
	lsr
	bcs no_reset
	jsr new_truck
	lda #0
	sta trucks
	jmp redraw
no_reset:
	lda phase       ; a moment to look at the shut doors, then the results
	cmp #1
	bne no_card
	lda pause
	bne no_card
	lda #3
	sta phase
	jmp redraw
no_card:
	lda cmd
	beq main
	ldx #0
	stx cmd
	jsr obey
	bcc main
redraw:
	inc busy
	jsr render
	jsr publish
	lda #0
	sta busy
	beq main

; Does command A. Carry set if the view changed.
obey:
	cmp #7
	beq action
	ldx phase
	bne nothing
	tax
	cpx #3
	beq turn
	cpx #4
	beq turn
	lda facing
	clc
	adc TURN,x
	and #3
	tax
	jsr ahead
	bcs blocked
	bne blocked
	lda nx
	sta px
	lda nz
	sta pz
	ldx #2
	jsr tally
	ldy #1
	jsr noise
	sec
	rts
turn:
	lda facing
	clc
	adc TURN,x
	and #3
	sta facing
	sec
	rts
blocked:
	ldy #2
	jsr noise
nothing:
	clc
	rts

action:
	lda phase
	beq act_play
	jsr new_truck
	sec
	rts
act_play:
	ldx facing
	jsr ahead
	bcs blocked
	sta t0
	lda carrying
	bne put
	lda nz
	cmp #4
	bcs take
	lda loaded
	cmp #24
	bne take
	inc phase       ; the truck is full: shut the doors
	inc busy
	lda #255
	sta aim
	lda #0
	sta door
swing:
	ldy #5
	jsr far_walls
	jsr copy
	lda door
	clc
	adc #2
	sta door
	cmp #20
	bne swing
	lda #0          ; a press while they swung does not count
	sta cmd
	lda #72
	sta pause
	sed
	lda trucks
	clc
	adc #1
	sta trucks
	cld
	ldy #6
	jsr noise
	sec
	rts
take:
	lda t0
	beq blocked
	sec
	sbc #1
	sta STW,y
	inc carrying
	ldy #3
	bne did
put:
	lda t0
	cmp #2
	beq blocked
	adc #1
	sta STW,y
	dec carrying
	ldy #4
did:
	jsr noise
	ldx #0
	jsr tally
	jsr count
	lda loaded
	cmp #24
	bne not_full
	ldy #5
	jsr noise
not_full:
	sec
	rts

; Adds one to the decimal pair at moves + X.
tally:
	sed
	clc
	lda moves,x
	adc #1
	sta moves,x
	lda moves+1,x
	adc #0
	sta moves+1,x
	cld
	rts

; The cell in direction X: carry set if it is a wall, else Y its index and A its stack.
ahead:
	lda px
	clc
	adc DX,x
	sta nx
	cmp #9
	bcs no_cell
	lda pz
	clc
	adc DZ,x
	sta nz
	cmp #13
	bcs no_cell
	cmp #4
	bcs is_cell
	lda phase
	bne no_wall
	lda nx
	cmp #3
	bcc no_wall
	cmp #6
	bcs no_cell
is_cell:
	ldx nz
	lda NINE,x
	clc
	adc nx
	tay
	clc
	lda STR,y
	rts
no_wall:
	sec
no_cell:
	rts

; Counts the boxes in the truck and sets the gauge.
count:
	ldx #35
	lda #0
cnt1:
	clc
	adc STR,x
	dex
	bpl cnt1
	sta loaded
	ldx #3
cnt2:
	ldy GAUGE_AT,x  ; first box of this byte
	lda loaded
	sec
	sbc GAUGE_AT,x
	bcs cnt3
	lda #0
cnt3:
	cmp #8
	bcc cnt4
	lda #8
cnt4:
	tay
	cpx #0
	beq cnt_pf1l
	cpx #1
	beq cnt_pf2l
	cpx #2
	beq cnt_pf2r
	lda FROM_LOW_HALF,y  ; PF1 right: blocks 28 to 31 are bits 0 to 3
	bne cnt5
	beq cnt5
cnt_pf1l:
	lda FROM_HIGH_HALF,y ; PF1 left: blocks 8 to 11 are bits 3 to 0
	jmp cnt5
cnt_pf2l:
	lda FROM_LOW,y
	jmp cnt5
cnt_pf2r:
	lda FROM_HIGH,y
cnt5:
	sta gauge,x
	dex
	bpl cnt2
	rts
GAUGE_AT: .byte 0, 4, 12, 20
FROM_LOW: .byte $00, $01, $03, $07, $0F, $1F, $3F, $7F, $FF
FROM_HIGH: .byte $00, $80, $C0, $E0, $F0, $F8, $FC, $FE, $FF
FROM_LOW_HALF: .byte $00, $01, $03, $07, $0F, $0F, $0F, $0F, $0F
FROM_HIGH_HALF: .byte $00, $08, $0C, $0E, $0F, $0F, $0F, $0F, $0F

; Draws the whole view.
render:
	ldx phase
	cpx #2
	bcc view_room
	lda CARD_LOW-2,x
	pha
	lda CARD_HIGH-2,x
	pha
	ldy #3
	jsr far_walls
	pla
	sta p+1
	pla
	sta p
	lda #0
	sta mirror
	ldy #5
	jsr blit
	ldy #4
	jmp far_walls
view_room:
	ldy #1
	jsr far_walls   ; clears, and sets the colours
	lda facing
	lsr
	bcs along       ; east or west: one room only
	bne south
	lda pz
	cmp #4
	bcc one_room_n
	sbc #4          ; north from the warehouse: the truck, its frame, then the warehouse
	sta dlast
	inc dlast       ; the nearest truck row is this far ahead
	lda phase
	bne shut
	lda pz
	sta d
	jsr boxes
shut:
	ldy #2
	jsr far_walls
	lda pz
	sec
	sbc #4
	jmp last_boxes
one_room_n:
	lda pz
	jmp last_boxes
south:
	lda #12
	sec
	sbc pz
	ldx pz
	cpx #4
	bcs last_boxes
	sta d           ; south from the truck: the warehouse, the frame, then the truck
	lda #4
	sec
	sbc pz
	sta dlast
	jsr boxes
	ldy #2
	jsr far_walls
	lda #3
	sec
	sbc pz
	jmp last_boxes
along:
	lda pz
	cmp #4          ; carry: in the warehouse
	ldx facing
	cpx #1
	bne west
	lda pz
	cmp #4
	lda #8
	bcs east1
	lda #5
east1:
	sec
	sbc px
	jmp last_boxes
west:
	lda pz
	cmp #4
	lda px
	bcs last_boxes
	sec
	sbc #3
last_boxes:
	sta d
	lda #0
	sta dlast
	; falls into boxes

; Box stacks from depth d down to dlast, far to near, outside in.
boxes:
	lda #12
	jsr poll
	ldx pz          ; the cell straight ahead at depth d
	lda NINE,x
	clc
	adc px
	ldx facing
	ldy d
	beq bx2
bx1:
	clc
	adc AHEAD,x
	dey
	bne bx1
bx2:
	sta cell
	lda facing      ; cells of room to the left and right
	lsr
	bcs bx_along
	lda px
	ldy #8
	bne bx_sides
bx_along:
	lda pz
	cmp #4
	bcs bx_house
	ldy #3
	bne bx_sides
bx_house:
	sbc #4
	ldy #8
bx_sides:
	sta t0
	sty t1
	tya
	sec
	sbc t0          ; from here to the high end
	ldy facing
	beq bx_north
	cpy #3
	bcs bx_flip     ; west: right is north
	cpy #1
	beq bx_north    ; east: right is south, the high end
bx_flip:
	sta lefts
	lda t0
	sta rights
	jmp bx_row
bx_north:
	sta rights
	lda t0
	sta lefts
bx_row:
	lda #8
	jsr poll
	ldx facing
	lda LEFTWARD,x
	sta step
	lda lefts
	ldx #1
	jsr bx_side
	ldx facing
	lda RIGHTWARD,x
	sta step
	lda rights
	ldx #0
	jsr bx_side
	lda d
	beq bx_done
	ldy cell
	lda STR,y
	beq bx_next
	ldx #0
	stx mirror
	stx l
	jsr shape
bx_next:
	ldx facing
	lda cell
	sec
	sbc AHEAD,x
	sta cell
	lda d
	cmp dlast
	beq bx_done
	dec d
	jmp bx_row
bx_done:
	rts

; One side of a row: A cells of room, X mirror, step to the next cell outward.
bx_side:
	stx mirror
	ldx d
	cmp LMAX,x
	bcc bs1
	lda LMAX,x
bs1:
	sta l
	tax
	beq bs_done
	lda #12
	jsr poll
	lda cell
	ldx l
bs2:
	clc
	adc step
	dex
	bne bs2
bs3:
	sta nx
	tay
	lda STR,y
	beq bs4
	jsr shape
bs4:
	lda nx
	sec
	sbc step
	dec l
	bne bs3
bs_done:
	rts

; Draws a stack of A at depth d, sideways l.
shape:
	sta t0
	ldx d
	lda DBASE,x
	clc
	adc l
	asl
	adc t0
	tax
	lda SHAPE_LOW-1,x
	sta p
	lda SHAPE_BANK-1,x
	beq bs_done
	tay
	lda SHAPE_HIGH-1,x
	sta p+1
	jmp blit

; Copies the finished picture and its colours to the half of the 1K RAM not on show, then shows it.
publish:
	ldx #4          ; the letter for which way, none on the title
	lda phase
	cmp #2
	beq pb0
	ldx facing
pb0:
	lda LETTER_AT,x
	sta letter
	ldx facing      ; where the pointer goes
	lda #255
	sta aim
	lda phase
	bne pb1
	jsr ahead
	bcs pb1
	ldx carrying
	bne pb_carry
	tax
	dex
	bmi pb1
	bpl pb_level
pb_carry:
	tax
	cpx #2
	bcs pb1
pb_level:
	lda AIM_ROW,x
	sta aim
pb1:
	jmp copy

DX: .byte 0, 1, 0, 255
DZ: .byte 255, 0, 1, 0
AHEAD: .byte 247, 1, 9, 255
RIGHTWARD: .byte 1, 9, 255, 247
LEFTWARD: .byte 255, 247, 1, 9
TURN: .byte 0, 0, 2, 3, 1, 3, 1
NINE: .byte 0, 9, 18, 27, 36, 45, 54, 63, 72, 81, 90, 99, 108
AIM_ROW: .byte 23, 12
LETTER_AT: .byte 0, 5, 10, 15, 20
CARD_LOW: .byte <TITLE, <RESULTS
CARD_HIGH: .byte >TITLE, >RESULTS
;TABLES0

; -------------------------------------------------------------------------------------------- bank 1: the walls
.org $D000
; The first pass: empties the picture, sets the colours, draws what is behind the truck's opening, or the only room.
walls1:
	ldx #0
	stx page
	lda PAGE
	lda #0
w_clear:
	sta PICW,x
	sta PICW+60,x
	sta PICW+120,x
	sta PICW+180,x
	inx
	cpx #60
	bne w_clear
	lda #30
	jsr poll
	lda #2
	sta page
	lda PAGE+2
	jsr where
	ldx #0          ; the floor and wall colours of the room itself
	lda low
	beq wc1
	ldx #4
wc1:
	stx t2
	ldy #0
	ldx top         ; above the wall: nothing
	lda #0
	jsr fill_bk
	ldx t2
	lda ROOM_COLORS,x
	ldx bot
	jsr fill_bk
	ldx t2
	lda ROOM_COLORS+1,x
	ldx #40
	jsr fill_bk
	ldx t2
	lda ROOM_COLORS+2,x
	ldy #39
wc2:
	sta PFW,y
	dey
	bpl wc2
	jsr opening
	bcs wc_two
	lda #0
	sta page
	lda PAGE
	jsr room
	jsr side_door
	jmp w_out
wc_two:
	lda #25
	jsr poll
	ldx facing      ; the opening's rows take the colours of what is in it
	bne wc3
	lda cl          ; is it in view?
	bmi wc_seen
	cmp #39
	bcs wc3
wc_seen:
	lda cr
	bmi wc3
	cmp #2
	bcc wc3
	ldy top
	lda ROOM_COLORS+6
wc4:
	sta PFW,y
	iny
	cpy bot
	bcc wc4
	lda phase
	bne wc3
	ldy top
	ldx bot
	lda ROOM_COLORS+4
	jsr fill_bk
	lda pz          ; the truck's floor, from its back wall
	clc
	adc #1
	tax
	ldy BOTTOM,x
	ldx bot
	lda ROOM_COLORS+5
	jsr fill_bk
wc3:
	lda #0
	sta page
	lda PAGE
	jsr where_beyond
	jsr room
w_out:
	jmp walls_done

; The second pass: blanks everything but the opening, then draws the room the player is in.
walls2:
	lda #0
	sta page
	lda PAGE
	jsr opening
	ldx #5
	lda #0
wm1:
	sta mask,x
	dex
	bpl wm1
	lda cr          ; the columns between the posts
	bmi wm4
	ldx cl
	bpl wm2
	ldx #255
wm2:
	inx
	cpx cr
	bcs wm3
	cpx #40
	bcs wm3
	ldy COLBYTE,x
	lda COLBIT,x
	ora mask,y
	sta mask,y
	bne wm2
wm3:
	lda phase
	beq wm4
	lda cr          ; shut doors: solid, with a line between them
	ldx cl
	bpl wm_seam
	cmp #40         ; both posts out of view: it is in the middle
	bcc wm4
	lda #39
	inx
wm_seam:
	stx t0
	clc
	adc t0
	lsr
	tax
	cpx #40
	bcs wm4
	ldy COLBYTE,x
	lda COLBIT,x
	eor mask,y
	sta mask,y
wm4:
	ldx phase       ; shut doors light everything between the posts
	beq wm_open
	ldx #$FF
wm_open:
	stx keep
	ldx #0
	stx l
wm5:
	lda #24
	jsr poll
	ldx l
	lda mask,x
	sta bits
	lda COLSTART,x
	tax
	ldy #0
wm6:
	lda #0
	cpy top
	bcc wm7
	cpy bot
	bcs wm7
	lda PICR,x
	ora keep
	and bits
wm7:
	sta PICW,x
	inx
	iny
	cpy #40
	bne wm6
	inc l
	lda l
	cmp #6
	bne wm5
	lda facing
	bne wm9
	jsr posts       ; seen from the warehouse: the opening's edges, then the warehouse
wm9:
	jsr where
	jsr room
	jmp walls_done

; Fills background colour A from row Y up to row X.
fill_bk:
	stx t3
fb1:
	cpy t3
	bcs fb2
	sta BKW,y
	iny
	bne fb1
fb2:
	rts

; Carry set if the truck's opening is ahead; then its frame is in n, kl, kr, low, top, bot, cl, cr.
opening:
	lda facing
	lsr
	bcs op_no
	bne op_south
	lda pz
	sec
	sbc #3
	bcc op_no
	beq op_no
	sta n
	jsr truck_sides_n
	jmp op_yes
op_south:
	lda #4
	sec
	sbc pz
	bcc op_no
	beq op_no
	sta n
	jsr truck_sides_s
op_yes:
	lda #1
	sta low
	jsr corners
	sec
	rts
op_no:
	clc
	rts

truck_sides_n:
	lda px
	sec
	sbc #3
	sta kl
	lda #5
	sec
	sbc px
	sta kr
	rts
truck_sides_s:
	jsr truck_sides_n
	ldx kl
	sta kl
	stx kr
	rts
house_sides_n:
	lda px
	sta kl
	lda #8
	sec
	sbc px
	sta kr
	rts

; The room on the far side of the opening.
where_beyond:
	lda facing
	bne wb_south
	lda pz
	clc
	adc #1
	sta n
	jsr truck_sides_n
	lda #1
	bne wb1
wb_south:
	lda #13
	sec
	sbc pz
	sta n
	jsr house_sides_n
	ldx kl
	sta kl
	stx kr
	lda #0
wb1:
	sta low
	jmp corners

; The room the player is in: distance and sides of the wall ahead.
where:
	ldx #0
	lda pz
	cmp #4
	bcs wh1
	inx
wh1:
	stx low
	ldy facing
	beq wh_north
	dey
	beq wh_east
	dey
	beq wh_south
	lda px          ; west
	ldx low
	beq wh2
	sec
	sbc #3
wh2:
	clc
	adc #1
	sta n
	jsr sides_east
	ldx kl
	sta kl
	stx kr
	jmp corners
wh_east:
	lda #9
	ldx low
	beq wh3
	lda #6
wh3:
	sec
	sbc px
	sta n
	jsr sides_east
	jmp corners
wh_north:
	lda low
	bne whn_truck
	lda pz
	sec
	sbc #3
	sta n
	jsr house_sides_n
	jmp corners
whn_truck:
	lda pz
	clc
	adc #1
	sta n
	jsr truck_sides_n
	jmp corners
wh_south:
	lda low
	bne whs_truck
	lda #13
	sec
	sbc pz
	sta n
	jsr house_sides_n
	ldx kl
	sta kl
	stx kr
	jmp corners
whs_truck:
	lda #4
	sec
	sbc pz
	sta n
	jsr truck_sides_s
	jmp corners

sides_east:             ; left is north
	lda low
	bne se_truck
	lda pz
	sec
	sbc #4
	sta kl
	lda #12
	sec
	sbc pz
	sta kr
	rts
se_truck:
	lda pz
	sta kl
	lda #3
	sec
	sbc pz
	sta kr
	rts

; Rows and columns of the wall n away.
corners:
	ldx n
	lda BOTTOM,x
	sta bot
	lda low
	bne co1
	lda TOP_HOUSE,x
	jmp co2
co1:
	lda TOP_TRUCK,x
co2:
	sta top
	lda kl
	ldx #0
	jsr corner
	sta cl
	lda kr
	ldx #1
	jsr corner
	sta cr
	rts

; The column of a side wall A cells away (below zero: on the other side) at distance n, on side X.
corner:
	stx side
	tay
	bpl cn1
	eor #$FF
	tay
	lda side
	eor #1
	sta side
cn1:
	ldx n
	tya
	clc
	adc NINE1,x
	tax
	lda CORNER,x
; block A out from the centre on this side, as a column
column:
	ldx side
	beq cm1
	clc
	adc #20
	rts
cm1:
	eor #$FF
	clc
	adc #20
	rts

; Lines of the room: the far wall, then the edges coming toward the player.
room:
	lda #0
	sta stop
	jsr posts
	lda bot
	cmp #40
	bcs rm1
	sta row
	jsr across
rm1:
	lda kl
	bmi rm2
	ldx #0
	jsr floor_edge
rm2:
	lda kr
	bmi rm3
	ldx #1
	jsr floor_edge
rm3:
	lda top
	beq rm5
	lda kl
	bmi rm4
	ldx #0
	jsr roof_edge
rm4:
	lda kr
	bmi rm5
	ldx #1
	jsr roof_edge
rm5:
	rts

; The far wall's top and both its corners.
posts:
	lda top
	beq ps1
	sta row
	dec row
	jsr across
ps1:
	ldx cl
	jsr post
	ldx cr
post:
	cpx #40
	bcs po2
	lda #22
	jsr pollx
	lda COLBIT,x
	sta bits
	ldy COLBYTE,x
	lda COLSTART,y
	sta t0
	clc
	adc bot
	sta last
	lda t0
	clc
	adc top
	tax
po1:
	cpx last
	bcs po2
	lda PICR,x
	ora bits
	sta PICW,x
	inx
	bne po1
po2:
	rts

; A line along `row` between the corners.
across:
	lda cr
	bmi po2
	lda #31
	jsr poll
	ldx cl
	bpl ac1
	ldx #0
ac1:
	lda cr
	cmp #40
	bcc ac2
	lda #39
ac2:
	sta last
; blocks X to last in `row`
span:
	cpx last
	beq sp1
	bcs sp2
sp1:
	ldy COLBYTE,x
	lda COLSTART,y
	clc
	adc row
	tay
	lda COLBIT,x
	ora PICR,y
	sta PICW,y
	inx
	jmp span
sp2:
	rts

; Where a side wall A cells away meets the floor, on side X.
floor_edge:
	stx side
	tax
	lda FLOOR_AT,x
	sta p
	lda FLOOR_AT_HIGH,x
	sta p+1
	ldy bot
	cpy #40
	bcs sp2
	lda (p),y
	sta off
fe1:
	iny
	cpy #40
	bcs sp2
	lda (p),y
	jsr edge_row
	bcc fe1
	rts

roof_edge:
	stx side
	tax
	lda low
	bne re_truck
	lda ROOF3_AT,x
	sta p
	lda ROOF3_AT_HIGH,x
	jmp re1
re_truck:
	lda ROOF2_AT,x
	sta p
	lda ROOF2_AT_HIGH,x
re1:
	sta p+1
	ldy top
	dey
	lda (p),y
	sta off
re2:
	dey
	bmi re3
	cpy stop
	bcc re3
	lda (p),y
	jsr edge_row
	bcc re2
re3:
	rts

; One row of an edge: from the last row's block to block A. Carry set once it leaves the picture.
edge_row:
	sty row
	pha
	lda #20
	jsr poll
	pla
	ldx off
	cpx #20
	bcs er_out
	sta t1
	cmp off
	beq er1
	inx             ; start one past the last
er1:
	cpx #20
	bcs er_out
	stx t0
	sta off
	cmp #20
	bcc er2
	lda #19
er2:
	sta t1
	lda side
	beq er_left
	lda t1
	clc
	adc #20
	sta last
	lda t0
	clc
	adc #20
	tax
	jmp er3
er_left:
	lda #19
	sec
	sbc t0
	sta last
	lda #19
	sec
	sbc t1
	tax
er3:
	jsr span
	ldy row
	clc
	rts
er_out:
	sec
	rts

; Facing along the dock from the warehouse: the truck's opening in the wall beside the player.
side_door:
	lda facing
	lsr
	bcc sd_out
	lda low
	bne sd_out
	inc low
	lda px
	ldx facing
	dex
	bne sd_west
	lda #3          ; its near and far posts, in cells ahead
	sec
	sbc px
	sta door
	clc
	adc #3
	bne sd1
	rts
sd_west:
	sec
	sbc #5
	sta door
	clc
	adc #3
sd1:
	beq sd_out
	bmi sd_out
	sta n
	jsr corners
	jsr side_post
	lda top
	beq sd3
	ldx door
	beq sd2
	bmi sd2
	lda TOP_TRUCK,x
	sta stop
sd2:
	ldx #0
	lda kl
	ldy facing
	dey
	beq sd4
	inx
	lda kr
sd4:
	jsr roof_edge
sd3:
	lda door
	beq sd_out
	bmi sd_out
	sta n
	jsr corners
side_post:
	ldx cl
	ldy facing
	dey
	beq sd5
	ldx cr
sd5:
	jmp post
sd_out:
	rts

; The doors close two columns a time from each side: the boxes go out and the colour behind them is the door's.
doors:
	lda door
	bne dr2
	lda #2
	sta page
	lda PAGE+2
	lda #CYAN
	ldy #39
dr1:
	sta BKW,y
	dey
	bpl dr1
dr2:
	lda #0
	sta page
	lda PAGE
	ldx door
	jsr wipe
	ldx door
	inx
	jsr wipe
	lda #39
	sec
	sbc door
	tax
	jsr wipe
	lda #38
	sec
	sbc door
	tax
	jsr wipe
	jmp walls_done
wipe:
	lda #20
	jsr pollx
	lda COLBIT,x
	eor #$FF
	sta bits
	ldy COLBYTE,x
	lda COLSTART,y
	tax
	clc
	adc #40
	sta last
wp1:
	lda PICR,x
	and bits
	sta PICW,x
	inx
	cpx last
	bne wp1
	rts

COLSTART: .byte 0, 40, 80, 120, 160, 200
NINE1: .byte 0, 0, 9, 18, 27, 36, 45, 54, 63, 72, 81, 90, 99, 108
;TABLES1

; ------------------------------------------------------------------------------- bank 5: the title and the results
.org $B000
card_clear:
	lda #0
	sta page
	lda PAGE
	ldx #0
	txa
cc1:
	sta PICW,x
	sta PICW+60,x
	sta PICW+120,x
	sta PICW+180,x
	inx
	cpx #60
	bne cc1
	lda #2
	sta page
	lda PAGE+2
	jmp walls_done

; Over the picture: the colours of its rows and, on the results, the numbers.
card_finish:
	lda phase
	cmp #3
	beq cf_results
	ldy #39
cf1:
	lda TITLE_PF,y
	sta PFW,y
	lda TITLE_BK,y
	sta BKW,y
	dey
	bpl cf1
	jmp walls_done
cf_results:
	ldy #39
cf2:
	lda CARD_PF,y
	sta PFW,y
	lda #0
	sta BKW,y
	dey
	bpl cf2
	lda #0
	sta page
	lda PAGE
	lda #0          ; still leading zeros
	sta t2
	lda #1
	sta row
	lda mins
	ldy #22
	jsr pair
	inc t2
	lda secs
	ldy #32
	jsr pair
	lda #11
	ldx #0
	jsr four
	lda #21
	ldx #2
	jsr four
	lda #31
	sta row
	lda #0
	sta t2
	lda trucks
	ldy #32
	jsr pair
	jmp walls_done

; The four digits at moves + X, on row A.
four:
	sta row
	stx l
	lda #0
	sta t2
	lda moves+1,x
	ldy #24
	jsr pair
	ldx l
	lda moves,x
	ldy #32
; Two decimal digits of A from column Y. Zeros in front are left out, but not the last digit of all.
pair:
	pha
	sty off
	lsr
	lsr
	lsr
	lsr
	jsr digit
	lda off
	clc
	adc #4
	sta off
	ldx #1
	cmp #36         ; the last digit always shows, and so do the minutes
	beq pr1
	cmp #26
	bne pr2
pr1:
	stx t2
pr2:
	pla
	and #15
digit:
	bne dg1
	ldx t2
	beq dg_out
dg1:
	sta t0
	inc t2
	asl             ; seven rows a digit
	asl
	asl
	sec
	sbc t0
	sta t0
	lda #30
	jsr poll
	lda #0
	sta t3
dg2:
	ldx t0
	lda BIG_DIGITS,x
	ldx off
dg3:
	lsr
	bcc dg4
	pha
	ldy CARD_BYTE,x
	lda CARD_START,y
	clc
	adc row
	adc t3
	tay
	lda CARD_BIT,x
	ora PICR,y
	sta PICW,y
	pla
dg4:
	inx
	cmp #0
	bne dg3
	inc t0
	inc t3
	lda t3
	cmp #7
	bne dg2
dg_out:
	rts
CARD_START: .byte 0, 40, 80, 120, 160, 200
;TABLES5

; ----------------------------------------------------------------------------------------------- always there
; The picture. Playfield bytes must change mid line: the right half's middle byte on cycle 48 exactly (test/main.odin checks it).
; (WSYNC to WSYNC is 76 cycles.)
.org $FA00
show:
	lda ROM+7
	ldy #0
	sta WSYNC
	lda (view+14),y ; background
	tax
	sty VBLANK
	lda (view+12),y ; playfield colour
line0:
	sta WSYNC
	stx COLUBK
	sta COLUPF
	nop
	lda (view),y
	sta PF0         ; 16
	lda (view+2),y
	sta PF1         ; 24
	lda (view+4),y
	sta PF2         ; 32
	lda (view+10),y
	sta PF0         ; 40
	lda (view+6),y
	sta PF2         ; 48
	lda (view+8),y
	sta PF1         ; 56
	lda (view+16),y
	sta WSYNC
	sta GRP0
	nop
	bit t0
	lda (view),y
	sta PF0
	lda (view+2),y
	sta PF1
	lda (view+4),y
	sta PF2
	lda (view+10),y
	sta PF0
	lda (view+6),y
	sta PF2
	lda (view+8),y
	sta PF1
	lda (view+18),y
	sta WSYNC
	sta GRP1
	nop
	bit t0
	lda (view),y
	sta PF0
	lda (view+2),y
	sta PF1
	lda (view+4),y
	sta PF2
	lda (view+10),y
	sta PF0
	lda (view+6),y
	sta PF2
	lda (view+8),y
	sta PF1
	iny
	lda (view+14),y
	tax
	dey
	sta WSYNC
	nop
	nop
	nop
	nop
	lda (view),y
	sta PF0
	lda (view+2),y
	sta PF1
	lda (view+4),y
	sta PF2
	lda (view+10),y
	sta PF0
	lda (view+6),y
	sta PF2
	lda (view+8),y
	sta PF1
	iny
	lda (view+12),y
	cpy #40
	beq shown
	jmp line0
shown:

	lda #0
	sta WSYNC
	sta PF0
	sta PF1
	sta PF2
	sta COLUBK
	sta GRP0
	sta GRP1
	lda #GREEN
	sta COLUPF
	ldx #3
	jsr lines
	lda #9          ; the clock and which way: 5 rows of 2 lines
	sta hb
	ldx #4
hud:
	sta WSYNC
	lda hudm,x
	sta PF1
	lda huds,x
	sta PF2         ; 14
	txa
	clc
	adc letter
	tay
	lda LETTERS,y
	sta ha
	nop
	nop
	nop
	nop
	nop
	bit t0
	lda #0
	sta PF2         ; 48
	lda ha
	sta PF1         ; 54
	dec hb
	bmi hud_out
	lda hb
	lsr
	tax
	jmp hud
hud_out:
	lda #0
	sta WSYNC
	sta PF1
	sta PF2
	lda #GREY
	sta COLUPF
	ldx #2
	jsr lines
	jsr bar
	lda #CYAN
	ldx loaded
	cpx #24
	bne gauge0
	lda #WHITE
gauge0:
	ldx #8
	sta COLUPF
gauge1:
	sta WSYNC
	lda gauge
	sta PF1
	lda gauge+1
	sta PF2
	ldy #5
gauge2:
	dey
	bne gauge2
	nop
	nop
	lda gauge+2
	sta PF2         ; 48
	lda gauge+3
	sta PF1
	dex
	bne gauge1
	lda #GREY
	sta WSYNC
	sta COLUPF
	jsr bar2
	ldx #2
	jsr lines
	lda #2
	sta VBLANK
	lda #35         ; 30 lines of overscan
	sta TIM64T
	lda #0
	sta beam
	ldx rom
	lda ROM,x
	ldx page
	lda PAGE,x
	rts

lines:
	sta WSYNC
	dex
	bne lines
	rts
bar:
	sta WSYNC
bar2:
	lda #$0F
	sta PF1
	lda #$FF
	sta PF2
	sta WSYNC
	sta WSYNC
	lda #0
	sta PF1
	sta PF2
	rts

; Waits out the timer, then does what the beam needs next.
pollx:
	stx t1
	jsr poll
	ldx t1
	rts
poll:                   ; A: timer counts the caller needs
	sta need
po_again:
	cmp INTIM
	bcc po_ok
	jsr sync
	lda need
	bne po_again
po_ok:
	rts
sync:
	lda INTIM
	bne sync
	lda beam
	beq vertical
	jmp show
vertical:
	lda #2
	sta WSYNC
	sta VSYNC
	inc beam
	sta WSYNC
	sta WSYNC
	lda #0
	sta WSYNC
	sta VSYNC
	lda #43
	sta TIM64T

	lda pause
	beq no_pause
	dec pause
no_pause:
	lda phase       ; the clock runs while playing
	bne no_tick
	inc ticks
	lda ticks
	cmp #60
	bne no_tick
	lda #0
	sta ticks
	sed
	sec
	lda secs
	adc #0
	cmp #$60
	bne tick1
	lda mins
	clc
	adc #1
	sta mins
	lda #0
tick1:
	sta secs
	cld
	jsr clock
no_tick:
	lda SWCHA       ; the stick: right, left, down, up from the top bit
	eor #$FF
	lsr
	lsr
	lsr
	lsr
	bit INPT4
	bmi st1
	ora #16
st1:
	tax
	eor stick
	sta ha          ; what changed
	stx stick
	txa
	and ha          ; newly pressed
	tax
	and #16
	beq st_way
	lda #0
	sta held
st_way:
	txa
	and #15
	beq st_fire
	ldx #1
	lsr
	bcs st_go
	inx
	lsr
	bcs st_go
	inx
	lsr
	bcs sha
	inx
sha:
	lda stick
	and #16
	beq st_go
	inx             ; with the button: sidestep
	inx
st_go:
	stx cmd
	lda stick
	and #16
	beq st_fire
	stx held
st_fire:
	lda stick       ; the button let go acts, unless the stick was used meanwhile
	eor #16
	and ha
	and #16
	beq st3
	lda held
	bne st3
	lda #7
	sta cmd
st3:
	ldx sound
	beq hush
	dec sound
	lda sfxf
	sta AUDF0
	lda sfxc
	sta AUDC0
	txa
	lsr
	cmp #10
	bcc hush1
	lda #10
hush1:
	tax
hush:
	stx AUDV0
	rts

; Draws the clock's digits into hudm and huds.
clock:
	lda mins
	jsr halves
	lda #0
	sta ha
ck1:
	lda DIGIT,x
	asl
	asl
	asl
	asl
	ora DIGIT,y
	inx
	iny
	stx hb
	ldx ha
	sta hudm,x
	ldx hb
	inc ha
	lda ha
	cmp #5
	bne ck1
	lda secs
	jsr halves
	lda #0
	sta ha
ck2:
	lda DIGIT_BACK,y
	asl
	asl
	asl
	asl
	ora DIGIT_BACK,x
	inx
	iny
	stx hb
	ldx ha
	sta huds,x
	ldx hb
	inc ha
	lda ha
	cmp #5
	bne ck2
	rts
; Decimal A: X is where its tens start in the digit tables, Y its ones.
halves:
	sta hb
	and #15
	tax
	lda FIVE,x
	tay
	lda hb
	lsr
	lsr
	lsr
	lsr
	tax
	lda FIVE,x
	tax
	rts
FIVE: .byte 0, 5, 10, 15, 20, 25, 30, 35, 40, 45
;TABLES7

; Sound Y.
noise:
	lda SFX_LEN,y
	sta sound
	lda SFX_F,y
	sta sfxf
	lda SFX_C,y
	sta sfxc
	rts
SFX_LEN: .byte 0, 6, 8, 10, 12, 40, 30
SFX_F: .byte 0, 20, 30, 9, 18, 7, 25
SFX_C: .byte 0, 8, 6, 4, 6, 4, 8

; Calls another bank from bank 0. Y: 1 and 2 the walls, 3 and 4 before and after a card's picture, 5 the doors.
far_walls:
	lda #1
	sta rom
	lda ROM+1
	tya
	pha
	lda #28
	jsr poll
	pla
	cmp #2
	bcc fw1
	beq fw2
	cmp #5
	beq fw5
	ldx #5
	stx rom
	ldx ROM+5
	cmp #3
	beq fw3
	jmp card_finish
fw1:
	jmp walls1
fw2:
	jmp walls2
fw3:
	jmp card_clear
fw5:
	jmp doors
walls_done:
	lda #0
	sta rom
	lda ROM
	lda #2
	sta page
	lda PAGE+2
	rts

; Draws the box picture at p in bank Y. The format is in tools/shapes.py.
blit:
	sty rom
	lda #11
	jsr poll
	ldx rom
	lda ROM,x
	ldy #1
	lda (p),y
	sta last
	dey
	lda (p),y
	tax
	lda #AMBER
bl_color:
	sta PFW,x
	inx
	cpx last
	bne bl_color
	sty page
	lda PAGE
	lda #2
	bne bl_skip
bl_run:
	ldy #0
	lda (p),y
	bmi bl_whole
	cmp #$40
	bcs bl_column
	jsr bl_setup
	iny
	lda (p),y
	sta keep
bl1:
	lda PICR,x
	and keep
	ora bits
	sta PICW,x
	inx
	cpx last
	bne bl1
	lda #4
bl_skip:
	clc
	adc p
	sta p
	bcc bl_run
	inc p+1
	bne bl_run
bl_column:
	and #7
	ldx mirror
	beq bl2
	eor #$FF
	clc
	adc #6
bl2:
	tax
	lda COLSTART0,x
	sta colbase
	lda #1
	bne bl_skip
bl_whole:
	cmp #$FF
	beq bl_done
	and #$3F
	jsr bl_setup
bl3:
	sta PICW,x
	inx
	cpx last
	bne bl3
	lda #3
	bne bl_skip
bl_done:
	jmp walls_done

; Row A and the count at p+1 into X and last, waiting if there is not time. Leaves A the bits, Y 2.
bl_setup:
	clc
	adc colbase
	sta t0
	iny
	lda (p),y
	tax
	clc
	adc t0
	sta last
	txa
	lsr
	clc
	adc #4
	cmp INTIM
	bcc bs_ok
	jsr sync
bs_ok:
	ldx t0
	ldy #2
	lda (p),y
	sta bits
	rts
COLSTART0: .byte 0, 40, 80, 120, 160, 200

copy:
	lda front
	eor #2
	ora #$F0
	sta q+1         ; the half to write
	lda #0
	sta q
	sta page
	lda PAGE
	lda #7
	sta rom
	lda ROM+7
	ldy #0
cp1:
	tya
	and #15
	bne cp2
	lda #7
	sty t0
	jsr poll
	ldy t0
cp2:
	lda PICR,y
	sta (q),y
	iny
	cpy #240
	bne cp1
	inc q+1
	lda #2
	sta page
	lda PAGE+2
	lda #22
	jsr poll
	ldy #39         ; colours: 0 playfield, 40 background
cp3:
	lda PFR,y
	sta (q),y
	dey
	bpl cp3
	lda #18
	jsr poll
	ldy #79
cp4:
	lda BKR-40,y
	sta (q),y
	dey
	cpy #40
	bcs cp4
	lda #28         ; the sprites: 80 the pointer, 120 the box in hand
	jsr poll
	ldy #159
	lda #0
cp5:
	sta (q),y
	dey
	cpy #80
	bcs cp5
	ldy aim
	bmi cp7
	tya
	clc
	adc #80
	tay
	ldx #0
cp6:
	lda POINTER,x
	sta (q),y
	iny
	inx
	cpx #5
	bne cp6
cp7:
	lda carrying
	beq cp9
	ldy #150
	ldx #0
cp8:
	lda HELD,x
	sta (q),y
	iny
	inx
	cpx #9
	bne cp8
cp9:
	lda front       ; show it
	eor #2
	sta front
	ora #$F4
	ldx #10
cp10:
	sta view+1,x
	dex
	dex
	bpl cp10
	clc
	adc #1
	sta view+13
	sta view+15
	sta view+17
	sta view+19
	jmp walls_done

POINTER: .byte $18, $18, $7E, $3C, $18
HELD: .byte $FF, $81, $81, $81, $81, $81, $81, $81, $FF
VIEW_LOW: .byte 0, 40, 80, 120, 160, 200, 0, 40, 80, 120

start:
	sei
	cld
	ldx #$FF
	txs
	inx
	txa
clear:
	sta $00,x
	inx
	bne clear
	lda $FFE5       ; tells an emulator which board this is
	jsr walls_done
	ldx #9
	ldy #18
st_view:
	lda VIEW_LOW,x
	sta view,y
	lda #$F4
	sta view+1,y
	dey
	dey
	dex
	bpl st_view
	lda #1          ; mirrored playfield
	sta CTRLPF
	lda #5
	sta NUSIZ0
	lda #7
	sta NUSIZ1
	lda #WHITE
	sta COLUP0
	lda #HELD_COLOR
	sta COLUP1
	lda #2
	sta VBLANK
	sta WSYNC       ; the sprites never move: the pointer at 72, the box in hand at 64
	ldx #7
st_wait:
	dex
	bne st_wait
	bit t0
	sta RESP1
	sta RESP0
	lda #P0_MOVE
	sta HMP0
	lda #P1_MOVE
	sta HMP1
	sta WSYNC
	sta HMOVE
	lda #20         ; no letter until there is a room to face in
	sta letter
	lda #40
	sta TIM64T
	jsr new_truck
	lda #2
	sta phase
	ldx #9
	lda #0
st_hud:
	sta hudm,x      ; no clock on the title
	dex
	bpl st_hud
	jmp redraw

.org $FFFC
	.word start, start
