package ovisiotui

// Label, Separator, Button, Checkbox, Radio_Group, Progress_Bar.

import "core:fmt"
import "core:strings"

// -------------------------------------------------------------- label --

// Static or model-bound text, with an optional hotkey that focuses
// `target`. Multi-line text is split at '\n'.
Label :: struct {
	using widget: Widget,
	text:         string, // owned; ignored when `model` is set
	model:        ^Text_Model,
	target:       ^Widget, // focused by the hotkey; not owned
	plain:        bool, // draw text verbatim without ~hotkey~ markup
	has_style:    bool,
	style:        Style,
}

new_label_text :: proc(
	text: string,
	target: ^Widget = nil,
	allocator := context.allocator,
	loc := #caller_location,
) -> ^Label {
	l := new_widget(Label, allocator, loc)
	l.text = clone(text, allocator, loc)
	l.target = target
	l.stretch = false
	return l
}

new_label_model :: proc(
	m: ^Text_Model,
	allocator := context.allocator,
	loc := #caller_location,
) -> ^Label {
	l := new_widget(Label, allocator, loc)
	l.model = m
	l.stretch = false
	return l
}

new_label :: proc {
	new_label_text,
	new_label_model,
}

label_set_text :: proc(l: ^Label, text: string, loc := #caller_location) {
	t := clone(text, l.allocator, loc)
	delete(l.text, l.allocator)
	l.text = t
}

// The text shown: the model's when bound, otherwise `text`.
label_text :: proc(l: ^Label) -> string {
	return l.model != nil ? l.model.text : l.text
}

label_measure :: proc(_: ^Context, l: ^Label) -> Size {
	w, h := 0, 0
	s := label_text(l)
	for line in strings.split_lines_iterator(&s) {
		lw := l.plain ? text_width(line) : parse_markup(line).width
		w = max(w, lw)
		h += 1
	}
	return {w, max(1, h)}
}

label_draw :: proc(c: ^Canvas, ctx: ^Context, l: ^Label) {
	st := l.has_style ? l.style : ctx.theme.window
	if l.disabled {
		st = ctx.theme.disabled
	}
	hot := l.target != nil ? ctx.theme.hotkey : st
	y := l.rect.y
	canvas_push_clip(c, l.rect)
	if l.has_style {
		canvas_fill(c, l.rect, ' ', st)
	}
	s := label_text(l)
	for line in strings.split_lines_iterator(&s) {
		if l.plain {
			canvas_text(c, l.rect.x, y, line, st)
		} else {
			draw_markup(c, l.rect.x, y, parse_markup(line), st, hot)
		}
		y += 1
	}
	canvas_pop_clip(c)
}

// ---------------------------------------------------------- separator --

// Horizontal line.
Separator :: struct {
	using widget: Widget,
}

new_separator :: proc(
	allocator := context.allocator,
	loc := #caller_location,
) -> ^Separator {
	return new_widget(Separator, allocator, loc)
}

separator_draw :: proc(c: ^Canvas, ctx: ^Context, s: ^Separator) {
	for x in s.rect.x ..< rect_right(s.rect) {
		canvas_put(c, x, s.rect.y, ctx.theme.glyphs.single.h, ctx.theme.frame)
	}
}

// ------------------------------------------------------------- button --

Button :: struct {
	using widget: Widget,
	label:        string, // owned, `~h~otkey` markup
	is_default:   bool,
	// If true, activating the button closes the enclosing dialog with
	// result `id`.
	closes:       bool,
	// Optional model counting activations; not owned.
	action:       ^Action_Model,
	pressed:      bool,
}

new_button :: proc(
	text: string,
	id := 0,
	closes := false,
	allocator := context.allocator,
	loc := #caller_location,
) -> ^Button {
	b := new_widget(Button, allocator, loc)
	b.label = clone(text, allocator, loc)
	b.id = id
	b.closes = closes
	b.stretch = false
	return b
}

button_measure :: proc(b: ^Button) -> Size {
	return {max(10, parse_markup(b.label).width + 4) + 1, 2}
}

// Fire the button: trigger the action model, post `Activated`, and close
// the dialog if `closes`.
button_activate :: proc(ctx: ^Context, b: ^Button) {
	if b.action != nil {
		action_model_trigger(b.action)
	}
	ctx_activate(ctx, b.id)
	if b.closes {
		ctx_close_dialog(ctx, b.id)
	}
}

button_handle :: proc(ctx: ^Context, b: ^Button, e: ^Event) -> bool {
	k := e.key
	if e.kind != .Key || k.mods & {.Alt, .Ctrl} != {} {
		return false
	}
	if k.key == .Enter || (k.key == .Character && k.ch == ' ') {
		button_activate(ctx, b)
		return true
	}
	return false
}

@(private = "file")
button_face :: proc(b: ^Button) -> Rect {
	return {b.rect.x, b.rect.y, max(1, b.rect.w - 1), 1}
}

