package ovisiotui

// Drop-down combo box bound to a List_Model. Read-only: the field shows the
// selected item. Editable: the field is a Text_Input bound to a Text_Model
// and the drop-down list fills it when an item is chosen.
//
// The popup is drawn by the desktop as an overlay (see desktop_draw): an
// open combo box is found in the live widget tree, so no pointer to it is
// kept elsewhere. Choosing an item (Enter or click) or pressing Enter on the
// closed field posts `Activated` with the combo box's `id`.

import "core:unicode"
import "core:unicode/utf8"

// Width of the drop-down button at the right end of the field: " ▼ ".
COMBO_BUTTON_W :: 3

Combo_Box :: struct {
	using widget: Widget,
	model:        ^List_Model, // not owned unless &own_model
	own_model:    List_Model,
	text:         ^Text_Model, // editable only; not owned unless &own_text
	own_text:     Text_Model,
	input:        ^Text_Input, // editable only; owned, not in the tree
	editable:     bool,
	pref_width:   int,
	max_rows:     int, // popup height limit
	open:         bool,
	hover:        int, // highlighted item while open
	top:          int, // first item shown in the popup
	drag_bar:     bool, // dragging the popup scroll bar
	drag_field:   bool, // dragging inside the editable field
}

new_combo_box :: proc(
	m: ^List_Model = nil,
	allocator := context.allocator,
	loc := #caller_location,
) -> ^Combo_Box {
	cb := new_widget(Combo_Box, allocator, loc)
	list_model_init(&cb.own_model, nil, allocator, loc)
	text_model_init(&cb.own_text, "", allocator, loc)
	cb.model = m != nil ? m : &cb.own_model
	cb.text = &cb.own_text
	cb.input = new_text_input(cb.text, allocator, loc)
	cb.pref_width = 20
	cb.max_rows = 8
	cb.weight_x = 1
	return cb
}

// Free the combo's own models and its editing field.
combo_box_destroy :: proc(cb: ^Combo_Box) {
	widget_destroy(cb.input)
	list_model_destroy(&cb.own_model)
	text_model_destroy(&cb.own_text)
}

// Keep the inner Text_Input in step with the combo's geometry and state.
@(private = "file")
cb_sync :: proc(cb: ^Combo_Box) {
	cb.input.rect = {
		cb.rect.x,
		cb.rect.y,
		max(1, cb.rect.w - COMBO_BUTTON_W),
		1,
	}
	cb.input.disabled = cb.disabled
	cb.input.hidden = cb.hidden
}

@(private = "file")
field_right :: proc(cb: ^Combo_Box) -> int {
	return cb.rect.x + max(0, cb.rect.w - COMBO_BUTTON_W)
}

@(private = "file")
popup_rows :: proc(cb: ^Combo_Box) -> int {
	return clamp(list_model_len(cb.model), 1, max(1, cb.max_rows))
}

// Keep the highlight and the popup scroll position valid.
@(private = "file")
cb_fix_popup :: proc(cb: ^Combo_Box) {
	n := list_model_len(cb.model)
	rows := popup_rows(cb)
	cb.hover = clamp(cb.hover, 0, max(0, n - 1))
	cb.top = clamp(cb.top, 0, max(0, n - rows))
	if cb.hover < cb.top {
		cb.top = cb.hover
	} else if cb.hover >= cb.top + rows {
		cb.top = cb.hover - rows + 1
	}
}

combo_box_open :: proc(cb: ^Combo_Box) {
	if list_model_len(cb.model) == 0 {
		return
	}
	cb.open = true
	cb.hover = cb.model.selected
	cb.top = 0
	cb_fix_popup(cb)
}

combo_box_close :: proc(cb: ^Combo_Box) {
	cb.open = false
	cb.drag_bar = false
}

// Select item i, copy it into the field (editable) and post `Activated`.
@(private = "file")
cb_commit :: proc(ctx: ^Context, cb: ^Combo_Box, i: int) {
	list_model_set_selected(cb.model, i)
	if cb.editable {
		text_model_set(cb.text, list_model_current(cb.model))
	}
	combo_box_close(cb)
	ctx_activate(ctx, cb.id)
}

@(private = "file")
cb_first_rune_lower :: proc(s: string) -> rune {
	r, _ := utf8.decode_rune(s)
	return unicode.to_lower(r)
}

// Move the highlight (open popup) or the selection (closed, read-only).
@(private = "file")
cb_step :: proc(cb: ^Combo_Box, to: int) {
	n := list_model_len(cb.model)
	if n == 0 {
		return
	}
	cb.hover = clamp(to, 0, n - 1)
	cb_fix_popup(cb)
}

