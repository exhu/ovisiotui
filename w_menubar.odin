package ovisiotui

// Drop-down menu bar and status line. Choosing a menu item or clicking a
// status item posts `Activated` with its id.

import "base:runtime"
import "core:unicode"

Menu_Item :: struct {
	text:      string, // supports ~hotkey~ markup
	id:        int, // reported in the `Activated` event
	shortcut:  string, // display only, e.g. "Ctrl+S"
	separator: bool,
	disabled:  bool,
	checked:   ^Bool_Model, // nil: plain item; else toggled on choose and
	// marked while on. Not owned: it must outlive the menu bar.
}

MENU_SEPARATOR :: Menu_Item {
	separator = true,
}

Menu :: struct {
	title: string, // supports ~hotkey~ markup
	items: []Menu_Item,
}

Menu_Bar :: struct {
	using widget: Widget,
	menus:        []Menu, // deep copy, owned
	open_idx:     int, // -1 when closed
	sel:          int,
}

// A menu bar; `menus` (titles, items, strings) is copied.
new_menu_bar :: proc(
	menus: []Menu,
	allocator := context.allocator,
	loc := #caller_location,
) -> ^Menu_Bar {
	mb := new_widget(Menu_Bar, allocator, loc)
	mb.menus = make([]Menu, len(menus), allocator, loc)
	for m, i in menus {
		items := make([]Menu_Item, len(m.items), allocator, loc)
		for it, j in m.items {
			items[j] = it
			items[j].text = clone(it.text, allocator, loc)
			items[j].shortcut = clone(it.shortcut, allocator, loc)
		}
		mb.menus[i] = {clone(m.title, allocator, loc), items}
	}
	mb.open_idx = -1
	return mb
}

// Free a deep-copied menu list.
menus_destroy :: proc(menus: []Menu, allocator: runtime.Allocator) {
	for m in menus {
		for it in m.items {
			delete(it.text, allocator)
			delete(it.shortcut, allocator)
		}
		delete(m.items, allocator)
		delete(m.title, allocator)
	}
	delete(menus, allocator)
}

menu_bar_is_open :: proc(mb: ^Menu_Bar) -> bool {
	return mb.open_idx >= 0
}

menu_bar_close :: proc(mb: ^Menu_Bar) {
	mb.open_idx = -1
}

@(private = "file")
title_x :: proc(mb: ^Menu_Bar, i: int) -> int {
	x := mb.rect.x + 1
	for k in 0 ..< i {
		x += parse_markup(mb.menus[k].title).width + 2
	}
	return x
}

@(private = "file")
popup_rect :: proc(mb: ^Menu_Bar, i: int) -> Rect {
	w := 0
	for it in mb.menus[i].items {
		sw := len(it.shortcut) > 0 ? text_width(it.shortcut) + 3 : 0
		w = max(w, parse_markup(it.text).width + sw)
	}
	return {title_x(mb, i), mb.rect.y + 1, w + 4, len(mb.menus[i].items) + 2}
}

@(private = "file")
selectable :: proc(it: Menu_Item) -> bool {
	return !it.separator && !it.disabled
}

// Open menu `i` with its first selectable item highlighted.
menu_bar_open :: proc(mb: ^Menu_Bar, i: int) {
	mb.open_idx = i
	mb.sel = 0
	for it, k in mb.menus[i].items {
		if selectable(it) {
			mb.sel = k
			break
		}
	}
}

// Open the menu whose title hotkey is `lc`; false if there is none.
menu_bar_open_by_hotkey :: proc(mb: ^Menu_Bar, lc: rune) -> bool {
	for m, i in mb.menus {
		if parse_markup(m.title).hot == lc {
			menu_bar_open(mb, i)
			return true
		}
	}
	return false
}

@(private = "file")
step :: proc(mb: ^Menu_Bar, d: int) {
	items := mb.menus[mb.open_idx].items
	n := len(items)
	for _ in 0 ..< n {
		mb.sel = (mb.sel + d + n) % n
		if selectable(items[mb.sel]) {
			return
		}
	}
}

@(private = "file")
choose :: proc(ctx: ^Context, mb: ^Menu_Bar, i: int) {
	it := mb.menus[mb.open_idx].items[i]
	if !selectable(it) {
		return
	}
	menu_bar_close(mb)
	if it.checked != nil {
		bool_model_toggle(it.checked)
	}
	ctx_activate(ctx, it.id)
}

// Key handling while a menu is open (consumes every key).
menu_bar_handle_key :: proc(ctx: ^Context, mb: ^Menu_Bar, e: ^Event) -> bool {
	if e.kind != .Key {
		return true
	}
	k := e.key
	n := len(mb.menus)
	#partial switch k.key {
	case .Escape, .F10:
		menu_bar_close(mb)
	case .Left:
		menu_bar_open(mb, (mb.open_idx + n - 1) % n)
	case .Right:
		menu_bar_open(mb, (mb.open_idx + 1) % n)
	case .Up:
		step(mb, -1)
	case .Down:
		step(mb, 1)
	case .Home:
		mb.sel = len(mb.menus[mb.open_idx].items) - 1
		step(mb, 1)
	case .End:
		mb.sel = 0
		step(mb, -1)
	case .Enter:
		choose(ctx, mb, mb.sel)
	case .Character:
		if .Ctrl not_in k.mods {
			lc := unicode.to_lower(k.ch)
			for it, i in mb.menus[mb.open_idx].items {
				if parse_markup(it.text).hot == lc {
					choose(ctx, mb, i)
					break
				}
			}
		}
	}
	return true
}

