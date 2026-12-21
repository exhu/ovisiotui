package ovisiotui

// Multi-line text editor widget bound to a Text_Model.

import "core:strings"
import "core:unicode"
import "core:unicode/utf8"

Line :: [dynamic]rune

@(private = "file", rodata)
SPACES := "                                                                "

Text_Area :: struct {
	using widget: Widget,
	model:        ^Text_Model, // not owned unless it is &own_model
	own_model:    Text_Model,
	read_only:    bool,
	lines:        [dynamic]Line, // never empty while in use
	seen:         Model_Version,
	row, col:     int, // cursor
	arow, acol:   int, // selection anchor
	top, left:    int, // scroll position
	want_col:     int, // column kept while moving vertically
	drag_bar:     bool,
}

new_text_area :: proc(
	m: ^Text_Model = nil,
	allocator := context.allocator,
	loc := #caller_location,
) -> ^Text_Area {
	ta := new_widget(Text_Area, allocator, loc)
	text_model_init(&ta.own_model, "", allocator, loc)
	ta.model = m != nil ? m : &ta.own_model
	ta.lines = make([dynamic]Line, allocator, loc)
	ta.seen = max(Model_Version)
	ta.weight_x, ta.weight_y = 1, 1
	return ta
}

// Free the line buffers (used by widget_destroy).
text_area_free_lines :: proc(ta: ^Text_Area) {
	for l in ta.lines {
		delete(l)
	}
	delete(ta.lines)
	ta.lines = nil
}

// Cursor row (0-based).
text_area_cursor_row :: proc(ta: ^Text_Area) -> int {
	sync(ta)
	return ta.row
}

// Cursor column (0-based, in characters).
text_area_cursor_col :: proc(ta: ^Text_Area) -> int {
	sync(ta)
	return ta.col
}

text_area_line_count :: proc(ta: ^Text_Area) -> int {
	sync(ta)
	return len(ta.lines)
}

@(private = "file")
view_w :: proc(ta: ^Text_Area) -> int {
	return max(1, ta.rect.w - 1)
}

@(private = "file")
view_h :: proc(ta: ^Text_Area) -> int {
	return max(1, ta.rect.h)
}

@(private = "file")
new_line :: proc(ta: ^Text_Area, s: string = "") -> Line {
	l := make(Line, ta.lines.allocator)
	for r in s {
		append(&l, r)
	}
	return l
}

// Like strings.split_iterator on '\n', but also yields a trailing empty
// piece ("a\n" -> "a", ""), so every '\n' starts a new line.
@(private = "file")
next_line :: proc(s: ^string, done: ^bool) -> (line: string, ok: bool) {
	if done^ {
		return "", false
	}
	if i := strings.index_byte(s^, '\n'); i >= 0 {
		line = s[:i]
		s^ = s[i + 1:]
	} else {
		line = s^
		done^ = true
	}
	return line, true
}

@(private = "file")
sync :: proc(ta: ^Text_Area) {
	if ta.model.version == ta.seen {
		return
	}
	for l in ta.lines {
		delete(l)
	}
	clear(&ta.lines)
	s := ta.model.text
	done := false
	for part in next_line(&s, &done) {
		append(&ta.lines, new_line(ta, strings.trim_suffix(part, "\r")))
	}
	if len(ta.lines) == 0 {
		append(&ta.lines, new_line(ta))
	}
	ta.row = min(ta.row, len(ta.lines) - 1)
	ta.col = min(ta.col, len(ta.lines[ta.row]))
	ta.arow, ta.acol = ta.row, ta.col
	ta.top = min(ta.top, max(0, len(ta.lines) - 1))
	ta.seen = ta.model.version
}

@(private = "file")
commit :: proc(ta: ^Text_Area) {
	b := strings.builder_make(context.temp_allocator)
	for l, i in ta.lines {
		if i > 0 {
			strings.write_byte(&b, '\n')
		}
		for r in l {
			strings.write_rune(&b, r)
		}
	}
	text_model_set(ta.model, strings.to_string(b))
	ta.seen = ta.model.version
}

// Move the cursor to `line` (0-based) and scroll it into view.
text_area_goto_line :: proc(ta: ^Text_Area, line: int) {
	sync(ta)
	ta.row = clamp(line, 0, len(ta.lines) - 1)
	ta.col = 0
	ta.arow, ta.acol = ta.row, ta.col
	ensure_visible(ta)
}

