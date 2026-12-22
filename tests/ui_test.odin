package ovisiotui_tests

// Headless integration tests driving the UI through the Test_Backend.

import tui ".."
import "core:fmt"
import "core:strings"
import "core:testing"

// The whole screen as text, one line per row (temp allocated).
screen_text :: proc(app: ^tui.App) -> string {
	b := strings.builder_make(context.temp_allocator)
	for y in 0 ..< app.canvas.height {
		strings.write_string(&b, tui.canvas_row_text(&app.canvas, y))
		strings.write_byte(&b, '\n')
	}
	return strings.to_string(b)
}

// Pump events until the queue is idle; returns them (temp allocated).
pump :: proc(app: ^tui.App) -> []tui.Event {
	evs := make([dynamic]tui.Event, context.temp_allocator)
	for ev in tui.app_poll(app, 0) {
		if ev.kind == .Timer {
			break
		}
		append(&evs, ev)
	}
	return evs[:]
}

saw :: proc(evs: []tui.Event, kind: tui.Event_Kind, id: int) -> bool {
	for e in evs {
		if e.kind == kind && e.id == id {
			return true
		}
	}
	return false
}

// A headless app over a test backend: `defer harness_destroy(&h)`.
Harness :: struct {
	be:  tui.Test_Backend,
	app: tui.App,
}

harness_init :: proc(h: ^Harness, w, hgt: int, theme: Maybe(tui.Theme) = nil) {
	tui.test_backend_init(&h.be, w, hgt)
	tui.app_init(&h.app, tui.test_backend(&h.be), theme)
}

harness_destroy :: proc(h: ^Harness) {
	tui.app_destroy(&h.app)
	tui.test_backend_destroy(&h.be)
}

Form :: struct {
	dlg:       ^tui.Dialog,
	check:     tui.Bool_Model,
	radio:     tui.Choice_Model,
	name:      tui.Text_Model,
	ok_action: tui.Action_Model,
}

form_init :: proc(f: ^Form) {
	tui.text_model_init(&f.name, "abc")
	grid := tui.new_grid(2)
	input := tui.new_text_input(&f.name)
	tui.add(grid, tui.new_label("~N~ame:", input))
	tui.add(grid, input)
	tui.add(grid, tui.new_label("Mode:"))
	tui.add(grid, tui.new_radio_group({"~F~ast", "~S~low"}, &f.radio))
	tui.add(grid, tui.new_label(""))
	tui.add(grid, tui.new_checkbox("~V~erbose", &f.check))
	f.dlg = tui.new_dialog("Settings", grid)
	ok := tui.dialog_add_button(f.dlg, "~O~K", tui.ID_OK, true)
	ok.action = &f.ok_action
	tui.dialog_add_button(f.dlg, "~C~ancel", tui.ID_CANCEL)
}

form_destroy :: proc(f: ^Form) {
	tui.widget_destroy(f.dlg)
	tui.text_model_destroy(&f.name)
}

@(test)
test_dialog_layout :: proc(t: ^testing.T) {
	// layout & drawing, double frame, title, shadow
	h: Harness
	harness_init(&h, 60, 20)
	defer harness_destroy(&h)
	f: Form
	form_init(&f)
	defer form_destroy(&f)
	tui.app_show(&h.app, f.dlg)
	tui.app_draw(&h.app)
	s := screen_text(&h.app)
	for want in ([]string{"Settings", "Name:", "Verbose", "OK", "╔", "╝"}) {
		found := strings.contains(s, want)
		testing.expectf(t, found, "%q missing:\n%s", want, s)
	}
	r := f.dlg.rect
	testing.expect(t, r.x > 0 && r.x + r.w < 60) // centred
	testing.expect(t, tui.rect_right(r) <= 60 && tui.rect_bottom(r) <= 20)
}

@(test)
test_ascii_theme :: proc(t: ^testing.T) {
	// The ASCII theme draws 7-bit frames.
	h: Harness
	harness_init(&h, 60, 20, tui.turbo_vision_ascii())
	defer harness_destroy(&h)
	f: Form
	form_init(&f)
	defer form_destroy(&f)
	tui.app_show(&h.app, f.dlg)
	tui.app_draw(&h.app)
	r := f.dlg.rect
	c := &h.app.canvas
	for x in r.x ..< tui.rect_right(r) {
		testing.expect(t, tui.canvas_get(c, x, r.y).ch < 128)
		testing.expect(
			t,
			tui.canvas_get(c, x, tui.rect_bottom(r) - 1).ch < 128,
		)
	}
	testing.expect_value(t, tui.canvas_get(c, r.x, r.y).ch, '+')
}

