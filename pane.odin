package ovisiotui

// Panes (framed containers), dialogs and split containers.

// A framed container with a title and a single child.
Pane :: struct {
	using widget: Widget,
	title:        string, // owned
	child:        ^Widget,
	pad_x, pad_y: int,
}

new_pane :: proc(
	title: string,
	child: ^Widget = nil,
	allocator := context.allocator,
	loc := #caller_location,
) -> ^Pane {
	p := new_widget(Pane, allocator, loc)
	pane_init(p, title, child)
	p.weight_x, p.weight_y = 1, 1
	return p
}

@(private = "file")
pane_init :: proc(p: ^Pane, title: string, child: ^Widget) {
	p.title = clone(title, p.allocator)
	p.pad_x = 1
	if child != nil {
		pane_set_child(p, child)
	}
}

// Replace the child; the pane owns it and destroys the previous one.
pane_set_child :: proc(p: ^Pane, w: ^Widget) {
	if p.child != nil && p.child != w {
		widget_destroy(p.child)
	}
	p.child = w
	if w != nil {
		w.parent = p
	}
}

// Detach and return the child without destroying it; the caller owns it.
pane_take_child :: proc(p: ^Pane) -> ^Widget {
	w := p.child
	p.child = nil
	return w
}

pane_set_title :: proc(p: ^Pane, title: string, loc := #caller_location) {
	t := clone(title, p.allocator, loc)
	delete(p.title, p.allocator)
	p.title = t
}

pane_measure :: proc(ctx: ^Context, p: ^Pane) -> Size {
	s := p.child != nil ? widget_measure(ctx, p.child) : Size{}
	return {
		max(s.w + 2 + 2 * p.pad_x, text_width(p.title) + 8),
		s.h + 2 + 2 * p.pad_y,
	}
}

pane_arrange :: proc(ctx: ^Context, p: ^Pane) {
	if p.child != nil {
		x, y := 1 + p.pad_x, 1 + p.pad_y
		widget_arrange(ctx, p.child, rect_inset(p.rect, x, y, x, y))
	}
}

// A pane is active while it contains the focus; dialogs always are.
pane_is_active :: proc(ctx: ^Context, p: ^Pane) -> bool {
	if _, is_dialog := p.variant.(^Dialog); is_dialog {
		return true
	}
	return ctx.focused != nil && widget_is_ancestor_of(p, ctx.focused)
}

@(private = "file")
draw_frame_and_title :: proc(c: ^Canvas, ctx: ^Context, p: ^Pane) {
	t := &ctx.theme
	active := pane_is_active(ctx, p)
	canvas_fill(c, p.rect, ' ', t.window)
	fs := active && t.double_frame_active ? t.glyphs.double : t.glyphs.single
	draw_frame(c, p.rect, fs, active ? t.frame_active : t.frame)
	if len(p.title) > 0 && p.rect.w > 6 {
		tw := text_width(p.title) + 2
		x := p.rect.x + max(1, (p.rect.w - tw) / 2)
		st := active ? t.title : t.frame
		canvas_push_clip(c, {p.rect.x + 1, p.rect.y, p.rect.w - 2, 1})
		x += canvas_text(c, x, p.rect.y, " ", st)
		x += canvas_text(c, x, p.rect.y, p.title, st)
		canvas_text(c, x, p.rect.y, " ", st)
		canvas_pop_clip(c)
	}
}

pane_draw :: proc(c: ^Canvas, ctx: ^Context, p: ^Pane) {
	draw_frame_and_title(c, ctx, p)
	canvas_push_clip(c, rect_inset(p.rect, 1))
	draw_children(c, ctx, p)
	canvas_pop_clip(c)
}

// ------------------------------------------------------------ dialog --

// A modal dialog: content, a row of buttons, default/cancel handling and a
// shadow. Show it with `app_run_modal` or `app_show` (dialogs stack); the
// caller owns it.
Dialog :: struct {
	using pane:     Pane,
	default_button: ^Button,
	esc_cancels:    bool,
	// Set when the dialog has been closed; `result` holds the id of the
	// button (or ID_CANCEL).
	done:           bool,
	result:         int,
	layout:         ^Box,
	button_row:     ^Box,
}