// Index of `needle` in `hay` at or after `from`, ignoring case; -1 if none.
@(private = "file")
find_runes :: proc(hay, needle: []rune, from: int) -> int {
	outer: for i in from ..= len(hay) - len(needle) {
		for n, j in needle {
			if unicode.to_lower(hay[i + j]) != n {
				continue outer
			}
		}
		return i
	}
	return -1
}

// Search forward from the cursor (wrapping around) and select the match.
// Case-insensitive.
text_area_find :: proc(ta: ^Text_Area, needle: string) -> bool {
	sync(ta)
	if len(needle) == 0 {
		return false
	}
	nd := make([dynamic]rune, context.temp_allocator)
	for r in needle {
		append(&nd, unicode.to_lower(r))
	}
	n := len(ta.lines)
	for k in 0 ..= n {
		r := (ta.row + k) % n
		ln := ta.lines[r][:]
		from := k == 0 ? min(ta.col, len(ln)) : 0
		if at := find_runes(ln, nd[:], from); at >= 0 {
			ta.row, ta.arow = r, r
			ta.acol = at
			ta.col = at + len(nd)
			ensure_visible(ta)
			return true
		}
	}
	return false
}

@(private = "file")
has_sel :: proc(ta: ^Text_Area) -> bool {
	return ta.row != ta.arow || ta.col != ta.acol
}

// Selection bounds in document order.
@(private = "file")
ordered :: proc(ta: ^Text_Area) -> (r0, c0, r1, c1: int) {
	if ta.arow < ta.row || (ta.arow == ta.row && ta.acol <= ta.col) {
		return ta.arow, ta.acol, ta.row, ta.col
	}
	return ta.row, ta.col, ta.arow, ta.acol
}

// The selected text (temp allocated).
@(private = "file")
selected_text :: proc(ta: ^Text_Area) -> string {
	r0, c0, r1, c1 := ordered(ta)
	b := strings.builder_make(context.temp_allocator)
	for r in r0 ..= r1 {
		l := ta.lines[r][:]
		from := r == r0 ? c0 : 0
		to := r == r1 ? c1 : len(l)
		if r > r0 {
			strings.write_byte(&b, '\n')
		}
		for ch in l[from:to] {
			strings.write_rune(&b, ch)
		}
	}
	return strings.to_string(b)
}

@(private = "file")
delete_sel :: proc(ta: ^Text_Area) {
	r0, c0, r1, c1 := ordered(ta)
	first := &ta.lines[r0]
	if r0 == r1 {
		remove_range(first, c0, c1)
	} else {
		resize(first, c0)
		append(first, ..ta.lines[r1][c1:])
		for r in r0 + 1 ..= r1 {
			delete(ta.lines[r])
		}
		remove_range(&ta.lines, r0 + 1, r1 + 1)
	}
	ta.row, ta.arow = r0, r0
	ta.col, ta.acol = c0, c0
	ta.want_col = ta.col
}

@(private = "file")
insert :: proc(ta: ^Text_Area, s: string) {
	if ta.read_only {
		return
	}
	if has_sel(ta) {
		delete_sel(ta)
	}
	rest := s
	first, done := true, false
	for part in next_line(&rest, &done) {
		if !first {
			// Break the line at the cursor.
			cur := &ta.lines[ta.row]
			tail := new_line(ta)
			append(&tail, ..cur[ta.col:])
			resize(cur, ta.col)
			inject_at(&ta.lines, ta.row + 1, tail)
			ta.row += 1
			ta.col = 0
		}
		first = false
		for r in part {
			inject_at(&ta.lines[ta.row], ta.col, r)
			ta.col += 1
		}
	}
	ta.arow, ta.acol = ta.row, ta.col
	ta.want_col = ta.col
	commit(ta)
}

@(private = "file")
ensure_visible :: proc(ta: ^Text_Area) {
	if ta.row < ta.top {
		ta.top = ta.row
	}
	if ta.row >= ta.top + view_h(ta) {
		ta.top = ta.row - view_h(ta) + 1
	}
	if ta.col < ta.left {
		ta.left = ta.col
	}
	if ta.col >= ta.left + view_w(ta) {
		ta.left = ta.col - view_w(ta) + 1
	}
	ta.top = max(0, ta.top)
	ta.left = max(0, ta.left)
}

