package ovisiotui

// Desktop: tiled root, menu bar, status bar and at most one modal dialog;
// focus, hotkeys and mouse routing.

import "core:unicode"

Desktop :: struct {
	using widget: Widget,
	// Tiled content: a Pane or a tree of Splits. Owned.
	root:         ^Widget,
	menu:         ^Menu_Bar, // owned
	status:       ^Status_Bar, // owned
	// The current modal dialog, if any. Not owned: whoever shows a dialog
	// destroys it after it closed.
	modal:        ^Dialog,
	captured:     ^Widget,
	prev_focus:   ^Widget,
	kids_buf:     [4]^Widget,
}

new_desktop :: proc(
	allocator := context.allocator,
	loc := #caller_location,
) -> ^Desktop {
	return new_widget(Desktop, allocator, loc)
}

// Replace the tiled root (owned); the previous one is destroyed.
desktop_set_root :: proc(d: ^Desktop, w: ^Widget) {
	if d.root != nil && d.root != w {
		widget_destroy(d.root)
	}
	d.captured = nil
	d.root = w
	if w != nil {
		w.parent = d
	}
}

// Replace the menu bar (owned); the previous one is destroyed.
desktop_set_menu :: proc(d: ^Desktop, m: ^Menu_Bar) {
	if d.menu != nil && d.menu != m {
		widget_destroy(d.menu)
	}
	d.captured = nil
	d.menu = m
	if m != nil {
		m.parent = d
	}
}

// Detach and return the tiled root without destroying it; the caller owns
// it.
desktop_take_root :: proc(d: ^Desktop) -> ^Widget {
	w := d.root
	d.root = nil
	d.captured = nil
	return w
}

// Detach and return the menu bar without destroying it.
desktop_take_menu :: proc(d: ^Desktop) -> ^Menu_Bar {
	m := d.menu
	d.menu = nil
	d.captured = nil
	return m
}

// Detach and return the status bar without destroying it.
desktop_take_status :: proc(d: ^Desktop) -> ^Status_Bar {
	s := d.status
	d.status = nil
	d.captured = nil
	return s
}

// Replace the status bar (owned); the previous one is destroyed.
desktop_set_status :: proc(d: ^Desktop, s: ^Status_Bar) {
	if d.status != nil && d.status != s {
		widget_destroy(d.status)
	}
	d.captured = nil
	d.status = s
	if s != nil {
		s.parent = d
	}
}

desktop_children :: proc(d: ^Desktop) -> []^Widget {
	n := 0
	for w in ([4]^Widget{d.root, d.status, d.menu, d.modal}) {
		if w != nil {
			d.kids_buf[n] = w
			n += 1
		}
	}
	return d.kids_buf[:n]
}

desktop_arrange :: proc(ctx: ^Context, d: ^Desktop) {
	r := d.rect
	y0, y1 := r.y, rect_bottom(r)
	if d.menu != nil {
		widget_arrange(ctx, d.menu, {r.x, r.y, r.w, 1})
		y0 += 1
	}
	if d.status != nil {
		widget_arrange(ctx, d.status, {r.x, rect_bottom(r) - 1, r.w, 1})
		y1 -= 1
	}
	if d.root != nil {
		widget_arrange(ctx, d.root, {r.x, y0, r.w, max(0, y1 - y0)})
	}
	if d.modal != nil {
		s := widget_measure(ctx, d.modal)
		w := min(s.w, max(10, r.w - 2))
		h := min(s.h, max(4, r.h - 2))
		x, y := r.x + (r.w - w) / 2, r.y + (r.h - h) / 2
		widget_arrange(ctx, d.modal, {x, y, w, h})
	}
	// The focused widget may have been replaced (and freed) since the last
	// frame: only compare pointers, never dereference a stale focus.
	ensure_focus(ctx, d)
}

// The modal dialog if one is shown, otherwise the tiled root.
@(private = "file")
desktop_scope :: proc(d: ^Desktop) -> ^Widget {
	if d.modal != nil {
		return d.modal
	}
	return d.root
}

// The widgets that keyboard focus cycles through (temp allocated).
@(private = "file")
focus_ring :: proc(d: ^Desktop) -> []^Widget {
	scope := desktop_scope(d)
	if scope == nil {
		return nil
	}
	all := make([dynamic]^Widget, context.temp_allocator)
	widget_collect(scope, &all)
	out := make([dynamic]^Widget, context.temp_allocator)
	for w in all {
		if widget_focusable(w) {
			append(&out, w)
		}
	}
	return out[:]
}

@(private = "file")
ensure_focus :: proc(ctx: ^Context, d: ^Desktop) {
	ring := focus_ring(d)
	if len(ring) == 0 {
		ctx.focused = nil
		return
	}
	for w in ring {
		if w == ctx.focused {
			return
		}
	}
	ctx.focused = ring[0]
}

// Show a modal dialog (replacing, and cancelling, any current one).
desktop_show :: proc(ctx: ^Context, d: ^Desktop, dlg: ^Dialog) {
	if d.modal != nil {
		d.modal.done = true
		d.modal.result = ID_CANCEL
		desktop_close(ctx, d)
	}
	d.prev_focus = ctx.focused
	dlg.done = false
	dlg.result = ID_NONE
	dlg.parent = d
	d.modal = dlg
	ctx.focused = nil
	ensure_focus(ctx, d)
}

// Remove the modal dialog (without destroying it) and restore the focus.
desktop_close :: proc(ctx: ^Context, d: ^Desktop) {
	if d.modal != nil {
		d.modal.parent = nil
	}
	d.modal = nil
	d.captured = nil
	if d.menu != nil {
		menu_bar_close(d.menu)
	}
	ctx.focused = d.prev_focus
	d.prev_focus = nil
	ensure_focus(ctx, d)
}

