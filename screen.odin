package ovisiotui

// Cell buffer, clipping canvas and differential flushing.

import "core:strings"

@(private = "file", rodata)
ZERO_WIDTH := [?][2]rune{{0x300, 0x36F}, {0x200B, 0x200F}, {0xFE00, 0xFE0F}}

@(private = "file", rodata)
DOUBLE_WIDTH := [?][2]rune {
	{0x1100, 0x115F},
	{0x2E80, 0xA4CF},
	{0xAC00, 0xD7A3},
	{0xF900, 0xFAFF},
	{0xFE30, 0xFE6F},
	{0xFF00, 0xFF60},
	{0xFFE0, 0xFFE6},
	{0x1F300, 0x1F64F},
	{0x20000, 0x3FFFD},
}

// Display width of a code point (0 combining, 2 wide, 1 otherwise).
char_width :: proc "contextless" (c: rune) -> int {
	if c < 0x300 {
		return 1
	}
	for r in ZERO_WIDTH {
		if c >= r[0] && c <= r[1] {
			return 0
		}
	}
	for r in DOUBLE_WIDTH {
		if c >= r[0] && c <= r[1] {
			return 2
		}
	}
	return 1
}

// Display width of a string.
text_width :: proc "contextless" (s: string) -> (w: int) {
	for c in s {
		w += char_width(c)
	}
	return
}

// One screen cell. `ch == 0` marks the right half of a wide character.
Cell :: struct {
	ch:    rune,
	style: Style,
}

BLANK_CELL :: Cell{' ', {}}

// A drawing surface with an absolute coordinate system and a clip
// rectangle.
Canvas :: struct {
	width, height: int,
	cells:         []Cell,
	clip:          Rect,
	clip_stack:    [dynamic]Rect,
}

canvas_init :: proc(c: ^Canvas, w, h: int, allocator := context.allocator) {
	c.clip_stack = make([dynamic]Rect, allocator)
	canvas_resize(c, w, h)
}

canvas_destroy :: proc(c: ^Canvas) {
	delete(c.cells, c.clip_stack.allocator)
	delete(c.clip_stack)
	c^ = {}
}

canvas_resize :: proc(c: ^Canvas, w, h: int) {
	allocator := c.clip_stack.allocator
	delete(c.cells, allocator)
	c.width = max(w, 0)
	c.height = max(h, 0)
	c.cells = make([]Cell, c.width * c.height, allocator)
	for &cell in c.cells {
		cell = BLANK_CELL
	}
	c.clip = {0, 0, c.width, c.height}
	clear(&c.clip_stack)
}

canvas_push_clip :: proc(c: ^Canvas, r: Rect) {
	append(&c.clip_stack, c.clip)
	c.clip = rect_intersect(c.clip, r)
}

canvas_pop_clip :: proc(c: ^Canvas) {
	c.clip = pop(&c.clip_stack)
}

canvas_get :: proc(c: ^Canvas, x, y: int) -> Cell {
	return c.cells[y * c.width + x]
}

canvas_put :: proc(c: ^Canvas, x, y: int, ch: rune, s: Style) {
	if !rect_contains(c.clip, x, y) {
		return
	}
	c.cells[y * c.width + x] = {ch, s}
}

// Write a string; returns the number of columns advanced.
canvas_text :: proc(c: ^Canvas, x, y: int, str: string, s: Style) -> int {
	cx := x
	for ch in str {
		w := char_width(ch)
		if w == 0 {
			continue
		}
		canvas_put(c, cx, y, ch, s)
		if w == 2 {
			canvas_put(c, cx + 1, y, 0, s)
		}
		cx += w
	}
	return cx - x
}

canvas_fill :: proc(c: ^Canvas, r: Rect, ch: rune, s: Style) {
	rr := rect_intersect(r, c.clip)
	for yy in rr.y ..< rect_bottom(rr) {
		for xx in rr.x ..< rect_right(rr) {
			c.cells[yy * c.width + xx] = {ch, s}
		}
	}
}

// Re-style existing cells (used for shadows), keeping the characters.
canvas_restyle :: proc(c: ^Canvas, r: Rect, s: Style) {
	rr := rect_intersect(r, c.clip)
	for yy in rr.y ..< rect_bottom(rr) {
		for xx in rr.x ..< rect_right(rr) {
			c.cells[yy * c.width + xx].style = s
		}
	}
}

// Cast a Turbo Vision drop shadow (2 columns right, 1 row below `r`),
// re-styling existing cells while keeping their characters.
canvas_shadow :: proc(c: ^Canvas, r: Rect, s: Style) {
	canvas_restyle(c, {rect_right(r), r.y + 1, 2, r.h}, s)
	if r.w > 2 {
		canvas_restyle(c, {r.x + 2, rect_bottom(r), r.w - 2, 1}, s)
	}
}

