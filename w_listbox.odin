package ovisiotui

// Scrolling list box bound to a List_Model. Enter or a double click posts
// `Activated` with the list box's `id`.

import "core:unicode"
import "core:unicode/utf8"

List_Box :: struct {
	using widget:            Widget,
	model:                   ^List_Model, // not owned unless &own_model
	own_model:               List_Model,
	pref_width, pref_height: int,
	no_typeahead:            bool, // do not consume character keys to jump
	last_sel:                int,
	last_version:            Model_Version,
	drag_bar:                bool,
}

new_list_box :: proc(
	m: ^List_Model = nil,
	allocator := context.allocator,
	loc := #caller_location,
) -> ^List_Box {
	lb := new_widget(List_Box, allocator, loc)
	list_model_init(&lb.own_model, nil, allocator, loc)
	lb.model = m != nil ? m : &lb.own_model
	lb.pref_width, lb.pref_height = 24, 8
	lb.last_sel = -1
	lb.last_version = max(Model_Version)
	lb.weight_x, lb.weight_y = 1, 1
	return lb
}

@(private = "file")
page :: proc(lb: ^List_Box) -> int {
	return max(1, lb.rect.h)
}

// True when the vertical scrollbar is shown for the current items and rect.
list_box_has_scrollbar :: proc(lb: ^List_Box) -> bool {
	return list_model_len(lb.model) > lb.rect.h && lb.rect.h >= 3
}

// Usable text width inside `lb.rect`, excluding the 1-cell left margin and
// the vertical scrollbar (if shown).
list_box_content_width :: proc(lb: ^List_Box) -> int {
	bar := list_box_has_scrollbar(lb) ? 1 : 0
	return max(0, lb.rect.w - 1 - bar)
}

@(private = "file")
clamp_top :: proc(lb: ^List_Box, top: int) -> int {
	return max(0, min(top, max(0, list_model_len(lb.model) - page(lb))))
}

@(private = "file")
ensure_visible :: proc(lb: ^List_Box) {
	m := lb.model
	s, top := m.selected, m.top
	if s < top {
		top = s
	} else if s >= top + page(lb) {
		top = s - page(lb) + 1
	}
	list_model_set_top(m, clamp_top(lb, top))
}

@(private = "file")
select :: proc(lb: ^List_Box, i: int) {
	list_model_set_selected(lb.model, i)
	ensure_visible(lb)
}

@(private = "file")
first_rune_lower :: proc(s: string) -> rune {
	r, _ := utf8.decode_rune(s)
	return unicode.to_lower(r)
}

list_box_handle :: proc(ctx: ^Context, lb: ^List_Box, e: ^Event) -> bool {
	if e.kind != .Key || e.key.mods & {.Ctrl, .Alt} != {} {
		return false
	}
	m := lb.model
	n := list_model_len(m)
	#partial switch e.key.key {
	case .Up:
		select(lb, m.selected - 1)
	case .Down:
		select(lb, m.selected + 1)
	case .Page_Up:
		select(lb, m.selected - page(lb) + 1)
	case .Page_Down:
		select(lb, m.selected + page(lb) - 1)
	case .Home:
		select(lb, 0)
	case .End:
		select(lb, n - 1)
	case .Enter:
		if n > 0 {
			ctx_activate(ctx, lb.id)
		}
	case .Character:
		if lb.no_typeahead || !key_printable(e.key) {
			return false
		}
		// Jump to the next item starting with the typed letter.
		ch := unicode.to_lower(e.key.ch)
		for k in 1 ..= n {
			i := (m.selected + k) % n
			if len(m.items[i]) > 0 && first_rune_lower(m.items[i]) == ch {
				select(lb, i)
				break
			}
		}
	case:
		return false
	}
	return true
}

list_box_handle_mouse :: proc(
	ctx: ^Context,
	lb: ^List_Box,
	me: ^Mouse_Event,
) -> bool {
	m := lb.model
	n := list_model_len(m)
	r := lb.rect
	#partial switch me.kind {
	case .Wheel_Up:
		list_model_set_top(m, max(0, m.top - 3))
		return true
	case .Wheel_Down:
		list_model_set_top(m, max(0, min(m.top + 3, n - page(lb))))
		return true
	}
	if me.button != 0 {
		return false
	}
	on_bar := list_box_has_scrollbar(lb) && me.x == rect_right(r) - 1
	#partial switch me.kind {
	case .Press:
		lb.drag_bar = on_bar
		if on_bar {
			top := vscroll_click(r.y, r.h, me.y, n, page(lb), m.top, false)
			list_model_set_top(m, top)
			return true
		}
		if i := m.top + (me.y - r.y); i < n {
			list_model_set_selected(m, i)
		}
		lb.last_sel = m.selected
		if me.clicks >= 2 && n > 0 {
			ctx_activate(ctx, lb.id)
		}
		return true
	case .Drag:
		if lb.drag_bar {
			top := vscroll_click(r.y, r.h, me.y, n, page(lb), m.top, true)
			list_model_set_top(m, top)
		} else {
			y := clamp(me.y, r.y, rect_bottom(r) - 1)
			list_model_set_selected(m, m.top + y - r.y)
			ensure_visible(lb)
		}
		return true
	}
	return me.kind == .Release
}

list_box_draw :: proc(c: ^Canvas, ctx: ^Context, lb: ^List_Box) {
	t := &ctx.theme
	m := lb.model
	r := lb.rect
	if m.selected != lb.last_sel || m.version != lb.last_version {
		lb.last_sel = m.selected
		lb.last_version = m.version
		ensure_visible(lb)
	}
	list_model_set_top(m, clamp_top(lb, m.top))
	focused := ctx_is_focused(ctx, lb)
	bar := list_box_has_scrollbar(lb)
	w := r.w - (bar ? 1 : 0)
	for row in 0 ..< r.h {
		i := m.top + row
		y := r.y + row
		if i >= list_model_len(m) {
			canvas_fill(c, {r.x, y, w, 1}, ' ', t.list_item)
			continue
		}
		st := t.list_item
		if i == m.selected {
			st = focused ? t.list_focused : t.list_selected
		}
		canvas_fill(c, {r.x, y, w, 1}, ' ', st)
		canvas_push_clip(c, {r.x, y, w, 1})
		canvas_text(c, r.x + 1, y, m.items[i], st)
		canvas_pop_clip(c)
	}
	if bar {
		n := list_model_len(m)
		draw_vscroll(c, ctx, rect_right(r) - 1, r.y, r.h, m.top, n, page(lb))
	}
}
