package ovisiotui

// Widget base, UI context, hotkey markup and the per-variant dispatch.
//
// Widgets use the "base struct + variant union" pattern: every concrete
// widget embeds `using widget: Widget` as its first field (so `^Button`
// converts to `^Widget`), and `Widget.variant` points back at the concrete
// type. The `widget_*` procedures switch on the variant.
//
// Ownership: a container owns its children; `widget_destroy` frees a widget,
// its children and the strings it copied. Models and `Label.target` are
// references and are never freed by widgets.

import "base:runtime"
import "core:mem"
import "core:slice"
import "core:strings"
import "core:unicode"
import "core:unicode/utf8"

// Conventional dialog result / button ids. Use values >= 100 for application
// ids.
ID_NONE :: 0
ID_OK :: 1
ID_CANCEL :: 2
ID_YES :: 3
ID_NO :: 4
ID_CLOSE :: 5

// Shared state handed to widgets while drawing and handling input.
Context :: struct {
	theme:           Theme,
	queue:           ^Event_Queue,
	focused:         ^Widget,
	// Terminal cursor request made while drawing (focused text widgets).
	cursor_visible:  bool,
	cursor:          Point,
	// Set when a widget asks for the modal dialog to close.
	close_requested: bool,
	close_result:    int,
	// Shared clipboard for text widgets (owned, see ctx_set_clipboard).
	clipboard:       string,
	allocator:       runtime.Allocator,
}

ctx_focus :: proc(ctx: ^Context, w: ^Widget) {
	ctx.focused = w
}

ctx_is_focused :: proc(ctx: ^Context, w: ^Widget) -> bool {
	return ctx.focused == w
}

// Post an `Activated` event (pulled by the application).
ctx_activate :: proc(ctx: ^Context, id: int) {
	queue_post(ctx.queue, event_of(.Activated, id))
}

ctx_close_dialog :: proc(ctx: ^Context, result: int) {
	ctx.close_requested = true
	ctx.close_result = result
}

ctx_show_cursor :: proc(ctx: ^Context, x, y: int) {
	ctx.cursor_visible = true
	ctx.cursor = {x, y}
}

ctx_set_clipboard :: proc(ctx: ^Context, s: string) {
	c := clone(s, ctx.allocator)
	delete(ctx.clipboard, ctx.allocator)
	ctx.clipboard = c
}

// ------------------------------------------------------------- markup --

// `"~O~K"` style text with a highlighted hotkey letter (`~~` escapes a
// literal `~` outside a hotkey span). `text` is the raw markup (tildes
// included); nothing is allocated.
Markup :: struct {
	text:    string,
	hot:     rune, // lower-cased hotkey character, 0 if none
	hot_col: int, // display column of the hotkey, -1 if none
	width:   int, // display width without the tildes
}

parse_markup :: proc(s: string) -> Markup {
	m := Markup {
		text    = s,
		hot_col = -1,
	}
	in_hot := false
	for i := 0; i < len(s); {
		if s[i] == '~' {
			if !in_hot && i + 1 < len(s) && s[i + 1] == '~' {
				m.width += 1
				i += 2
				continue
			}
			in_hot = !in_hot
			i += 1
			continue
		}
		c, size := utf8.decode_rune_in_string(s[i:])
		if in_hot && m.hot == 0 {
			m.hot = unicode.to_lower(c)
			m.hot_col = m.width
		}
		m.width += char_width(c)
		i += size
	}
	return m
}

// The markup text without hotkey tildes (unescaping `~~` to `~`), allocated
// with `allocator`.
markup_plain :: proc(
	m: Markup,
	allocator := context.temp_allocator,
) -> string {
	b := strings.builder_make(0, len(m.text), allocator)
	in_hot := false
	s := m.text
	for i := 0; i < len(s); {
		if s[i] == '~' {
			if !in_hot && i + 1 < len(s) && s[i + 1] == '~' {
				strings.write_byte(&b, '~')
				i += 2
				continue
			}
			in_hot = !in_hot
			i += 1
			continue
		}
		c, size := utf8.decode_rune_in_string(s[i:])
		strings.write_rune(&b, c)
		i += size
	}
	return strings.to_string(b)
}