@(test)
test_keyboard :: proc(t: ^testing.T) {
	// typing, tab, space, radio, hotkeys, default button, versions
	h: Harness
	harness_init(&h, 60, 20)
	defer harness_destroy(&h)
	app, be := &h.app, &h.be
	f: Form
	form_init(&f)
	defer form_destroy(&f)
	tui.app_show(app, f.dlg)
	pump(app)
	v0 := f.name.version
	tui.test_backend_feed(be, "XY") // focus starts in the name input
	pump(app)
	testing.expect_value(t, f.name.text, "abcXY")
	testing.expect(t, f.name.version > v0)
	tui.test_backend_feed(be, "\x1b[D\x7f") // left, backspace
	pump(app)
	testing.expect_value(t, f.name.text, "abcY")
	tui.test_backend_feed(be, "\t") // -> radio group
	tui.test_backend_feed(be, "\x1b[B") // down selects "Slow"
	pump(app)
	testing.expect_value(t, f.radio.selected, 1)
	tui.test_backend_feed(be, "\x1bf") // Alt+F -> "Fast"
	pump(app)
	testing.expect_value(t, f.radio.selected, 0)
	tui.test_backend_feed(be, "\x1bv") // Alt+V toggles the check box
	pump(app)
	testing.expect(t, f.check.value)
	tui.test_backend_feed(be, " ") // check box focused: space toggles back
	pump(app)
	testing.expect(t, !f.check.value)
	tui.test_backend_feed(be, "\r") // Enter -> default button OK, closes
	evs := pump(app)
	testing.expect(t, f.dlg.done && f.dlg.result == tui.ID_OK)
	testing.expect_value(t, f.ok_action.count, 1)
	testing.expect(t, saw(evs, .Activated, tui.ID_OK))
	testing.expect(t, saw(evs, .Dialog_Closed, tui.ID_OK))
	testing.expect(t, tui.desktop_modal(app.desktop) == nil)
}

@(test)
test_mouse_and_escape :: proc(t: ^testing.T) {
	// Esc cancels, mouse click on a check box, modal swallows outside clicks
	h: Harness
	harness_init(&h, 60, 20)
	defer harness_destroy(&h)
	app, be := &h.app, &h.be
	tui.desktop_set_root(
		app.desktop,
		tui.new_pane("Back", tui.new_label("bg")),
	)
	f: Form
	form_init(&f)
	defer form_destroy(&f)
	tui.app_show(app, f.dlg)
	tui.app_draw(app)
	tui.test_backend_feed(be, "\x1b[<0;1;1M\x1b[<0;1;1m") // outside: ignored
	pump(app)
	testing.expect(t, !f.dlg.done)
	cx, cy := -1, -1
	for y in 0 ..< 20 {
		row := tui.canvas_row_text(&app.canvas, y)
		if i := strings.index(row, "[ ] Verbose"); i >= 0 {
			cx, cy = strings.rune_count(row[:i]), y
		}
	}
	testing.expect(t, cx >= 0)
	click := fmt.tprintf(
		"\x1b[<0;%d;%dM\x1b[<0;%d;%dm",
		cx + 2,
		cy + 1,
		cx + 2,
		cy + 1,
	)
	tui.test_backend_feed(be, click)
	pump(app)
	testing.expect(t, f.check.value)
	tui.test_backend_feed(be, "\x1b")
	pump(app) // a lone ESC needs a flush: poll idles
	pump(app)
	testing.expect(t, f.dlg.done && f.dlg.result == tui.ID_CANCEL)
}

@(test)
test_panes_menu_status :: proc(t: ^testing.T) {
	// tiled panes with a split, list box and text area through the desktop
	h: Harness
	harness_init(&h, 80, 24)
	defer harness_destroy(&h)
	app, be := &h.app, &h.be
	items: tui.List_Model
	tui.list_model_init(&items, {"alpha", "beta", "gamma"})
	defer tui.list_model_destroy(&items)
	text: tui.Text_Model
	tui.text_model_init(&text, "hello\nworld")
	defer tui.text_model_destroy(&text)
	list := tui.new_list_box(&items)
	ta := tui.new_text_area(&text)
	root := tui.new_split(
		true,
		tui.new_pane("List", list),
		tui.new_pane("Edit", ta),
		0.4,
	)
	tui.desktop_set_root(app.desktop, root)
	tui.app_draw(app)
	testing.expect(t, tui.rect_right(list.rect) <= ta.rect.x) // no overlap
	tui.desktop_set_menu(
		app.desktop,
		tui.new_menu_bar(
			{{"~F~ile", {{text = "~Q~uit", id = 100, shortcut = "Ctrl+Q"}}}},
		),
	)
	tui.desktop_set_status(
		app.desktop,
		tui.new_status_bar({{"~F1~ Help", .F1, 7}}),
	)
	tui.test_backend_feed(be, "\x1b[B")
	pump(app)
	testing.expect_value(t, items.selected, 1)
	tui.test_backend_feed(be, "\t")
	tui.test_backend_feed(be, "X\r!")
	pump(app)
	testing.expect_value(t, text.text, "X\n!hello\nworld")
	tui.test_backend_feed(be, "\x1bOP") // F1 -> status item 7
	testing.expect(t, saw(pump(app), .Activated, 7))
	tui.test_backend_feed(be, "\x1bf\x1b[B") // Alt+F opens File
	tui.test_backend_feed(be, "\r") // Enter picks Quit
	testing.expect(t, saw(pump(app), .Activated, 100))
	tui.app_draw(app)
}