button_handle_mouse :: proc(
	ctx: ^Context,
	b: ^Button,
	m: ^Mouse_Event,
) -> bool {
	if m.button != 0 {
		return false
	}
	switch m.kind {
	case .Press:
		b.pressed = true
		return true
	case .Drag:
		b.pressed = rect_contains(button_face(b), m.x, m.y)
		return true
	case .Release:
		fire := b.pressed && rect_contains(button_face(b), m.x, m.y)
		b.pressed = false
		if fire {
			button_activate(ctx, b)
		}
		return true
	case .Move, .Wheel_Up, .Wheel_Down:
	}
	return false
}

button_draw :: proc(c: ^Canvas, ctx: ^Context, b: ^Button) {
	t := &ctx.theme
	focused := ctx_is_focused(ctx, b)
	st: Style
	switch {
	case b.disabled:
		st = t.button_disabled
	case focused:
		st = t.button_focus
	case b.is_default:
		st = t.button_default
	case:
		st = t.button
	}
	hot := focused || b.disabled ? st : t.button_hotkey
	r := b.rect
	fw := max(1, r.w - 1)
	off := b.pressed ? 1 : 0
	fr := Rect{r.x + off, r.y, fw, 1}
	if b.pressed {
		canvas_fill(c, {r.x, r.y, r.w, 2}, ' ', t.window)
	}
	canvas_fill(c, fr, ' ', st)
	mk := parse_markup(b.label)
	draw_markup(c, fr.x + max(0, (fw - mk.width) / 2), fr.y, mk, st, hot)
	if t.glyphs.button_shadow_right == ' ' {
		canvas_put(c, fr.x, fr.y, '[', st)
		canvas_put(c, rect_right(fr) - 1, fr.y, ']', st)
	} else if !b.pressed {
		g := &t.glyphs
		canvas_put(c, r.x + fw, r.y, g.button_shadow_right, t.button_shadow)
		for i in 1 ..= fw {
			canvas_put(
				c,
				r.x + i,
				r.y + 1,
				g.button_shadow_bottom,
				t.button_shadow,
			)
		}
	}
}

// ----------------------------------------------------------- checkbox --

Checkbox :: struct {
	using widget: Widget,
	label:        string, // owned, `~h~otkey` markup
	model:        ^Bool_Model, // not owned unless it is &own_model
	own_model:    Bool_Model,
}

// A check box bound to `m` (or to an internal model when nil).
new_checkbox :: proc(
	text: string,
	m: ^Bool_Model = nil,
	allocator := context.allocator,
	loc := #caller_location,
) -> ^Checkbox {
	cb := new_widget(Checkbox, allocator, loc)
	cb.label = clone(text, allocator, loc)
	bool_model_init(&cb.own_model)
	cb.model = m != nil ? m : &cb.own_model
	cb.stretch = false
	return cb
}

checkbox_measure :: proc(cb: ^Checkbox) -> Size {
	return {4 + parse_markup(cb.label).width, 1}
}

checkbox_handle :: proc(_: ^Context, cb: ^Checkbox, e: ^Event) -> bool {
	k := e.key
	if e.kind == .Key &&
	   k.key == .Character &&
	   k.ch == ' ' &&
	   k.mods & {.Ctrl, .Alt} == {} {
		bool_model_toggle(cb.model)
		return true
	}
	return false
}

checkbox_handle_mouse :: proc(
	_: ^Context,
	cb: ^Checkbox,
	m: ^Mouse_Event,
) -> bool {
	if m.kind == .Press && m.button == 0 {
		bool_model_toggle(cb.model)
		return true
	}
	return m.kind == .Release
}

checkbox_draw :: proc(c: ^Canvas, ctx: ^Context, cb: ^Checkbox) {
	t := &ctx.theme
	focused := ctx_is_focused(ctx, cb)
	st := cb.disabled ? t.check_disabled : focused ? t.check_focus : t.check
	r := cb.rect
	bg := cb.disabled ? t.check_disabled : t.check
	canvas_fill(c, {r.x, r.y, r.w, 1}, ' ', bg)
	box := cb.model.value ? t.glyphs.check_on : t.glyphs.check_off
	canvas_text(c, r.x, r.y, box, st)
	hot := focused || cb.disabled ? st : t.check_hotkey
	draw_markup(c, r.x + 4, r.y, parse_markup(cb.label), st, hot)
}

// -------------------------------------------------------- radio group --

// Vertical group of mutually exclusive choices bound to a Choice_Model.
Radio_Group :: struct {
	using widget: Widget,
	items:        []string, // owned, `~h~otkey` markup
	model:        ^Choice_Model, // not owned unless it is &own_model
	own_model:    Choice_Model,
}

