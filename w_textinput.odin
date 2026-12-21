package ovisiotui

// Single-line text input bound to a Text_Model.

import "core:mem"
import "core:unicode"
import "core:unicode/utf8"

Text_Input :: struct {
	using widget: Widget,
	model:        ^Text_Model, // not owned unless it is &own_model
	own_model:    Text_Model,
	password:     bool, // draw '*' instead of the characters
	pref_width:   int,
	max_length:   int, // in characters, 0 = unlimited
	buf:          [dynamic]rune,
	seen:         Model_Version,
	cur, anchor:  int, // cursor and selection anchor (rune indices)
	scroll:       int,
}

new_text_input :: proc(
	m: ^Text_Model = nil,
	allocator := context.allocator,
	loc := #caller_location,
) -> ^Text_Input {
	ti := new_widget(Text_Input, allocator, loc)
	text_model_init(&ti.own_model, "", allocator, loc)
	ti.model = m != nil ? m : &ti.own_model
	ti.buf = make([dynamic]rune, allocator, loc)
	ti.seen = max(Model_Version)
	ti.pref_width = 20
	ti.weight_x = 1
	return ti
}

// Reload the buffer when the model changed behind our back.
@(private = "file")
sync :: proc(ti: ^Text_Input) {
	if ti.model.version == ti.seen {
		return
	}
	clear(&ti.buf)
	for r in ti.model.text {
		append(&ti.buf, r)
	}
	ti.cur = min(ti.cur, len(ti.buf))
	if ti.seen == max(Model_Version) {
		ti.cur = len(ti.buf)
	}
	ti.anchor = ti.cur
	ti.seen = ti.model.version
}

@(private = "file")
commit :: proc(ti: ^Text_Input) {
	s := utf8.runes_to_string(ti.buf[:], context.temp_allocator)
	if ti.password {
		if s != ti.model.text {
			text_model_wipe(ti.model)
			if len(s) > 0 {
				text_model_set(ti.model, s)
			}
		}
		if len(s) > 0 {
			mem.zero_explicit(raw_data(s), len(s))
		}
	} else {
		text_model_set(ti.model, s)
	}
	ti.seen = ti.model.version
}

@(private = "file")
has_sel :: proc(ti: ^Text_Input) -> bool {
	return ti.cur != ti.anchor
}

@(private = "file")
sel_range :: proc(ti: ^Text_Input) -> (lo, hi: int) {
	return min(ti.cur, ti.anchor), max(ti.cur, ti.anchor)
}

// Select all text and put the cursor at the end.
text_input_select_all :: proc(ti: ^Text_Input) {
	sync(ti)
	ti.anchor = 0
	ti.cur = len(ti.buf)
}

@(private = "file")
delete_sel :: proc(ti: ^Text_Input) {
	lo, hi := sel_range(ti)
	remove_range(&ti.buf, lo, hi)
	ti.cur, ti.anchor = lo, lo
}

@(private = "file")
selected_string :: proc(ti: ^Text_Input) -> string {
	lo, hi := sel_range(ti)
	return utf8.runes_to_string(ti.buf[lo:hi], context.temp_allocator)
}

@(private = "file")
insert :: proc(ti: ^Text_Input, s: string) {
	if has_sel(ti) {
		delete_sel(ti)
	}
	n := utf8.rune_count(s)
	if ti.max_length > 0 && len(ti.buf) + n > ti.max_length {
		return
	}
	i := ti.cur
	for r in s {
		inject_at(&ti.buf, i, r)
		i += 1
	}
	ti.cur = i
	ti.anchor = i
	commit(ti)
}

@(private = "file")
move :: proc(ti: ^Text_Input, to: int, extend: bool) {
	ti.cur = clamp(to, 0, len(ti.buf))
	if !extend {
		ti.anchor = ti.cur
	}
}

@(private = "file")
is_word :: proc(r: rune) -> bool {
	return unicode.is_letter(r) || unicode.is_digit(r)
}

@(private = "file")
word_left :: proc(ti: ^Text_Input) -> int {
	i := ti.cur
	for i > 0 && !is_word(ti.buf[i - 1]) {
		i -= 1
	}
	for i > 0 && is_word(ti.buf[i - 1]) {
		i -= 1
	}
	return i
}