@(test)
test_text_area_editing :: proc(t: ^testing.T) {
	h: Harness
	harness_init(&h, 60, 12)
	defer harness_destroy(&h)
	app, be := &h.app, &h.be
	text: tui.Text_Model
	tui.text_model_init(&text, "  one\ntwo")
	defer tui.text_model_destroy(&text)
	ta := tui.new_text_area(&text)
	tui.desktop_set_root(app.desktop, tui.new_pane("Edit", ta))
	tui.app_focus(app, ta)
	tui.test_backend_feed(be, "\x1b[F\r") // End, Enter keeps the indent
	pump(app)
	testing.expect_value(t, text.text, "  one\n  \ntwo")
	tui.test_backend_feed(be, "\x0b") // Ctrl-K deletes the line
	pump(app)
	testing.expect_value(t, text.text, "  one\ntwo")
	testing.expect(t, tui.text_area_find(ta, "TWO"))
	testing.expect_value(t, tui.text_area_cursor_row(ta), 1)
	tui.test_backend_feed(be, "\x18") // Ctrl-X cuts the found text
	pump(app)
	testing.expect_value(t, text.text, "  one\n")
	testing.expect_value(t, app.ctx.clipboard, "two")
	tui.test_backend_feed(be, "\x1b[1;5H\x16") // Ctrl-Home, Ctrl-V
	pump(app)
	testing.expect_value(t, text.text, "two  one\n")
	tui.test_backend_feed(be, "\x01\x7f") // select all, delete
	pump(app)
	testing.expect_value(t, text.text, "")
	testing.expect_value(t, tui.text_area_line_count(ta), 1)
}

@(test)
test_menu_hides_cursor :: proc(t: ^testing.T) {
	// An open menu hides the focused text area's cursor.
	h: Harness
	harness_init(&h, 60, 20)
	defer harness_destroy(&h)
	app, be := &h.app, &h.be
	ta := tui.new_text_area()
	tui.text_model_set(ta.model, "hi")
	tui.desktop_set_root(app.desktop, tui.new_pane("Edit", ta))
	tui.desktop_set_menu(
		app.desktop,
		tui.new_menu_bar({{"~F~ile", {{text = "~Q~uit", id = 100}}}}),
	)
	tui.app_focus(app, ta)
	tui.app_draw(app)
	testing.expect(t, app.ctx.cursor_visible)
	tui.test_backend_feed(be, "\x1bf") // Alt+F opens the File menu
	pump(app)
	tui.app_draw(app)
	testing.expect(t, tui.menu_bar_is_open(app.desktop.menu))
	testing.expect(t, !app.ctx.cursor_visible)
	tui.test_backend_feed(be, "\x1b")
	pump(app)
	pump(app)
	tui.app_draw(app)
	testing.expect(t, !tui.menu_bar_is_open(app.desktop.menu))
	testing.expect(t, app.ctx.cursor_visible)
}

@(test)
test_menu_checked_item :: proc(t: ^testing.T) {
	// A checked item toggles its Bool_Model when chosen and shows a mark
	// while on. A disabled checked item cannot be chosen.
	wrap, keep: tui.Bool_Model
	tui.bool_model_init(&wrap)
	tui.bool_model_init(&keep)
	h: Harness
	harness_init(&h, 60, 20)
	defer harness_destroy(&h)
	app, be := &h.app, &h.be
	tui.desktop_set_menu(
		app.desktop,
		tui.new_menu_bar(
			{
				{"~O~ptions", {{text = "~W~rap", id = 300, checked = &wrap}}},
				{
					"~L~ock",
					{
						{
							text = "~K~eep",
							id = 301,
							checked = &keep,
							disabled = true,
						},
					},
				},
			},
		),
	)
	tui.app_draw(app)
	mark := fmt.tprintf("%cWrap", app.ctx.theme.glyphs.menu_check)

	tui.test_backend_feed(be, "\x1bo") // Alt+O opens Options
	pump(app)
	tui.app_draw(app)
	testing.expect(t, !strings.contains(screen_text(app), mark))

	tui.test_backend_feed(be, "\r") // Enter chooses Wrap
	evs := pump(app)
	testing.expect(t, wrap.value)
	testing.expect(t, saw(evs, .Activated, 300))

	tui.test_backend_feed(be, "\x1bo")
	pump(app)
	tui.app_draw(app)
	testing.expect(t, strings.contains(screen_text(app), mark))

	tui.test_backend_feed(be, "\r") // and again: off
	evs = pump(app)
	testing.expect(t, !wrap.value)
	testing.expect(t, saw(evs, .Activated, 300))

	tui.test_backend_feed(be, "\x1bl") // Alt+L opens Lock: nothing enabled
	pump(app)
	tui.test_backend_feed(be, "\r")
	evs = pump(app)
	testing.expect(t, !keep.value)
	testing.expect(t, !saw(evs, .Activated, 301))
}

@(test)
test_progress_and_quit :: proc(t: ^testing.T) {
	// Progress bar bound to a model; Ctrl-C quits.
	h: Harness
	harness_init(&h, 60, 10)
	defer harness_destroy(&h)
	app, be := &h.app, &h.be
	pm: tui.Progress_Model
	tui.progress_model_init(&pm)
	defer tui.progress_model_destroy(&pm)
	tui.progress_model_set(&pm, 0.5)
	bar := tui.new_progress_bar(&pm)
	tui.desktop_set_root(app.desktop, tui.new_pane("P", bar))
	tui.app_draw(app)
	testing.expect(t, strings.contains(screen_text(app), "50%"))
	tui.test_backend_feed(be, "\x03")
	last: tui.Event
	alive := true
	for alive {
		last, alive = tui.app_poll(app, 0)
		if last.kind == .Timer {
			break
		}
	}
	testing.expect(t, !alive && last.kind == .Quit)
}