new_radio_group :: proc(
	labels: []string,
	m: ^Choice_Model = nil,
	allocator := context.allocator,
	loc := #caller_location,
) -> ^Radio_Group {
	rg := new_widget(Radio_Group, allocator, loc)
	rg.items = make([]string, len(labels), allocator, loc)
	for l, i in labels {
		rg.items[i] = clone(l, allocator, loc)
	}
	choice_model_init(&rg.own_model)
	rg.model = m != nil ? m : &rg.own_model
	rg.stretch = false
	return rg
}

// Index of the item whose hotkey is `lc`, or -1.
radio_group_hot_index :: proc(rg: ^Radio_Group, lc: rune) -> int {
	for it, i in rg.items {
		if parse_markup(it).hot == lc {
			return i
		}
	}
	return -1
}

radio_group_measure :: proc(rg: ^Radio_Group) -> Size {
	w := 0
	for it in rg.items {
		w = max(w, parse_markup(it).width)
	}
	return {4 + w, len(rg.items)}
}

radio_group_handle :: proc(_: ^Context, rg: ^Radio_Group, e: ^Event) -> bool {
	if e.kind != .Key || e.key.mods & {.Alt, .Ctrl} != {} {
		return false
	}
	n := len(rg.items)
	sel := rg.model.selected
	#partial switch e.key.key {
	case .Up:
		if sel > 0 {
			choice_model_set(rg.model, sel - 1)
			return true
		}
	case .Down:
		if sel < n - 1 {
			choice_model_set(rg.model, sel + 1)
			return true
		}
	case .Home:
		choice_model_set(rg.model, 0)
		return true
	case .End:
		choice_model_set(rg.model, n - 1)
		return true
	}
	return false
}

radio_group_handle_mouse :: proc(
	_: ^Context,
	rg: ^Radio_Group,
	m: ^Mouse_Event,
) -> bool {
	if m.kind == .Press && m.button == 0 {
		if i := m.y - rg.rect.y; i >= 0 && i < len(rg.items) {
			choice_model_set(rg.model, i)
		}
		return true
	}
	return m.kind == .Release
}

radio_group_draw :: proc(c: ^Canvas, ctx: ^Context, rg: ^Radio_Group) {
	t := &ctx.theme
	r := rg.rect
	for it, i in rg.items {
		y := r.y + i
		sel := rg.model.selected == i
		hi := sel && ctx_is_focused(ctx, rg)
		st := rg.disabled ? t.check_disabled : hi ? t.check_focus : t.check
		bg := rg.disabled ? t.check_disabled : t.check
		canvas_fill(c, {r.x, y, r.w, 1}, ' ', bg)
		mark := sel ? t.glyphs.radio_on : t.glyphs.radio_off
		canvas_text(c, r.x, y, mark, st)
		hot := hi || rg.disabled ? st : t.check_hotkey
		draw_markup(c, r.x + 4, y, parse_markup(it), st, hot)
	}
}

// ------------------------------------------------------- progress bar --

// Horizontal progress bar bound to a Progress_Model. Shows the model's
// label, or the percentage when the label is empty and `show_percent`.
Progress_Bar :: struct {
	using widget: Widget,
	model:        ^Progress_Model, // not owned unless it is &own_model
	own_model:    Progress_Model,
	show_percent: bool,
	pref_width:   int,
}

new_progress_bar :: proc(
	m: ^Progress_Model = nil,
	allocator := context.allocator,
	loc := #caller_location,
) -> ^Progress_Bar {
	pb := new_widget(Progress_Bar, allocator, loc)
	progress_model_init(&pb.own_model, allocator)
	pb.model = m != nil ? m : &pb.own_model
	pb.show_percent = true
	pb.pref_width = 30
	pb.weight_x = 1
	return pb
}

progress_bar_draw :: proc(c: ^Canvas, ctx: ^Context, pb: ^Progress_Bar) {
	t := &ctx.theme
	r := pb.rect
	value := pb.model.value
	filled := int(value * f64(r.w) + 0.5)
	txt := pb.model.label
	if len(txt) == 0 && pb.show_percent {
		txt = fmt.tprintf("%d%%", int(value * 100 + 0.5))
	}
	for i in 0 ..< r.w {
		done := i < filled
		g := done ? t.glyphs.progress_full : t.glyphs.progress_empty
		canvas_put(c, r.x + i, r.y, g, done ? t.progress_done : t.progress)
	}
	// Overlay the text, inverted where it is over the filled part.
	fill_style := Style{t.progress.bg, t.progress_done.fg, {.Bold, .Reverse}}
	empty_style := t.progress
	empty_style.attrs += {.Bold}
	cx := r.x + (r.w - text_width(txt)) / 2
	for ch in txt {
		canvas_put(
			c,
			cx,
			r.y,
			ch,
			cx - r.x < filled ? fill_style : empty_style,
		)
		cx += 1
	}
}