// Plain text of one row (for tests). Allocated with `allocator`.
canvas_row_text :: proc(
	c: ^Canvas,
	y: int,
	allocator := context.temp_allocator,
) -> string {
	b := strings.builder_make(allocator)
	for x in 0 ..< c.width {
		ch := c.cells[y * c.width + x].ch
		if ch != 0 {
			strings.write_rune(&b, ch)
		}
	}
	return strings.to_string(b)
}

// Renders a Canvas to ANSI escape output, emitting only the differences from
// the previous frame.
Flusher :: struct {
	front:      [dynamic]Cell,
	fw, fh:     int,
	true_color: bool,
}

flusher_init :: proc(f: ^Flusher, allocator := context.allocator) {
	f.front = make([dynamic]Cell, allocator)
	f.true_color = true
	flusher_invalidate(f)
}

flusher_destroy :: proc(f: ^Flusher) {
	delete(f.front)
	f^ = {}
}

// Force a full redraw next time.
flusher_invalidate :: proc(f: ^Flusher) {
	f.fw, f.fh = -1, -1
}

// Append the escape sequences that bring the terminal up to date with `c`.
flusher_flush :: proc(f: ^Flusher, c: ^Canvas, o: ^strings.Builder) {
	if f.fw != c.width || f.fh != c.height {
		resize(&f.front, c.width * c.height)
		for &cell in f.front {
			cell.ch = max(rune) // never equal
		}
		f.fw, f.fh = c.width, c.height
		strings.write_string(o, "\x1b[0m\x1b[2J")
	}
	cur: Style
	cur_valid := false
	cx, cy := -1, -1
	for y in 0 ..< c.height {
		for x in 0 ..< c.width {
			i := y * c.width + x
			cell := c.cells[i]
			if cell.ch == 0 {
				f.front[i] = cell
				continue
			}
			if f.front[i] == cell {
				continue
			}
			f.front[i] = cell
			if cx != x || cy != y {
				write_cursor_pos(o, x, y)
			}
			if !cur_valid || cur != cell.style {
				write_sgr(f, o, cell.style)
				cur = cell.style
				cur_valid = true
			}
			strings.write_rune(o, cell.ch)
			cx = x + char_width(cell.ch)
			cy = y
		}
	}
	if cur_valid {
		strings.write_string(o, "\x1b[0m")
	}
}

// `ESC[row;colH` for the 0-based cell (x, y).
write_cursor_pos :: proc(o: ^strings.Builder, x, y: int) {
	strings.write_string(o, "\x1b[")
	strings.write_int(o, y + 1)
	strings.write_byte(o, ';')
	strings.write_int(o, x + 1)
	strings.write_byte(o, 'H')
}

@(private)
write_sgr :: proc(f: ^Flusher, o: ^strings.Builder, s: Style) {
	strings.write_string(o, "\x1b[0")
	if .Bold in s.attrs {
		strings.write_string(o, ";1")
	}
	if .Dim in s.attrs {
		strings.write_string(o, ";2")
	}
	if .Underline in s.attrs {
		strings.write_string(o, ";4")
	}
	if .Reverse in s.attrs {
		strings.write_string(o, ";7")
	}
	write_color(f, o, s.fg, false)
	write_color(f, o, s.bg, true)
	strings.write_byte(o, 'm')
}

@(private)
write_color :: proc(f: ^Flusher, o: ^strings.Builder, c: Color, bg: bool) {
	// Palette indices are in DOS/VGA order (1 = blue, 4 = red); ANSI SGR
	// swaps those bits (1 = red, 4 = blue).
	@(static, rodata)
	DOS_TO_ANSI := [8]int{0, 4, 2, 6, 1, 5, 3, 7}

	switch c.kind {
	case .Default:
	case .Palette:
		a := DOS_TO_ANSI[c.r & 7]
		base := c.r < 8 ? (bg ? 40 : 30) : (bg ? 100 : 90)
		strings.write_byte(o, ';')
		strings.write_int(o, base + a)
	case .Rgb:
		if f.true_color {
			strings.write_string(o, bg ? ";48;2;" : ";38;2;")
			strings.write_uint(o, uint(c.r))
			strings.write_byte(o, ';')
			strings.write_uint(o, uint(c.g))
			strings.write_byte(o, ';')
			strings.write_uint(o, uint(c.b))
		} else {
			strings.write_string(o, bg ? ";48;5;" : ";38;5;")
			strings.write_int(o, rgb_to_256(c))
		}
	}
}

// Nearest entry of the xterm 6x6x6 colour cube.
rgb_to_256 :: proc "contextless" (c: Color) -> int {
	q :: proc "contextless" (v: u8) -> int {
		v := int(v)
		return v < 48 ? 0 : v < 115 ? 1 : (v - 35) / 40
	}
	return 16 + 36 * q(c.r) + 6 * q(c.g) + q(c.b)
}