@(test)
test_message_box_quit :: proc(t: ^testing.T) {
	// Quit inside a modal loop cancels it, takes it off the desktop and
	// leaves Quit for the outer loop.
	h: Harness
	harness_init(&h, 60, 20)
	defer harness_destroy(&h)
	app, be := &h.app, &h.be
	tui.test_backend_feed(be, "\x03")
	r := tui.app_message_box(app, "Hi", "Hello", {"~Y~es", "~N~o"})
	testing.expect_value(t, r, tui.ID_CANCEL)
	testing.expect(t, tui.desktop_modal(app.desktop) == nil)
	_, ok := tui.app_poll(app, 0)
	testing.expect(t, !ok)
}

@(test)
test_resize :: proc(t: ^testing.T) {
	h: Harness
	harness_init(&h, 40, 10)
	defer harness_destroy(&h)
	tui.test_backend_resize(&h.be, 50, 12)
	evs := pump(&h.app)
	testing.expect(t, len(evs) == 1 && evs[0].kind == .Resize)
	testing.expect_value(t, tui.app_screen_size(&h.app), tui.Size{50, 12})
}

// The dialog of the first Dialog_Closed event with result `id` (or nil).
closed_dialog :: proc(evs: []tui.Event, id: int) -> ^tui.Dialog {
	for e in evs {
		if e.kind == .Dialog_Closed && e.id == id {
			return e.dialog
		}
	}
	return nil
}

@(test)
test_dialog_stack_restores_state :: proc(t: ^testing.T) {
	// B shown on top of A hides A. Closing B shows A again with its text
	// and focus as they were.
	h: Harness
	harness_init(&h, 60, 20)
	defer harness_destroy(&h)
	app, be := &h.app, &h.be
	name: tui.Text_Model
	tui.text_model_init(&name, "abc")
	defer tui.text_model_destroy(&name)
	input := tui.new_text_input(&name)
	a := tui.new_dialog("A", input)
	defer tui.widget_destroy(a)
	tui.dialog_add_button(a, "~O~K", tui.ID_OK, true)
	b := tui.new_dialog("B", tui.new_label("bee"))
	defer tui.widget_destroy(b)
	tui.dialog_add_button(b, "~O~K", tui.ID_OK, true)

	testing.expect(t, tui.app_show(app, a))
	tui.app_draw(app)
	tui.test_backend_feed(be, "X") // focus is in A's input
	pump(app)
	testing.expect_value(t, name.text, "abcX")
	testing.expect(t, tui.app_show(app, b))
	tui.app_draw(app)
	testing.expect(t, tui.desktop_modal(app.desktop) == b)
	tui.test_backend_feed(be, "\r") // Enter: B's default button closes B
	evs := pump(app)
	testing.expect(t, b.done && b.result == tui.ID_OK)
	testing.expect(t, saw(evs, .Dialog_Closed, tui.ID_OK))
	testing.expect(t, tui.desktop_modal(app.desktop) == a)
	testing.expect(t, !a.done)
	testing.expect(t, app.ctx.focused == input)
	tui.test_backend_feed(be, "Y")
	pump(app)
	testing.expect_value(t, name.text, "abcXY")
}

@(test)
test_dialog_stack_focus_returns_to_button :: proc(t: ^testing.T) {
	// The focus of the dialog below is a button; it comes back to it.
	h: Harness
	harness_init(&h, 60, 20)
	defer harness_destroy(&h)
	app := &h.app
	a := tui.new_dialog("A", tui.new_label("text"))
	defer tui.widget_destroy(a)
	tui.dialog_add_button(a, "~O~K", tui.ID_OK, true)
	cancel_a := tui.dialog_add_button(a, "~C~ancel", tui.ID_CANCEL)
	b := tui.new_dialog("B", tui.new_label("bee"))
	defer tui.widget_destroy(b)
	tui.dialog_add_button(b, "~O~K", tui.ID_OK, true)

	tui.app_show(app, a)
	tui.app_draw(app)
	tui.app_focus(app, cancel_a)
	tui.app_show(app, b)
	tui.app_draw(app)
	testing.expect(t, app.ctx.focused != cancel_a)
	tui.app_close_dialog(app, tui.ID_CANCEL)
	pump(app)
	testing.expect(t, tui.desktop_modal(app.desktop) == a)
	testing.expect(t, app.ctx.focused == cancel_a)
}

@(test)
test_dialog_closed_names_dialog :: proc(t: ^testing.T) {
	// Dialog_Closed carries the dialog that closed, LIFO.
	h: Harness
	harness_init(&h, 60, 20)
	defer harness_destroy(&h)
	app, be := &h.app, &h.be
	a := tui.new_dialog("A", tui.new_label("a"))
	defer tui.widget_destroy(a)
	tui.dialog_add_button(a, "~O~K", tui.ID_OK, true)
	b := tui.new_dialog("B", tui.new_label("b"))
	defer tui.widget_destroy(b)
	tui.dialog_add_button(b, "~O~K", tui.ID_OK, true)

	tui.app_show(app, a)
	tui.app_show(app, b)
	tui.test_backend_feed(be, "\r")
	evs := pump(app)
	testing.expect(t, closed_dialog(evs, tui.ID_OK) == b)
	tui.app_close_dialog(app, tui.ID_CANCEL)
	evs = pump(app)
	testing.expect(t, closed_dialog(evs, tui.ID_CANCEL) == a)
	testing.expect(t, tui.desktop_modal(app.desktop) == nil)
}