@(private = "file")
move_to :: proc(ta: ^Text_Area, r, c: int, extend: bool, keep_want := false) {
	ta.row = clamp(r, 0, len(ta.lines) - 1)
	ta.col = clamp(c, 0, len(ta.lines[ta.row]))
	if !keep_want {
		ta.want_col = ta.col
	}
	if !extend {
		ta.arow, ta.acol = ta.row, ta.col
	}
	ensure_visible(ta)
}

text_area_handle :: proc(ctx: ^Context, ta: ^Text_Area, e: ^Event) -> bool {
	if e.kind != .Key {
		return false
	}
	sync(ta)
	k := e.key
	ext := .Shift in k.mods
	ctrl := .Ctrl in k.mods
	#partial switch k.key {
	case .Up:
		move_to(ta, ta.row - 1, ta.want_col, ext, true)
	case .Down:
		move_to(ta, ta.row + 1, ta.want_col, ext, true)
	case .Left:
		if ta.col > 0 {
			move_to(ta, ta.row, ta.col - 1, ext)
		} else if ta.row > 0 {
			move_to(ta, ta.row - 1, len(ta.lines[ta.row - 1]), ext)
		}
	case .Right:
		if ta.col < len(ta.lines[ta.row]) {
			move_to(ta, ta.row, ta.col + 1, ext)
		} else if ta.row + 1 < len(ta.lines) {
			move_to(ta, ta.row + 1, 0, ext)
		}
	case .Home:
		move_to(ta, ctrl ? 0 : ta.row, 0, ext)
	case .End:
		move_to(ta, ctrl ? len(ta.lines) - 1 : ta.row, max(int), ext)
	case .Page_Up:
		move_to(ta, ta.row - view_h(ta) + 1, ta.want_col, ext, true)
		ta.top = max(0, ta.top - view_h(ta) + 1)
	case .Page_Down:
		move_to(ta, ta.row + view_h(ta) - 1, ta.want_col, ext, true)
	case .Enter:
		if !ta.read_only {
			// Keep the indentation of the current line.
			line := ta.lines[ta.row][:]
			ind := 0
			for ind < len(line) && line[ind] == ' ' && ind < ta.col {
				ind += 1
			}
			nl := []string{"\n", SPACES[:min(ind, len(SPACES))]}
			insert(ta, strings.concatenate(nl, context.temp_allocator))
			ensure_visible(ta)
		}
	case .Tab:
		insert(ta, SPACES[:4 - ta.col % 4])
		ensure_visible(ta)
	case .Backspace:
		if ta.read_only {
			return true
		}
		if has_sel(ta) {
			delete_sel(ta)
		} else if ta.col > 0 {
			ordered_remove(&ta.lines[ta.row], ta.col - 1)
			ta.col -= 1
			ta.acol = ta.col
			ta.want_col = ta.col
		} else if ta.row > 0 {
			prev := &ta.lines[ta.row - 1]
			pl := len(prev)
			append(prev, ..ta.lines[ta.row][:])
			delete(ta.lines[ta.row])
			ordered_remove(&ta.lines, ta.row)
			ta.row -= 1
			ta.col = pl
			ta.arow, ta.acol = ta.row, ta.col
			ta.want_col = ta.col
		}
		commit(ta)
		ensure_visible(ta)
	case .Delete:
		if ta.read_only {
			return true
		}
		if has_sel(ta) {
			delete_sel(ta)
		} else if ta.col < len(ta.lines[ta.row]) {
			ordered_remove(&ta.lines[ta.row], ta.col)
		} else if ta.row + 1 < len(ta.lines) {
			append(&ta.lines[ta.row], ..ta.lines[ta.row + 1][:])
			delete(ta.lines[ta.row + 1])
			ordered_remove(&ta.lines, ta.row + 1)
		}
		commit(ta)
	case .Character:
		if ctrl && .Alt not_in k.mods {
			return handle_ctrl(ctx, ta, k.ch)
		}
		if !key_printable(k) {
			return false
		}
		buf, n := utf8.encode_rune(k.ch)
		insert(ta, string(buf[:n]))
		ensure_visible(ta)
	case:
		return false
	}
	return true
}