@(private = "file")
word_right :: proc(ti: ^Text_Input) -> int {
	i, n := ti.cur, len(ti.buf)
	for i < n && !is_word(ti.buf[i]) {
		i += 1
	}
	for i < n && is_word(ti.buf[i]) {
		i += 1
	}
	return i
}

text_input_handle :: proc(ctx: ^Context, ti: ^Text_Input, e: ^Event) -> bool {
	if e.kind != .Key {
		return false
	}
	sync(ti)
	k := e.key
	ext := .Shift in k.mods
	ctrl := .Ctrl in k.mods
	lo, hi := sel_range(ti)
	#partial switch k.key {
	case .Left:
		to := ctrl ? word_left(ti) : has_sel(ti) && !ext ? lo : ti.cur - 1
		move(ti, to, ext)
		return true
	case .Right:
		to := ctrl ? word_right(ti) : has_sel(ti) && !ext ? hi : ti.cur + 1
		move(ti, to, ext)
		return true
	case .Home:
		move(ti, 0, ext)
		return true
	case .End:
		move(ti, len(ti.buf), ext)
		return true
	case .Backspace:
		if has_sel(ti) {
			delete_sel(ti)
		} else if ti.cur > 0 {
			ordered_remove(&ti.buf, ti.cur - 1)
			ti.cur -= 1
			ti.anchor = ti.cur
		}
		commit(ti)
		return true
	case .Delete:
		if has_sel(ti) {
			delete_sel(ti)
		} else if ti.cur < len(ti.buf) {
			ordered_remove(&ti.buf, ti.cur)
		}
		commit(ti)
		return true
	case .Character:
		if ctrl && .Alt not_in k.mods {
			switch k.ch {
			case 'a':
				text_input_select_all(ti)
				return true
			case 'c':
				if ti.password || !has_sel(ti) {
					return false
				}
				ctx_set_clipboard(ctx, selected_string(ti))
				return true
			case 'x':
				if ti.password {
					return true
				}
				if !has_sel(ti) {
					return false
				}
				ctx_set_clipboard(ctx, selected_string(ti))
				delete_sel(ti)
				commit(ti)
				return true
			case 'v':
				insert(ti, ctx.clipboard)
				return true
			case 'u':
				remove_range(&ti.buf, 0, ti.cur)
				ti.cur, ti.anchor = 0, 0
				commit(ti)
				return true
			}
			return false
		}
		if key_printable(k) {
			buf, n := utf8.encode_rune(k.ch)
			insert(ti, string(buf[:n]))
			return true
		}
	}
	return false
}

@(private = "file")
index_at :: proc(ti: ^Text_Input, mx: int) -> int {
	return clamp(ti.scroll + mx - ti.rect.x, 0, len(ti.buf))
}

text_input_handle_mouse :: proc(
	_: ^Context,
	ti: ^Text_Input,
	m: ^Mouse_Event,
) -> bool {
	sync(ti)
	if m.button != 0 {
		return false
	}
	#partial switch m.kind {
	case .Press:
		if m.clicks >= 2 {
			text_input_select_all(ti)
			return true
		}
		ti.cur = index_at(ti, m.x)
		if .Shift not_in m.mods {
			ti.anchor = ti.cur
		}
		return true
	case .Drag:
		ti.cur = index_at(ti, m.x)
		return true
	}
	return m.kind == .Release
}

text_input_draw :: proc(c: ^Canvas, ctx: ^Context, ti: ^Text_Input) {
	sync(ti)
	t := &ctx.theme
	focused := ctx_is_focused(ctx, ti)
	w := ti.rect.w
	if ti.cur < ti.scroll {
		ti.scroll = ti.cur
	}
	if ti.cur >= ti.scroll + w {
		ti.scroll = ti.cur - w + 1
	}
	ti.scroll = max(0, ti.scroll)
	base := ti.disabled ? t.disabled : focused ? t.input_focus : t.input
	canvas_fill(c, {ti.rect.x, ti.rect.y, w, 1}, ' ', base)
	lo, hi := sel_range(ti)
	for i in 0 ..< w {
		idx := ti.scroll + i
		if idx >= len(ti.buf) {
			break
		}
		st := lo != hi && idx >= lo && idx < hi ? t.input_selection : base
		ch := ti.password ? '*' : ti.buf[idx]
		canvas_put(c, ti.rect.x + i, ti.rect.y, ch, st)
	}
	if focused {
		ctx_show_cursor(ctx, ti.rect.x + ti.cur - ti.scroll, ti.rect.y)
	}
}