@(test)
test_dialog_stack_destroy_while_shown :: proc(t: ^testing.T) {
	// The desktop forgets shown dialogs when destroyed, without freeing
	// them: the dialogs are declared before the harness, so they outlive it.
	a := tui.new_dialog("A", tui.new_label("a"))
	defer tui.widget_destroy(a)
	b := tui.new_dialog("B", tui.new_label("b"))
	defer tui.widget_destroy(b)
	h: Harness
	harness_init(&h, 60, 20)
	defer harness_destroy(&h)
	tui.app_show(&h.app, a)
	tui.app_show(&h.app, b)
	tui.app_draw(&h.app)
	testing.expect(t, tui.desktop_modal(h.app.desktop) == b)
}

@(test)
test_dialog_stack_full :: proc(t: ^testing.T) {
	// A full stack refuses another dialog without showing it.
	dlgs: [tui.MAX_MODALS + 1]^tui.Dialog
	for &d in dlgs {
		d = tui.new_dialog("D")
	}
	defer {
		for d in dlgs {
			tui.widget_destroy(d)
		}
	}
	h: Harness
	harness_init(&h, 60, 20)
	defer harness_destroy(&h)
	app := &h.app
	for d in dlgs[:tui.MAX_MODALS] {
		testing.expect(t, tui.app_show(app, d))
	}
	testing.expect(t, !tui.app_show(app, dlgs[tui.MAX_MODALS]))
	testing.expect(
		t,
		tui.desktop_modal(app.desktop) == dlgs[tui.MAX_MODALS - 1],
	)
	testing.expect(t, !dlgs[tui.MAX_MODALS].done)
}

@(test)
test_message_box_inside_dialog :: proc(t: ^testing.T) {
	// A message box shown over a dialog returns, and the dialog is back on
	// top with its focus.
	h: Harness
	harness_init(&h, 60, 20)
	defer harness_destroy(&h)
	app, be := &h.app, &h.be
	a := tui.new_dialog("A", tui.new_label("text"))
	defer tui.widget_destroy(a)
	ok_a := tui.dialog_add_button(a, "~O~K", tui.ID_OK, true)
	tui.app_show(app, a)
	tui.app_draw(app)
	tui.test_backend_feed(be, "\r") // read by the message box: its OK
	r := tui.app_message_box(app, "Hi", "Hello")
	testing.expect_value(t, r, 1)
	testing.expect(t, tui.desktop_modal(app.desktop) == a)
	testing.expect(t, !a.done)
	testing.expect(t, app.ctx.focused == ok_a)
	tui.app_close_dialog(app, tui.ID_CANCEL)
	pump(app)
	testing.expect(t, tui.desktop_modal(app.desktop) == nil)
}

@(test)
test_file_dialog_from_dialog_loop :: proc(t: ^testing.T) {
	// The settings scenario: a dialog's own loop opens the file dialog on
	// its "..." button. Esc closes the file dialog; the settings dialog is
	// shown again with its text and focus, and its own Esc closes it.
	h: Harness
	harness_init(&h, 80, 24)
	defer harness_destroy(&h)
	app, be := &h.app, &h.be
	name: tui.Text_Model
	tui.text_model_init(&name, "one")
	defer tui.text_model_destroy(&name)
	input := tui.new_text_input(&name)
	browse := tui.new_button("...", 200)
	row := tui.hbox(1)
	tui.add(row, input)
	tui.add(row, browse)
	dlg := tui.new_dialog("Settings", row)
	defer tui.widget_destroy(dlg)
	tui.dialog_add_button(dlg, "~O~K", tui.ID_OK, true)
	testing.expect(t, tui.app_show(app, dlg))
	tui.app_focus(app, browse)
	// Enter on "...", then a lone Esc: it is flushed once the input is idle.
	tui.test_backend_feed(be, "\r\x1b")

	browse_opened, checked := false, false
	for !dlg.done {
		ev, alive := tui.app_poll(app, 0)
		if !alive {
			tui.app_abort_modal(app, dlg)
			break
		}
		#partial switch ev.kind {
		case .Activated:
			if ev.id == 200 {
				_, picked := tui.file_dialog(
					app,
					"Pick",
					"",
					false,
					"",
					"*",
					context.temp_allocator,
				)
				testing.expect(t, !picked)
				browse_opened = true
			}
		case .Dialog_Closed:
			testing.expect(t, ev.dialog != dlg)
		case .Timer:
			if browse_opened && !checked {
				checked = true
				testing.expect(t, tui.desktop_modal(app.desktop) == dlg)
				testing.expect(t, !dlg.done)
				testing.expect_value(t, name.text, "one")
				testing.expect(t, app.ctx.focused == browse)
				tui.test_backend_feed(be, "\x1b") // Esc closes settings
			}
		}
	}
	testing.expect(t, checked)
	testing.expect_value(t, dlg.result, tui.ID_CANCEL)
	testing.expect(t, tui.desktop_modal(app.desktop) == nil)
}

// A pane holding one combo box, shown and drawn; ids are set by the caller.
combo_pane :: proc(h: ^Harness, cb: ^tui.Combo_Box) {
	tui.desktop_set_root(h.app.desktop, tui.new_pane("Combo", cb))
	tui.app_draw(&h.app)
}