combo_box_handle :: proc(ctx: ^Context, cb: ^Combo_Box, e: ^Event) -> bool {
	if e.kind != .Key {
		return false
	}
	cb_sync(cb)
	k := e.key
	if cb.open {
		return combo_box_handle_open(ctx, cb, k)
	}
	if k.mods & {.Alt, .Ctrl} == {} {
		#partial switch k.key {
		case .Down, .F4:
			combo_box_open(cb)
			return true
		case .Enter:
			if cb.editable {
				ctx_activate(ctx, cb.id)
			} else {
				combo_box_open(cb)
			}
			return true
		}
	}
	if cb.editable {
		return text_input_handle(ctx, cb.input, e)
	}
	// Read-only: the arrows change the selection, letters jump to items.
	m := cb.model
	n := list_model_len(m)
	#partial switch k.key {
	case .Up:
		list_model_set_selected(m, m.selected - 1)
	case .Down:
		list_model_set_selected(m, m.selected + 1)
	case .Home:
		list_model_set_selected(m, 0)
	case .End:
		list_model_set_selected(m, n - 1)
	case .Character:
		if k.ch != ' ' && key_printable(k) {
			ch := unicode.to_lower(k.ch)
			for j in 1 ..= n {
				i := (m.selected + j) % n
				if len(m.items[i]) > 0 &&
				   cb_first_rune_lower(m.items[i]) == ch {
					list_model_set_selected(m, i)
					break
				}
			}
		} else if k.ch == ' ' && k.mods == {} {
			combo_box_open(cb)
		} else {
			return false
		}
	case:
		return false
	}
	return true
}

// Keys while the drop-down list is shown.
@(private = "file")
combo_box_handle_open :: proc(
	ctx: ^Context,
	cb: ^Combo_Box,
	k: Key_Event,
) -> bool {
	rows := popup_rows(cb)
	n := list_model_len(cb.model)
	#partial switch k.key {
	case .Up:
		cb_step(cb, cb.hover - 1)
	case .Down:
		cb_step(cb, cb.hover + 1)
	case .Page_Up:
		cb_step(cb, cb.hover - rows + 1)
	case .Page_Down:
		cb_step(cb, cb.hover + rows - 1)
	case .Home:
		cb_step(cb, 0)
	case .End:
		cb_step(cb, n - 1)
	case .Enter:
		cb_commit(ctx, cb, cb.hover)
	case .Escape:
		combo_box_close(cb)
	case .Tab, .Backtab:
		// Close and let the focus move on.
		combo_box_close(cb)
		return false
	case .Character:
		if cb.editable && key_printable(k) {
			// Typing leaves the list and goes into the field.
			combo_box_close(cb)
			ev := Event {
				kind = .Key,
				key  = k,
			}
			return text_input_handle(ctx, cb.input, &ev)
		}
		return false
	case:
		return false
	}
	return true
}

// Mouse on the closed combo box: the field (editable) or the button.
combo_box_handle_mouse :: proc(
	ctx: ^Context,
	cb: ^Combo_Box,
	m: ^Mouse_Event,
) -> bool {
	if m.button != 0 {
		return false
	}
	cb_sync(cb)
	in_field := cb.editable && m.x < field_right(cb)
	#partial switch m.kind {
	case .Press:
		if in_field {
			cb.drag_field = true
			return text_input_handle_mouse(ctx, cb.input, m)
		}
		if cb.open {
			combo_box_close(cb)
		} else {
			combo_box_open(cb)
		}
		return true
	case .Drag:
		if cb.drag_field {
			return text_input_handle_mouse(ctx, cb.input, m)
		}
	case .Release:
		if cb.drag_field {
			cb.drag_field = false
			return text_input_handle_mouse(ctx, cb.input, m)
		}
		return true
	case .Move, .Wheel_Up, .Wheel_Down:
	}
	return false
}

// The drop-down list rectangle: below the field, or above it when there is
// no room, and kept inside `bounds`.
combo_box_popup_rect :: proc(cb: ^Combo_Box, bounds: Rect) -> Rect {
	rows := popup_rows(cb)
	w := min(cb.rect.w, bounds.w)
	x := clamp(cb.rect.x, bounds.x, rect_right(bounds) - w)
	y := cb.rect.y + 1
	if y + rows > rect_bottom(bounds) && cb.rect.y - rows >= bounds.y {
		y = cb.rect.y - rows
	}
	return {x, y, w, rows}
}