// Draw markup text; returns the width drawn.
draw_markup :: proc(
	c: ^Canvas,
	x, y: int,
	m: Markup,
	normal, hot: Style,
) -> int {
	cx := x
	in_hot := false
	s := m.text
	for i := 0; i < len(s); {
		if s[i] == '~' {
			if !in_hot && i + 1 < len(s) && s[i + 1] == '~' {
				canvas_put(c, cx, y, '~', normal)
				cx += 1
				i += 2
				continue
			}
			in_hot = !in_hot
			i += 1
			continue
		}
		ch, size := utf8.decode_rune_in_string(s[i:])
		w := char_width(ch)
		canvas_put(c, cx, y, ch, cx - x == m.hot_col ? hot : normal)
		if w == 2 {
			canvas_put(c, cx + 1, y, 0, normal)
		}
		cx += w
		i += size
	}
	return cx - x
}

// Draw a rectangular frame with the given glyph set.
draw_frame :: proc(c: ^Canvas, r: Rect, fs: Frame_Set, st: Style) {
	if r.w < 2 || r.h < 2 {
		return
	}
	right, bottom := rect_right(r) - 1, rect_bottom(r) - 1
	canvas_put(c, r.x, r.y, fs.tl, st)
	canvas_put(c, right, r.y, fs.tr, st)
	canvas_put(c, r.x, bottom, fs.bl, st)
	canvas_put(c, right, bottom, fs.br, st)
	for x in r.x + 1 ..< right {
		canvas_put(c, x, r.y, fs.h, st)
		canvas_put(c, x, bottom, fs.h, st)
	}
	for y in r.y + 1 ..< bottom {
		canvas_put(c, r.x, y, fs.v, st)
		canvas_put(c, right, y, fs.v, st)
	}
}

// ------------------------------------------------------------- widget --

Widget :: struct {
	parent:             ^Widget,
	rect:               Rect, // absolute screen rectangle, set by arrange
	hidden:             bool,
	disabled:           bool,
	// Share of extra space along each axis (0 = keep the preferred size).
	weight_x, weight_y: int,
	stretch:            bool, // fill the cross axis of the parent box
	id:                 int, // reported in `Activated` events
	allocator:          runtime.Allocator,
	variant:            Widget_Variant,
}

Widget_Variant :: union {
	^Label,
	^Separator,
	^Button,
	^Checkbox,
	^Radio_Group,
	^Progress_Bar,
	^Text_Input,
	^List_Box,
	^Combo_Box,
	^Text_Area,
	^Box,
	^Grid,
	^Spacer,
	^Pane,
	^Dialog,
	^Split,
	^Desktop,
	^Menu_Bar,
	^Status_Bar,
}

// Allocate a concrete widget and link its variant (like core:odin/ast).
new_widget :: proc(
	$T: typeid,
	allocator := context.allocator,
	loc := #caller_location,
) -> ^T {
	w := new(T, allocator, loc)
	w.variant = w
	w.allocator = allocator
	w.stretch = true
	return w
}

widget_visible :: proc(w: ^Widget) -> bool {
	return !w.hidden
}

widget_enabled :: proc(w: ^Widget) -> bool {
	return !w.disabled
}

// Free a widget, its children and the data it owns.
widget_destroy :: proc(w: ^Widget) {
	if w == nil {
		return
	}
	if d, ok := w.variant.(^Desktop); ok {
		// Shown dialogs belong to whoever showed them: forget them, do not
		// destroy them. Must run before the children are visited.
		d.modals = {}
		d.modal_count = 0
	}
	for k in widget_children(w) {
		widget_destroy(k)
	}
	a := w.allocator
	switch v in w.variant {
	case ^Label:
		delete(v.text, a)
	case ^Button:
		delete(v.label, a)
	case ^Checkbox:
		delete(v.label, a)
	case ^Radio_Group:
		for it in v.items {
			delete(it, a)
		}
		delete(v.items)
	case ^Text_Input:
		if v.password {
			if len(v.buf) > 0 {
				mem.zero_explicit(raw_data(v.buf), len(v.buf) * size_of(rune))
			}
			text_model_wipe(&v.own_model)
		}
		delete(v.buf)
		text_model_destroy(&v.own_model)
	case ^Text_Area:
		text_area_free_lines(v)
		text_model_destroy(&v.own_model)
	case ^List_Box:
		list_model_destroy(&v.own_model)
	case ^Combo_Box:
		combo_box_destroy(v)
	case ^Progress_Bar:
		progress_model_destroy(&v.own_model)
	case ^Box:
		delete(v.kids)
	case ^Grid:
		delete(v.kids)
	case ^Pane:
		delete(v.title, a)
	case ^Dialog:
		delete(v.title, a)
	case ^Menu_Bar:
		menus_destroy(v.menus, a)
	case ^Status_Bar:
		for it in v.items {
			delete(it.text, a)
		}
		delete(v.items, a)
	case ^Desktop, ^Split, ^Spacer, ^Separator:
	}
	// `using widget` is the first field: `w` is the allocation itself.
	free(w, a)
}