// SGR mouse press + release at 0-based cell (x, y).
click_at :: proc(be: ^tui.Test_Backend, x, y: int) {
	seq := fmt.tprintf(
		"\x1b[<0;%d;%dM\x1b[<0;%d;%dm",
		x + 1,
		y + 1,
		x + 1,
		y + 1,
	)
	tui.test_backend_feed(be, seq)
}

@(test)
test_combo_box_read_only :: proc(t: ^testing.T) {
	// Down opens the list, Down + Enter chooses, Esc cancels
	colors: tui.List_Model
	tui.list_model_init(&colors, {"Red", "Green", "Blue"})
	defer tui.list_model_destroy(&colors)
	h: Harness
	harness_init(&h, 60, 20)
	defer harness_destroy(&h)
	app, be := &h.app, &h.be
	cb := tui.new_combo_box(&colors)
	cb.id = 50
	combo_pane(&h, cb)
	s := screen_text(app)
	testing.expect(t, strings.contains(s, "Red"), "field shows selection")
	testing.expect(t, !cb.open)

	tui.test_backend_feed(be, "\x1b[B") // Down opens
	pump(app)
	tui.app_draw(app)
	testing.expect(t, cb.open)
	s = screen_text(app)
	testing.expect(t, strings.contains(s, "Blue"), "list shows all items")

	tui.test_backend_feed(be, "\x1b") // Esc closes without a choice
	pump(app)
	pump(app)
	testing.expect(t, !cb.open)
	testing.expect_value(t, colors.selected, 0)

	tui.test_backend_feed(be, "\x1b[B") // open
	pump(app)
	tui.test_backend_feed(be, "\x1b[B") // highlight Green
	pump(app)
	tui.test_backend_feed(be, "\r") // choose
	evs := pump(app)
	testing.expect(t, !cb.open)
	testing.expect_value(t, colors.selected, 1)
	testing.expect(t, saw(evs, .Activated, 50))
}

@(test)
test_combo_box_editable :: proc(t: ^testing.T) {
	// Typing edits the text and keeps the selection; a pick fills the text
	items: tui.List_Model
	tui.list_model_init(&items, {"Mono", "Serif", "Sans"})
	defer tui.list_model_destroy(&items)
	text: tui.Text_Model
	tui.text_model_init(&text, "ab")
	defer tui.text_model_destroy(&text)
	h: Harness
	harness_init(&h, 60, 20)
	defer harness_destroy(&h)
	app, be := &h.app, &h.be
	cb := tui.new_combo_box(&items)
	cb.id = 51
	cb.editable = true
	cb.text = &text
	cb.input.model = &text
	combo_pane(&h, cb)

	tui.test_backend_feed(be, "xy")
	pump(app)
	testing.expect_value(t, text.text, "abxy")
	testing.expect_value(t, items.selected, 0)

	tui.test_backend_feed(be, "\x1b[B") // Down opens
	pump(app)
	tui.test_backend_feed(be, "\x1b[B") // Serif
	pump(app)
	tui.test_backend_feed(be, "\r")
	evs := pump(app)
	testing.expect_value(t, items.selected, 1)
	testing.expect_value(t, text.text, "Serif")
	testing.expect(t, saw(evs, .Activated, 51))
}

@(test)
test_combo_box_mouse :: proc(t: ^testing.T) {
	// Click the button to open, click an item to choose, click outside to close
	colors: tui.List_Model
	tui.list_model_init(&colors, {"Red", "Green", "Blue"})
	defer tui.list_model_destroy(&colors)
	h: Harness
	harness_init(&h, 60, 20)
	defer harness_destroy(&h)
	app, be := &h.app, &h.be
	cb := tui.new_combo_box(&colors)
	cb.id = 52
	combo_pane(&h, cb)

	r := cb.rect
	click_at(be, r.x + r.w - 2, r.y) // the drop-down button
	pump(app)
	testing.expect(t, cb.open)
	pr := tui.combo_box_popup_rect(cb, app.desktop.rect)
	click_at(be, pr.x + 2, pr.y + 1) // Green
	evs := pump(app)
	testing.expect(t, !cb.open)
	testing.expect_value(t, colors.selected, 1)
	testing.expect(t, saw(evs, .Activated, 52))

	click_at(be, r.x + r.w - 2, r.y) // open again
	pump(app)
	testing.expect(t, cb.open)
	click_at(be, 0, 19) // outside: closes, selection unchanged
	pump(app)
	testing.expect(t, !cb.open)
	testing.expect_value(t, colors.selected, 1)
}

@(test)
test_combo_box_in_dialog :: proc(t: ^testing.T) {
	// Esc closes the list first, a second Esc cancels the dialog
	colors: tui.List_Model
	tui.list_model_init(&colors, {"Red", "Green"})
	defer tui.list_model_destroy(&colors)
	h: Harness
	harness_init(&h, 60, 20)
	defer harness_destroy(&h)
	app, be := &h.app, &h.be
	cb := tui.new_combo_box(&colors)
	dlg := tui.new_dialog("Pick", cb)
	defer tui.widget_destroy(dlg)
	tui.dialog_add_button(dlg, "~O~K", tui.ID_OK, true)
	tui.app_show(app, dlg)
	pump(app)
	tui.app_draw(app)

	tui.test_backend_feed(be, "\x1b[B") // open
	pump(app)
	tui.test_backend_feed(be, "\x1b")
	pump(app)
	pump(app)
	testing.expect(t, !cb.open)
	testing.expect(t, !dlg.done)

	tui.test_backend_feed(be, "\x1b")
	pump(app)
	pump(app)
	testing.expect(t, dlg.done && dlg.result == tui.ID_CANCEL)
}