// Mouse while the drop-down list is shown. Every mouse event goes here, so a
// press outside the list closes it (and is swallowed).
combo_box_popup_mouse :: proc(
	ctx: ^Context,
	cb: ^Combo_Box,
	m: ^Mouse_Event,
	bounds: Rect,
) {
	cb_sync(cb)
	cb_fix_popup(cb)
	pr := combo_box_popup_rect(cb, bounds)
	n := list_model_len(cb.model)
	rows := pr.h
	bar := n > rows
	inside := rect_contains(pr, m.x, m.y)
	#partial switch m.kind {
	case .Wheel_Up:
		cb.top = max(0, cb.top - 3)
	case .Wheel_Down:
		cb.top = max(0, min(cb.top + 3, n - rows))
	case .Press:
		if m.button != 0 {
			combo_box_close(cb)
			return
		}
		if !inside {
			combo_box_close(cb)
			return
		}
		if bar && m.x == rect_right(pr) - 1 {
			cb.drag_bar = true
			cb.top = vscroll_click(pr.y, rows, m.y, n, rows, cb.top, false)
			return
		}
		if i := cb.top + (m.y - pr.y); i < n {
			cb_commit(ctx, cb, i)
		}
	case .Drag:
		if cb.drag_bar {
			cb.top = vscroll_click(pr.y, rows, m.y, n, rows, cb.top, true)
		} else if inside {
			cb.hover = cb.top + (m.y - pr.y)
		}
	case .Release:
		cb.drag_bar = false
	case .Move:
	}
	cb_fix_popup(cb)
}

combo_box_measure :: proc(cb: ^Combo_Box) -> Size {
	return {cb.pref_width, 1}
}

combo_box_draw :: proc(c: ^Canvas, ctx: ^Context, cb: ^Combo_Box) {
	cb_sync(cb)
	t := &ctx.theme
	r := cb.rect
	focused := ctx_is_focused(ctx, cb)
	base := cb.disabled ? t.disabled : focused ? t.input_focus : t.input
	btn :=
		cb.disabled ? t.button_disabled : focused ? t.button_focus : t.button
	fw := max(0, r.w - COMBO_BUTTON_W)
	canvas_fill(c, {r.x, r.y, fw, 1}, ' ', base)
	if cb.editable {
		// The text field draws itself; let it see focus only when we do.
		saved := ctx.focused
		if focused {
			ctx.focused = cb.input
		}
		text_input_draw(c, ctx, cb.input)
		ctx.focused = saved
	} else {
		canvas_push_clip(c, {r.x, r.y, fw, 1})
		canvas_text(c, r.x + 1, r.y, list_model_current(cb.model), base)
		canvas_pop_clip(c)
	}
	canvas_fill(c, {r.x + fw, r.y, min(COMBO_BUTTON_W, r.w), 1}, ' ', btn)
	if r.w >= COMBO_BUTTON_W {
		canvas_put(c, r.x + fw + 1, r.y, ctx.theme.glyphs.scroll_down, btn)
	}
}

// The drop-down list, drawn over everything else by the desktop.
combo_box_draw_popup :: proc(
	c: ^Canvas,
	ctx: ^Context,
	cb: ^Combo_Box,
	bounds: Rect,
) {
	cb_sync(cb)
	cb_fix_popup(cb)
	t := &ctx.theme
	pr := combo_box_popup_rect(cb, bounds)
	n := list_model_len(cb.model)
	bar := n > pr.h
	w := pr.w - (bar ? 1 : 0)
	for row in 0 ..< pr.h {
		i := cb.top + row
		y := pr.y + row
		st := t.list_item
		if i < n && i == cb.hover {
			st = t.list_focused
		}
		canvas_fill(c, {pr.x, y, w, 1}, ' ', st)
		if i < n {
			canvas_push_clip(c, {pr.x, y, w, 1})
			canvas_text(c, pr.x + 1, y, cb.model.items[i], st)
			canvas_pop_clip(c)
		}
	}
	if bar {
		draw_vscroll(c, ctx, rect_right(pr) - 1, pr.y, pr.h, cb.top, n, pr.h)
	}
}

// The open combo box inside the current scope (top modal or the root), or
// nil. Found by walking the live tree each time, so it never goes stale.
combo_box_find_open :: proc(w: ^Widget) -> ^Combo_Box {
	if w == nil || w.hidden {
		return nil
	}
	if v, ok := w.variant.(^Combo_Box); ok {
		return v.open ? v : nil
	}
	for k in widget_children(w) {
		if found := combo_box_find_open(k); found != nil {
			return found
		}
	}
	return nil
}