menu_bar_handle_mouse :: proc(
	ctx: ^Context,
	mb: ^Menu_Bar,
	m: ^Mouse_Event,
) -> bool {
	if m.kind != .Press || m.button != 0 {
		return menu_bar_is_open(mb)
	}
	if rect_contains(mb.rect, m.x, m.y) {
		for mn, i in mb.menus {
			x0 := title_x(mb, i)
			w := parse_markup(mn.title).width + 2
			if m.x >= x0 && m.x < x0 + w {
				if mb.open_idx == i {
					menu_bar_close(mb)
				} else {
					menu_bar_open(mb, i)
				}
				return true
			}
		}
		menu_bar_close(mb)
		return true
	}
	if menu_bar_is_open(mb) {
		pr := popup_rect(mb, mb.open_idx)
		if rect_contains(pr, m.x, m.y) {
			i := m.y - pr.y - 1
			if i >= 0 && i < len(mb.menus[mb.open_idx].items) {
				choose(ctx, mb, i)
			}
			return true
		}
		menu_bar_close(mb)
		return true
	}
	return false
}

menu_bar_draw :: proc(c: ^Canvas, ctx: ^Context, mb: ^Menu_Bar) {
	t := &ctx.theme
	canvas_fill(c, mb.rect, ' ', t.menu)
	for m, i in mb.menus {
		x := title_x(mb, i)
		on := mb.open_idx == i
		mk := parse_markup(m.title)
		st := on ? t.menu_selected : t.menu
		canvas_fill(c, {x, mb.rect.y, mk.width + 2, 1}, ' ', st)
		draw_markup(c, x + 1, mb.rect.y, mk, st, on ? st : t.menu_hotkey)
	}
}

// Draw the open drop-down on top of everything.
menu_bar_draw_overlay :: proc(c: ^Canvas, ctx: ^Context, mb: ^Menu_Bar) {
	if !menu_bar_is_open(mb) {
		return
	}
	t := &ctx.theme
	pr := popup_rect(mb, mb.open_idx)
	fs := t.glyphs.single
	if t.shadows {
		canvas_restyle(c, {rect_right(pr), pr.y + 1, 2, pr.h}, t.shadow)
		canvas_restyle(c, {pr.x + 2, rect_bottom(pr), pr.w, 1}, t.shadow)
	}
	canvas_fill(c, pr, ' ', t.menu)
	draw_frame(c, pr, fs, t.menu)
	right := rect_right(pr) - 1
	for it, i in mb.menus[mb.open_idx].items {
		y := pr.y + 1 + i
		if it.separator {
			canvas_put(c, pr.x, y, fs.tee_l, t.menu)
			canvas_put(c, right, y, fs.tee_r, t.menu)
			for x in pr.x + 1 ..< right {
				canvas_put(c, x, y, fs.h, t.menu)
			}
			continue
		}
		on := mb.sel == i
		st := it.disabled ? t.menu_disabled : on ? t.menu_selected : t.menu
		hot := on || it.disabled ? st : t.menu_hotkey
		canvas_fill(c, {pr.x + 1, y, pr.w - 2, 1}, ' ', st)
		draw_markup(c, pr.x + 2, y, parse_markup(it.text), st, hot)
		if it.checked != nil && it.checked.value {
			canvas_put(c, pr.x + 1, y, t.glyphs.menu_check, st)
		}
		if len(it.shortcut) > 0 {
			sx := right - 1 - text_width(it.shortcut)
			canvas_text(c, sx, y, it.shortcut, st)
		}
	}
}

// ------------------------------------------------------------- status --

Status_Item :: struct {
	text: string, // markup, e.g. "~F2~ Save"
	key:  Key, // shortcut key (.None for none)
	id:   int,
}

Status_Bar :: struct {
	using widget: Widget,
	items:        []Status_Item, // owned copy
	// Optional right-aligned info text; not owned.
	info:         ^Text_Model,
}

// A status line; `items` is copied.
new_status_bar :: proc(
	items: []Status_Item,
	allocator := context.allocator,
	loc := #caller_location,
) -> ^Status_Bar {
	sb := new_widget(Status_Bar, allocator, loc)
	sb.items = make([]Status_Item, len(items), allocator, loc)
	for it, i in items {
		sb.items[i] = it
		sb.items[i].text = clone(it.text, allocator, loc)
	}
	return sb
}

// Id of the item whose shortcut matches `k`.
status_bar_key_id :: proc(sb: ^Status_Bar, k: Key_Event) -> (int, bool) {
	if k.key == .Character || k.key == .None || k.mods & {.Ctrl, .Alt} != {} {
		return 0, false
	}
	for it in sb.items {
		if it.key == k.key {
			return it.id, true
		}
	}
	return 0, false
}

status_bar_handle_mouse :: proc(
	ctx: ^Context,
	sb: ^Status_Bar,
	m: ^Mouse_Event,
) -> bool {
	if m.kind != .Press {
		return false
	}
	x := sb.rect.x + 1
	for it in sb.items {
		w := parse_markup(it.text).width
		if m.x >= x && m.x < x + w {
			ctx_activate(ctx, it.id)
			return true
		}
		x += w + 3
	}
	return false
}

status_bar_draw :: proc(c: ^Canvas, ctx: ^Context, sb: ^Status_Bar) {
	t := &ctx.theme
	canvas_fill(c, sb.rect, ' ', t.status)
	x := sb.rect.x + 1
	for it in sb.items {
		mk := parse_markup(it.text)
		x += draw_markup(c, x, sb.rect.y, mk, t.status, t.status_hotkey) + 3
	}
	if sb.info != nil && len(sb.info.text) > 0 {
		info := sb.info.text
		x = rect_right(sb.rect) - 1 - text_width(info)
		canvas_text(c, x, sb.rect.y, info, t.status)
	}
}