@(test)
test_plain_styled_label :: proc(t: ^testing.T) {
	h: Harness
	harness_init(&h, 40, 10)
	defer harness_destroy(&h)
	app := &h.app

	msg: tui.Text_Model
	tui.text_model_init(&msg, "path: ~/~backup~")
	defer tui.text_model_destroy(&msg)

	lbl := tui.new_label(&msg)
	lbl.plain = true
	lbl.stretch = true
	lbl.has_style = true
	lbl.style = tui.app_theme(app).error
	tui.desktop_set_root(app.desktop, tui.new_pane("Test", lbl))
	tui.app_draw(app)

	s := screen_text(app)
	testing.expect(t, strings.contains(s, "path: ~/~backup~"))
	// Background style fills the entire label rectangle, including trailing
	// cells.
	last_x := tui.rect_right(lbl.rect) - 1
	testing.expect_value(
		t,
		tui.canvas_get(&app.canvas, last_x, lbl.rect.y).style,
		tui.app_theme(app).error,
	)
}

@(test)
test_password_blocks_clipboard :: proc(t: ^testing.T) {
	pw: tui.Text_Model
	tui.text_model_init(&pw, "topsecret")
	defer tui.text_model_destroy(&pw)
	h: Harness
	harness_init(&h, 50, 12)
	defer harness_destroy(&h)
	app, be := &h.app, &h.be

	ti := tui.new_text_input(&pw)
	ti.password = true
	tui.desktop_set_root(app.desktop, tui.new_pane("Auth", ti))
	tui.app_focus(app, ti)
	tui.app_draw(app)

	// Select all and try Ctrl+X: must not cut or copy to clipboard.
	tui.test_backend_feed(be, "\x01\x18")
	pump(app)
	testing.expect_value(t, pw.text, "topsecret")
	testing.expect_value(t, app.ctx.clipboard, "")

	// Ctrl+C on selected password must not copy to clipboard (instead quits).
	tui.test_backend_feed(be, "\x01\x03")
	_, ok := tui.app_poll(app, 0)
	testing.expect(t, ok) // Ctrl+A
	ev, ok2 := tui.app_poll(app, 0)
	testing.expect(t, !ok2 && ev.kind == .Quit)
	testing.expect_value(t, app.ctx.clipboard, "")
}

@(test)
test_list_box_no_typeahead_and_width :: proc(t: ^testing.T) {
	items: tui.List_Model
	tui.list_model_init(&items, {"alpha", "bravo", "charlie", "delta", "echo"})
	defer tui.list_model_destroy(&items)
	h: Harness
	harness_init(&h, 30, 6)
	defer harness_destroy(&h)
	app, be := &h.app, &h.be

	lb := tui.new_list_box(&items)
	lb.no_typeahead = true
	pane := tui.new_pane("List", lb)
	pane.pad_x = 0
	tui.desktop_set_root(app.desktop, pane)
	tui.app_focus(app, lb)
	tui.app_draw(app)

	// Pane inner rect is 28x4, 5 items > 4 rows -> scrollbar is visible.
	testing.expect(t, tui.list_box_has_scrollbar(lb))
	testing.expect_value(t, tui.list_box_content_width(lb), lb.rect.w - 2)

	// Typing 'd' must not jump to "delta" and must arrive unhandled.
	tui.test_backend_feed(be, "d")
	evs := pump(app)
	testing.expect_value(t, items.selected, 0)
	testing.expect(t, len(evs) == 1 && evs[0].kind == .Key && !evs[0].handled)
}

@(test)
test_app_drain_input :: proc(t: ^testing.T) {
	h: Harness
	harness_init(&h, 40, 10)
	defer harness_destroy(&h)
	app, be := &h.app, &h.be

	tui.test_backend_feed(be, "abc")
	tui.app_post(app, tui.event_key({key = .Character, ch = 'x'}))
	tui.test_backend_resize(be, 50, 15)
	testing.expect(t, !tui.app_drain_input(app))
	testing.expect_value(t, tui.app_screen_size(app), tui.Size{50, 15})
	// Only the resize event remains; stale keys were discarded.
	evs := pump(app)
	testing.expect(t, len(evs) == 1 && evs[0].kind == .Resize)

	// Ctrl-C (0x03) during blocking work returns true and posts .Quit.
	tui.test_backend_feed(be, "m\x03u")
	testing.expect(t, tui.app_drain_input(app))
	ev, ok := tui.app_poll(app, 0)
	testing.expect(t, !ok && ev.kind == .Quit)
}