// Direct children in drawing order.
widget_children :: proc(w: ^Widget) -> []^Widget {
	#partial switch v in w.variant {
	case ^Box:
		return v.kids[:]
	case ^Grid:
		return v.kids[:]
	case ^Pane:
		return v.child != nil ? slice.from_ptr(&v.child, 1) : nil
	case ^Dialog:
		return v.child != nil ? slice.from_ptr(&v.child, 1) : nil
	case ^Split:
		return v.kids[:]
	case ^Desktop:
		return desktop_children(v)
	}
	return nil
}

// Preferred size.
widget_measure :: proc(ctx: ^Context, w: ^Widget) -> Size {
	switch v in w.variant {
	case ^Label:
		return label_measure(ctx, v)
	case ^Separator:
		return {1, 1}
	case ^Button:
		return button_measure(v)
	case ^Checkbox:
		return checkbox_measure(v)
	case ^Radio_Group:
		return radio_group_measure(v)
	case ^Progress_Bar:
		return {v.pref_width, 1}
	case ^Text_Input:
		return {v.pref_width, 1}
	case ^List_Box:
		return {v.pref_width, v.pref_height}
	case ^Combo_Box:
		return combo_box_measure(v)
	case ^Text_Area:
		return {40, 10}
	case ^Box:
		return box_measure(ctx, v)
	case ^Grid:
		return grid_measure(ctx, v)
	case ^Spacer:
		return {v.w, v.h}
	case ^Pane:
		return pane_measure(ctx, v)
	case ^Dialog:
		return pane_measure(ctx, v)
	case ^Split:
		return {20, 6}
	case ^Desktop:
		return {}
	case ^Menu_Bar:
		return {1, 1}
	case ^Status_Bar:
		return {1, 1}
	}
	return {}
}

// Assign the absolute rectangle and lay out children.
widget_arrange :: proc(ctx: ^Context, w: ^Widget, r: Rect) {
	w.rect = r
	#partial switch v in w.variant {
	case ^Box:
		box_arrange(ctx, v)
	case ^Grid:
		grid_arrange(ctx, v)
	case ^Pane:
		pane_arrange(ctx, v)
	case ^Dialog:
		pane_arrange(ctx, v)
	case ^Split:
		split_arrange(ctx, v)
	case ^Desktop:
		desktop_arrange(ctx, v)
	}
}

widget_draw :: proc(c: ^Canvas, ctx: ^Context, w: ^Widget) {
	switch v in w.variant {
	case ^Label:
		label_draw(c, ctx, v)
	case ^Separator:
		separator_draw(c, ctx, v)
	case ^Button:
		button_draw(c, ctx, v)
	case ^Checkbox:
		checkbox_draw(c, ctx, v)
	case ^Radio_Group:
		radio_group_draw(c, ctx, v)
	case ^Progress_Bar:
		progress_bar_draw(c, ctx, v)
	case ^Text_Input:
		text_input_draw(c, ctx, v)
	case ^List_Box:
		list_box_draw(c, ctx, v)
	case ^Combo_Box:
		combo_box_draw(c, ctx, v)
	case ^Text_Area:
		text_area_draw(c, ctx, v)
	case ^Pane:
		pane_draw(c, ctx, v)
	case ^Dialog:
		dialog_draw(c, ctx, v)
	case ^Desktop:
		desktop_draw(c, ctx, v)
	case ^Menu_Bar:
		menu_bar_draw(c, ctx, v)
	case ^Status_Bar:
		status_bar_draw(c, ctx, v)
	case ^Box, ^Grid, ^Split:
		draw_children(c, ctx, w)
	case ^Spacer:
	}
}

draw_children :: proc(c: ^Canvas, ctx: ^Context, w: ^Widget) {
	for k in widget_children(w) {
		if !k.hidden {
			widget_draw(c, ctx, k)
		}
	}
}