new_dialog :: proc(
	title: string,
	content: ^Widget = nil,
	allocator := context.allocator,
	loc := #caller_location,
) -> ^Dialog {
	d := new_widget(Dialog, allocator, loc)
	pane_init(d, title, nil)
	d.pad_x, d.pad_y = 2, 1
	d.esc_cancels = true
	d.layout = vbox(1, allocator)
	d.button_row = hbox(2, allocator)
	d.button_row.main_align = .Center
	if content != nil {
		box_add(d.layout, content, 1)
	}
	box_add(d.layout, d.button_row)
	pane_set_child(d, d.layout)
	return d
}

// Set (or replace) the content above the buttons; destroys the old one.
dialog_set_content :: proc(d: ^Dialog, w: ^Widget) {
	for k in d.layout.kids {
		if k != d.button_row && k != w {
			widget_destroy(k)
		}
	}
	clear(&d.layout.kids)
	append(&d.layout.kids, w, d.button_row)
	w.parent = d.layout
	w.weight_y = max(w.weight_y, 0)
}

// Add a button that (if `closes`) closes the dialog with its id. The first
// one added is the default unless another asks to be.
dialog_add_button :: proc(
	d: ^Dialog,
	label: string,
	id: int,
	make_default := false,
	closes := true,
) -> ^Button {
	b := new_button(label, id, closes, d.allocator)
	box_add(d.button_row, b)
	if make_default || d.default_button == nil {
		dialog_set_default(d, b)
	}
	return b
}

dialog_set_default :: proc(d: ^Dialog, b: ^Button) {
	if d.default_button != nil {
		d.default_button.is_default = false
	}
	d.default_button = b
	b.is_default = true
}

dialog_draw :: proc(c: ^Canvas, ctx: ^Context, d: ^Dialog) {
	t := &ctx.theme
	if t.shadows {
		r := d.rect
		canvas_restyle(c, {rect_right(r), r.y + 1, 2, r.h}, t.shadow)
		canvas_restyle(c, {r.x + 2, rect_bottom(r), r.w, 1}, t.shadow)
	}
	pane_draw(c, ctx, d)
}

// ------------------------------------------------------------- split --

// Two children side by side (or stacked) with a seam that can be dragged
// with the mouse; used to tile panes. Owns both children.
Split :: struct {
	using widget: Widget,
	kids:         [2]^Widget,
	side_by_side: bool,
	ratio:        f64,
}

new_split :: proc(
	side_by_side: bool,
	a, b: ^Widget,
	ratio := 0.5,
	allocator := context.allocator,
	loc := #caller_location,
) -> ^Split {
	s := new_widget(Split, allocator, loc)
	s.side_by_side = side_by_side
	s.kids = {a, b}
	s.ratio = ratio
	a.parent = s
	b.parent = s
	s.weight_x, s.weight_y = 1, 1
	return s
}

// Detach and return both children without destroying them; the split is
// left empty and should be destroyed.
split_take_children :: proc(s: ^Split) -> [2]^Widget {
	kids := s.kids
	s.kids = {}
	return kids
}

split_arrange :: proc(ctx: ^Context, s: ^Split) {
	r := s.rect
	total := s.side_by_side ? r.w : r.h
	edge := min(3, total)
	first := max(edge, min(total - edge, int(f64(total) * s.ratio + 0.5)))
	a, b := s.kids[0], s.kids[1]
	if s.side_by_side {
		widget_arrange(ctx, a, {r.x, r.y, first, r.h})
		widget_arrange(ctx, b, {r.x + first, r.y, r.w - first, r.h})
	} else {
		widget_arrange(ctx, a, {r.x, r.y, r.w, first})
		widget_arrange(ctx, b, {r.x, r.y + first, r.w, r.h - first})
	}
}

// The two border cells at the seam belong to the splitter so it can be
// dragged.
split_on_seam :: proc(s: ^Split, p: Point) -> bool {
	a, b := s.kids[0].rect, s.kids[1].rect
	if s.side_by_side {
		return p.x == rect_right(a) - 1 || p.x == b.x
	}
	return p.y == rect_bottom(a) - 1 || p.y == b.y
}

split_handle_mouse :: proc(s: ^Split, m: ^Mouse_Event) -> bool {
	if m.button != 0 || (m.kind != .Press && m.kind != .Drag) {
		return m.kind == .Release
	}
	if s.side_by_side {
		s.ratio = f64(m.x - s.rect.x) / f64(max(1, s.rect.w))
	} else {
		s.ratio = f64(m.y - s.rect.y) / f64(max(1, s.rect.h))
	}
	s.ratio = clamp(s.ratio, 0.1, 0.9)
	return true
}