@(test)
test_menu_and_dialog_shadows_preserve_text :: proc(t: ^testing.T) {
	items: tui.List_Model
	rows := [10]string{}
	for &r in rows {
		r = "0123456789abcdefghijklmnopqrstuvwxyz"
	}
	tui.list_model_init(&items, rows[:])
	defer tui.list_model_destroy(&items)

	dark_themes := [?]proc() -> tui.Theme {
		tui.midnight,
		tui.gruvbox_dark,
		tui.catppuccin_mocha,
		tui.nord,
	}
	for make_theme in dark_themes {
		th := make_theme()
		h: Harness
		harness_init(&h, 40, 14, th)
		defer harness_destroy(&h)
		app, be := &h.app, &h.be

		pane := tui.new_pane("Bg", tui.new_list_box(&items))
		pane.pad_x = 0
		tui.desktop_set_root(app.desktop, pane)
		tui.desktop_set_menu(
			app.desktop,
			tui.new_menu_bar(
				{
					{
						"~F~ile",
						{{text = "~O~pen", id = 1}, {text = "~Q~uit", id = 2}},
					},
				},
			),
		)
		tui.app_draw(app)
		before := make([]rune, len(app.canvas.cells), context.temp_allocator)
		for cell, i in app.canvas.cells {
			before[i] = cell.ch
		}

		// Open menu popup (pr = {1, 1, 8, 4}): shadow preserves text.
		tui.test_backend_feed(be, "\x1bf")
		pump(app)
		tui.app_draw(app)
		pr := tui.Rect{1, 1, 8, 4}
		right_chars, bottom_chars := 0, 0
		for y in pr.y + 1 ..< tui.rect_bottom(pr) + 1 {
			for x in tui.rect_right(pr) ..< tui.rect_right(pr) + 2 {
				cell := tui.canvas_get(&app.canvas, x, y)
				orig := before[y * app.canvas.width + x]
				testing.expect_value(t, cell.ch, orig)
				testing.expect_value(t, cell.style, th.shadow)
				if cell.ch != ' ' {
					right_chars += 1
				}
			}
		}
		for x in pr.x + 2 ..< tui.rect_right(pr) + 2 {
			y := tui.rect_bottom(pr)
			cell := tui.canvas_get(&app.canvas, x, y)
			orig := before[y * app.canvas.width + x]
			testing.expect_value(t, cell.ch, orig)
			testing.expect_value(t, cell.style, th.shadow)
			if cell.ch != ' ' {
				bottom_chars += 1
			}
		}
		testing.expect(t, right_chars > 0 && bottom_chars > 0)

		// Modal dialog shadow also preserves underlying text.
		dlg := tui.new_dialog("Info", tui.new_label("Hello"))
		defer tui.widget_destroy(dlg)
		tui.dialog_add_button(dlg, "~O~K", tui.ID_OK, true)
		tui.app_show(app, dlg)
		tui.app_draw(app)
		dr := dlg.rect
		d_chars := 0
		for y in dr.y + 1 ..< tui.rect_bottom(dr) + 1 {
			for x in tui.rect_right(dr) ..< tui.rect_right(dr) + 2 {
				cell := tui.canvas_get(&app.canvas, x, y)
				orig := before[y * app.canvas.width + x]
				testing.expect_value(t, cell.ch, orig)
				testing.expect_value(t, cell.style, th.shadow)
				if cell.ch != ' ' {
					d_chars += 1
				}
			}
		}
		testing.expect(t, d_chars > 0)
		tui.app_close_dialog(app, tui.ID_OK)
	}
}

@(test)
test_dialog_validation :: proc(t: ^testing.T) {
	// A non-closing OK button lets the application reject the input, show
	// an error line and keep the dialog open.
	for make_theme in tui.BUILTIN_THEMES {
		theme := make_theme()
		testing.expectf(t, theme.error != {}, "%s: no error style", theme.name)
	}

	value, error: tui.Text_Model
	tui.text_model_init(&value, "12")
	defer tui.text_model_destroy(&value)
	tui.text_model_init(&error)
	defer tui.text_model_destroy(&error)
	h: Harness
	harness_init(&h, 50, 14)
	defer harness_destroy(&h)
	app, be := &h.app, &h.be

	input := tui.new_text_input(&value)
	lbl := tui.new_label(&error)
	lbl.plain = true
	lbl.has_style = true
	lbl.style = tui.app_theme(app).error
	body := tui.vbox(0)
	tui.add(body, input)
	tui.add(body, lbl)
	dlg := tui.new_dialog("Check", body)
	defer tui.widget_destroy(dlg)
	tui.dialog_add_button(dlg, "~O~K", tui.ID_OK, true, false)
	tui.dialog_add_button(dlg, "~C~ancel", tui.ID_CANCEL)
	tui.app_show(app, dlg)
	pump(app)
	before := dlg.rect

	// Enter only reports the default button; the dialog stays open.
	tui.test_backend_feed(be, "\r")
	testing.expect(t, saw(pump(app), .Activated, tui.ID_OK))
	testing.expect(t, !dlg.done)
	tui.text_model_set(&error, "Out of range")
	tui.app_draw(app)
	testing.expect(t, strings.contains(screen_text(app), "Out of range"))
	testing.expect_value(
		t,
		tui.canvas_get(&app.canvas, lbl.rect.x, lbl.rect.y).style,
		tui.app_theme(app).error,
	)
	testing.expect_value(t, dlg.rect, before) // the error row was reserved

	// Correct the value: the application accepts it and closes the dialog.
	tui.test_backend_feed(be, "\x7f\r")
	testing.expect(t, saw(pump(app), .Activated, tui.ID_OK))
	testing.expect_value(t, value.text, "1")
	tui.app_close_dialog(app, tui.ID_OK)
	testing.expect(t, saw(pump(app), .Dialog_Closed, tui.ID_OK))
	testing.expect(t, dlg.done)
	testing.expect_value(t, dlg.result, tui.ID_OK)
}