@(private = "file")
handle_ctrl :: proc(ctx: ^Context, ta: ^Text_Area, ch: rune) -> bool {
	switch ch {
	case 'a':
		ta.arow, ta.acol = 0, 0
		ta.row = len(ta.lines) - 1
		ta.col = len(ta.lines[ta.row])
	case 'c':
		if !has_sel(ta) {
			return false
		}
		ctx_set_clipboard(ctx, selected_text(ta))
	case 'x':
		if !has_sel(ta) {
			return false
		}
		ctx_set_clipboard(ctx, selected_text(ta))
		if !ta.read_only {
			delete_sel(ta)
			commit(ta)
		}
	case 'v':
		insert(ta, ctx.clipboard)
		ensure_visible(ta)
	case 'k':
		// Delete the current line.
		if ta.read_only {
			return true
		}
		if len(ta.lines) > 1 {
			delete(ta.lines[ta.row])
			ordered_remove(&ta.lines, ta.row)
		} else {
			clear(&ta.lines[0])
		}
		ta.row = min(ta.row, len(ta.lines) - 1)
		ta.col, ta.acol = 0, 0
		ta.arow = ta.row
		commit(ta)
	case:
		return false
	}
	return true
}

@(private = "file")
place :: proc(ta: ^Text_Area, mx, my: int, extend: bool) {
	move_to(ta, ta.top + my - ta.rect.y, ta.left + mx - ta.rect.x, extend)
}

text_area_handle_mouse :: proc(
	_: ^Context,
	ta: ^Text_Area,
	m: ^Mouse_Event,
) -> bool {
	sync(ta)
	r := ta.rect
	n := len(ta.lines)
	#partial switch m.kind {
	case .Wheel_Up:
		ta.top = max(0, ta.top - 3)
		return true
	case .Wheel_Down:
		ta.top = max(0, min(ta.top + 3, n - 1))
		return true
	}
	if m.button != 0 {
		return false
	}
	on_bar := m.x == rect_right(r) - 1
	#partial switch m.kind {
	case .Press:
		ta.drag_bar = on_bar
		if on_bar {
			ta.top = vscroll_click(r.y, r.h, m.y, n, view_h(ta), ta.top, false)
		} else {
			place(ta, m.x, m.y, .Shift in m.mods)
		}
		return true
	case .Drag:
		if ta.drag_bar {
			ta.top = vscroll_click(r.y, r.h, m.y, n, view_h(ta), ta.top, true)
		} else {
			y := clamp(m.y, r.y, rect_bottom(r) - 1)
			place(ta, min(m.x, rect_right(r) - 2), y, true)
		}
		return true
	}
	return m.kind == .Release
}

text_area_draw :: proc(c: ^Canvas, ctx: ^Context, ta: ^Text_Area) {
	sync(ta)
	t := &ctx.theme
	r := ta.rect
	focused := ctx_is_focused(ctx, ta)
	base := ta.disabled ? t.disabled : t.input
	ta.top = clamp(ta.top, 0, len(ta.lines) - 1)
	r0, c0, r1, c1 := ordered(ta)
	sel := has_sel(ta)
	vw := view_w(ta)
	for ry in 0 ..< r.h {
		ln := ta.top + ry
		y := r.y + ry
		canvas_fill(c, {r.x, y, vw, 1}, ' ', base)
		if ln >= len(ta.lines) {
			continue
		}
		s := ta.lines[ln][:]
		for cx in 0 ..< vw {
			idx := ta.left + cx
			in_sel :=
				sel &&
				(ln > r0 || (ln == r0 && idx >= c0)) &&
				(ln < r1 || (ln == r1 && idx < c1))
			if idx >= len(s) && !in_sel {
				continue
			}
			ch := idx < len(s) && s[idx] != '\t' ? s[idx] : ' '
			canvas_put(c, r.x + cx, y, ch, in_sel ? t.input_selection : base)
		}
	}
	n := len(ta.lines)
	draw_vscroll(c, ctx, rect_right(r) - 1, r.y, r.h, ta.top, n, view_h(ta))
	if focused &&
	   ta.row >= ta.top &&
	   ta.row < ta.top + r.h &&
	   ta.col >= ta.left &&
	   ta.col < ta.left + vw {
		ctx_show_cursor(ctx, r.x + ta.col - ta.left, r.y + ta.row - ta.top)
	}
}