widget_focusable :: proc(w: ^Widget) -> bool {
	#partial switch _ in w.variant {
	case ^Button,
	     ^Checkbox,
	     ^Radio_Group,
	     ^Text_Input,
	     ^List_Box,
	     ^Combo_Box,
	     ^Text_Area:
		return !w.disabled
	}
	return false
}

// Hotkey letter (lower-case) or 0.
widget_hotkey :: proc(w: ^Widget) -> rune {
	#partial switch v in w.variant {
	case ^Label:
		if v.target == nil || v.plain {
			return 0
		}
		return parse_markup(label_text(v)).hot
	case ^Button:
		return parse_markup(v.label).hot
	case ^Checkbox:
		return parse_markup(v.label).hot
	}
	return 0
}

widget_hotkey_matches :: proc(w: ^Widget, lc: rune) -> bool {
	if v, ok := w.variant.(^Radio_Group); ok {
		return radio_group_hot_index(v, lc) >= 0
	}
	hk := widget_hotkey(w)
	return hk != 0 && hk == lc
}

// Called when Alt+hotkey is pressed.
widget_hot_activate :: proc(ctx: ^Context, w: ^Widget, lc: rune) {
	#partial switch v in w.variant {
	case ^Label:
		if v.target != nil {
			ctx_focus(ctx, v.target)
		}
	case ^Button:
		ctx_focus(ctx, v)
		button_activate(ctx, v)
	case ^Checkbox:
		ctx_focus(ctx, v)
		bool_model_toggle(v.model)
	case ^Radio_Group:
		ctx_focus(ctx, v)
		if i := radio_group_hot_index(v, lc); i >= 0 {
			choice_model_set(v.model, i)
		}
	case:
		if widget_focusable(w) {
			ctx_focus(ctx, w)
		}
	}
}

// Key handling while focused. Returns true if consumed.
widget_handle :: proc(ctx: ^Context, w: ^Widget, e: ^Event) -> bool {
	#partial switch v in w.variant {
	case ^Button:
		return button_handle(ctx, v, e)
	case ^Checkbox:
		return checkbox_handle(ctx, v, e)
	case ^Radio_Group:
		return radio_group_handle(ctx, v, e)
	case ^Text_Input:
		return text_input_handle(ctx, v, e)
	case ^List_Box:
		return list_box_handle(ctx, v, e)
	case ^Combo_Box:
		return combo_box_handle(ctx, v, e)
	case ^Text_Area:
		return text_area_handle(ctx, v, e)
	}
	return false
}

// Mouse handling (press on this widget, or any event while captured).
// Returning true for a press captures the mouse until release.
widget_handle_mouse :: proc(
	ctx: ^Context,
	w: ^Widget,
	m: ^Mouse_Event,
) -> bool {
	#partial switch v in w.variant {
	case ^Button:
		return button_handle_mouse(ctx, v, m)
	case ^Checkbox:
		return checkbox_handle_mouse(ctx, v, m)
	case ^Radio_Group:
		return radio_group_handle_mouse(ctx, v, m)
	case ^Text_Input:
		return text_input_handle_mouse(ctx, v, m)
	case ^List_Box:
		return list_box_handle_mouse(ctx, v, m)
	case ^Combo_Box:
		return combo_box_handle_mouse(ctx, v, m)
	case ^Text_Area:
		return text_area_handle_mouse(ctx, v, m)
	case ^Split:
		return split_handle_mouse(v, m)
	case ^Menu_Bar:
		return menu_bar_handle_mouse(ctx, v, m)
	case ^Status_Bar:
		return status_bar_handle_mouse(ctx, v, m)
	}
	return false
}

// Topmost visible widget at `p`, or nil.
widget_hit :: proc(w: ^Widget, p: Point) -> ^Widget {
	if w.hidden || !rect_contains(w.rect, p) {
		return nil
	}
	if v, ok := w.variant.(^Split); ok && split_on_seam(v, p) {
		return w
	}
	kids := widget_children(w)
	#reverse for k in kids {
		if h := widget_hit(k, p); h != nil {
			return h
		}
	}
	return w
}

// Append this widget and all visible, enabled descendants (tree order).
widget_collect :: proc(w: ^Widget, out: ^[dynamic]^Widget) {
	if w.hidden || w.disabled {
		return
	}
	append(out, w)
	for k in widget_children(w) {
		widget_collect(k, out)
	}
}

widget_is_ancestor_of :: proc(w, other: ^Widget) -> bool {
	for p := other; p != nil; p = p.parent {
		if p == w {
			return true
		}
	}
	return false
}