desktop_focus_first :: proc(ctx: ^Context, d: ^Desktop) {
	ctx.focused = nil
	ensure_focus(ctx, d)
}

@(private = "file")
cycle :: proc(ctx: ^Context, d: ^Desktop, delta: int) {
	ring := focus_ring(d)
	if len(ring) == 0 {
		return
	}
	i := 0
	for w, k in ring {
		if w == ctx.focused {
			i = k
		}
	}
	ctx.focused = ring[(i + delta + len(ring)) % len(ring)]
}

// Process an event; sets `e.handled` if consumed.
desktop_dispatch :: proc(ctx: ^Context, d: ^Desktop, e: ^Event) {
	ensure_focus(ctx, d)
	#partial switch e.kind {
	case .Key:
		dispatch_key(ctx, d, e)
	case .Mouse:
		dispatch_mouse(ctx, d, e)
	}
}

@(private = "file")
dispatch_key :: proc(ctx: ^Context, d: ^Desktop, e: ^Event) {
	k := e.key
	if d.menu != nil && menu_bar_is_open(d.menu) {
		menu_bar_handle_key(ctx, d.menu, e)
		e.handled = true
		return
	}
	if .Alt in k.mods && k.key == .Character {
		lc := unicode.to_lower(k.ch)
		if scope := desktop_scope(d); scope != nil {
			all := make([dynamic]^Widget, context.temp_allocator)
			widget_collect(scope, &all)
			for w in all {
				if widget_hotkey_matches(w, lc) {
					widget_hot_activate(ctx, w, lc)
					e.handled = true
					return
				}
			}
		}
		if d.modal == nil &&
		   d.menu != nil &&
		   menu_bar_open_by_hotkey(d.menu, lc) {
			e.handled = true
			return
		}
	}
	if d.modal == nil {
		if k.key == .F10 && d.menu != nil && len(d.menu.menus) > 0 {
			menu_bar_open(d.menu, 0)
			e.handled = true
			return
		}
		if d.status != nil {
			if sid, ok := status_bar_key_id(d.status, k); ok {
				ctx_activate(ctx, sid)
				e.handled = true
				return
			}
		}
	}
	if ctx.focused != nil && widget_handle(ctx, ctx.focused, e) {
		e.handled = true
		return
	}
	if d.modal != nil {
		if k.key == .Enter && d.modal.default_button != nil {
			button_activate(ctx, d.modal.default_button)
			e.handled = true
			return
		}
		if k.key == .Escape && d.modal.esc_cancels {
			ctx_close_dialog(ctx, ID_CANCEL)
			e.handled = true
			return
		}
	}
	#partial switch k.key {
	case .Tab, .Down, .Right, .F6:
		cycle(ctx, d, 1)
		e.handled = true
	case .Backtab, .Up, .Left:
		cycle(ctx, d, -1)
		e.handled = true
	}
}

@(private = "file")
dispatch_mouse :: proc(ctx: ^Context, d: ^Desktop, e: ^Event) {
	m := &e.mouse
	p := Point{m.x, m.y}
	if d.captured != nil {
		widget_handle_mouse(ctx, d.captured, m)
		if m.kind == .Release {
			d.captured = nil
		}
		e.handled = true
		return
	}
	if d.menu != nil &&
	   (menu_bar_is_open(d.menu) ||
			   (d.modal == nil && rect_contains(d.menu.rect, p))) {
		menu_bar_handle_mouse(ctx, d.menu, m)
		e.handled = true
		return
	}
	if d.modal != nil && !rect_contains(d.modal.rect, p) {
		e.handled = true // swallow clicks outside the modal dialog
		return
	}
	if d.modal == nil && d.status != nil && rect_contains(d.status.rect, p) {
		status_bar_handle_mouse(ctx, d.status, m)
		e.handled = true
		return
	}
	w: ^Widget
	if d.modal != nil {
		w = widget_hit(d.modal, p)
	} else if d.root != nil {
		w = widget_hit(d.root, p)
	}
	if w == nil {
		return
	}
	#partial switch m.kind {
	case .Press:
		if widget_focusable(w) {
			ctx.focused = w
		}
		if widget_handle_mouse(ctx, w, m) {
			d.captured = w
			e.handled = true
		}
	case .Wheel_Up, .Wheel_Down:
		for x := w; x != nil; x = x.parent {
			if widget_handle_mouse(ctx, x, m) {
				e.handled = true
				break
			}
		}
	}
}

// Called after dispatch: close the modal if a widget asked to. Returns the
// result, or -1 if nothing was closed.
desktop_take_close :: proc(ctx: ^Context, d: ^Desktop) -> int {
	if !ctx.close_requested {
		return -1
	}
	ctx.close_requested = false
	if d.modal == nil {
		return -1
	}
	r := ctx.close_result
	d.modal.done = true
	d.modal.result = r
	desktop_close(ctx, d)
	return r
}

desktop_draw :: proc(c: ^Canvas, ctx: ^Context, d: ^Desktop) {
	canvas_fill(c, d.rect, ctx.theme.glyphs.desktop, ctx.theme.desktop)
	for w in desktop_children(d) {
		widget_draw(c, ctx, w)
	}
	if d.menu != nil {
		// An open menu owns the keyboard: hide the focused widget's cursor
		// (it would otherwise show through the drop-down).
		if menu_bar_is_open(d.menu) {
			ctx.cursor_visible = false
		}
		menu_bar_draw_overlay(c, ctx, d.menu)
	}
}
