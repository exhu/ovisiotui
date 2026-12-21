package ovisiotui

// Application: backend, event loop, drawing and modal helpers.

import "base:runtime"
import "core:strings"
import "core:time"

// The application. Initialise it in place with `app_init` and do not move
// it afterwards (the context and backend point into it):
//
//	app: tui.App
//	tui.app_init(&app)
//	defer tui.app_destroy(&app)
App :: struct {
	backend:        Backend,
	ansi:           Ansi_Backend, // used when no backend is given
	canvas:         Canvas,
	flusher:        Flusher,
	parser:         Input_Parser,
	queue:          Event_Queue,
	ctx:            Context,
	// The desktop (tiled root, menu, status bar, modal). Owned.
	desktop:        ^Desktop,
	allocator:      runtime.Allocator,
	// Per-frame scratch memory, installed as context.temp_allocator while
	// the library draws and dispatches. The caller's temp allocator is
	// never freed by the library.
	scratch:        runtime.Arena,
	out:            strings.Builder,
	parsed:         [dynamic]Event,
	is_open:        bool,
	quitting:       bool,
	last_press:     time.Tick,
	last_press_pos: Point,
}

// Create an application on the real terminal (or on `backend`, e.g. a
// Test_Backend) and enter raw / alternate screen mode.
app_init :: proc(
	app: ^App,
	backend: Maybe(Backend) = nil,
	theme: Maybe(Theme) = nil,
	allocator := context.allocator,
) {
	app.allocator = allocator
	if be, ok := backend.?; ok {
		app.backend = be
	} else {
		app.backend = ansi_backend(&app.ansi)
	}
	queue_init(&app.queue, allocator)
	parser_init(&app.parser, allocator)
	flusher_init(&app.flusher, allocator)
	app.flusher.true_color = ansi_true_color_supported()
	_ = runtime.arena_init(&app.scratch, 0, allocator) // allocates lazily
	app.out = strings.builder_make(allocator)
	app.parsed = make([dynamic]Event, allocator)
	app.ctx = {
		theme     = theme.? or_else turbo_vision(),
		queue     = &app.queue,
		allocator = allocator,
	}
	app.desktop = new_desktop(allocator)
	s := backend_size(app.backend)
	canvas_init(&app.canvas, s.w, s.h, allocator)
	app.last_press_pos = {-1, -1}
	backend_enter(app.backend)
	app.is_open = true
}

// Restore the terminal. Safe to call more than once; also done by
// `app_destroy`.
app_close :: proc(app: ^App) {
	if !app.is_open {
		return
	}
	app.is_open = false
	backend_leave(app.backend)
}

// Restore the terminal and free everything the App owns, including the
// desktop's root, menu and status bar (not a dialog still shown).
app_destroy :: proc(app: ^App) {
	app_close(app)
	widget_destroy(app.desktop)
	canvas_destroy(&app.canvas)
	flusher_destroy(&app.flusher)
	parser_destroy(&app.parser)
	queue_destroy(&app.queue)
	strings.builder_destroy(&app.out)
	delete(app.parsed)
	delete(app.ctx.clipboard, app.allocator)
	runtime.arena_destroy(&app.scratch)
	app^ = {}
}

app_theme :: proc(app: ^App) -> Theme {
	return app.ctx.theme
}

// Switch the theme at runtime (forces a full redraw).
app_set_theme :: proc(app: ^App, t: Theme) {
	app.ctx.theme = t
	flusher_invalidate(&app.flusher)
}

app_screen_size :: proc(app: ^App) -> Size {
	return {app.canvas.width, app.canvas.height}
}

// Post an event into the queue (e.g. a custom timer).
app_post :: proc(app: ^App, e: Event) {
	queue_post(&app.queue, e)
}

// True if quit has been requested by the app or the backend (SIGTERM/SIGHUP).
app_quit_requested :: proc(app: ^App) -> bool {
	return app.quitting || backend_quit_requested(app.backend)
}

// Drain pending input while running blocking work (e.g. a subprocess).
// Handles terminal resizes, discards stale key/mouse events, and returns
// true (posting .Quit) if Ctrl-C (0x03) or a termination signal arrived.
app_drain_input :: proc(app: ^App) -> bool {
	quit := app_quit_requested(app)
	if backend_take_resize(app.backend) {
		s := backend_size(app.backend)
		canvas_resize(&app.canvas, s.w, s.h)
		flusher_invalidate(&app.flusher)
		queue_post(&app.queue, event_resize(s))
	}
	for {
		data := backend_read(app.backend, 0)
		if len(data) == 0 {
			break
		}
		for b in data {
			if b == 3 {
				quit = true
			}
		}
	}
	clear(&app.parser.buf)
	n := queue_len(&app.queue)
	has_quit := false
	for _ in 0 ..< n {
		e := queue_pop(&app.queue)
		#partial switch e.kind {
		case .Quit:
			has_quit = true
			quit = true
			queue_post(&app.queue, e)
		case .Resize:
			queue_post(&app.queue, e)
		}
	}
	if quit && !has_quit {
		queue_post(&app.queue, event_of(.Quit))
	}
	return quit
}

// Show a non-blocking modal dialog. Dialogs form a stack: a dialog shown
// while another one is open is placed on top of it (the one underneath is
// hidden, not cancelled) and, when it closes, the one underneath is shown
// again with its state and focus as before. So a dialog may open another
// one (e.g. a file dialog from a settings dialog), but dialogs must be
// closed in the reverse order of showing, and a dialog must be closed
// before its owner destroys it.
//
// Its closing is reported as a `Dialog_Closed` event (with `dialog` set)
// and in `d.done` / `d.result`. The caller keeps ownership of `d` and
// destroys it after it closed. Returns false, showing nothing, if the
// stack is full (MAX_MODALS).
app_show :: proc(app: ^App, d: ^Dialog) -> bool {
	return desktop_show(&app.ctx, app.desktop, d)
}

// Close the top modal dialog from application code.
app_close_dialog :: proc(app: ^App, result: int) {
	ctx_close_dialog(&app.ctx, result)
	if dlg, r := desktop_take_close(&app.ctx, app.desktop); dlg != nil {
		queue_post(&app.queue, event_dialog_closed(dlg, r))
	}
}

// Focus a widget (e.g. after showing a dialog).
app_focus :: proc(app: ^App, w: ^Widget) {
	ctx_focus(&app.ctx, w)
}

// Lay out and render the current state.
app_draw :: proc(app: ^App) {
	context.temp_allocator = runtime.arena_allocator(&app.scratch)
	defer runtime.arena_free_all(&app.scratch)

	ctx := &app.ctx
	ctx.cursor_visible = false
	r := Rect{0, 0, app.canvas.width, app.canvas.height}
	// Twice: a dialog's size can depend on the arrangement of its content.
	widget_arrange(ctx, app.desktop, r)
	widget_arrange(ctx, app.desktop, r)
	canvas_fill(&app.canvas, r, ' ', {})
	widget_draw(&app.canvas, ctx, app.desktop)
	strings.builder_reset(&app.out)
	flusher_flush(&app.flusher, &app.canvas, &app.out)
	if ctx.cursor_visible {
		write_cursor_pos(&app.out, ctx.cursor.x, ctx.cursor.y)
		strings.write_string(&app.out, "\x1b[?25h")
	} else {
		strings.write_string(&app.out, "\x1b[?25l")
	}
	backend_write(app.backend, strings.to_string(app.out))
}

// Pull the next event; `ok` is false when the application should quit (the
// returned event is then the `Quit` event). `timeout_ms` < 0 blocks;
// otherwise a `Timer` event is returned when it elapses. Usable as an
// iterator: `for ev in tui.app_poll(&app) { ... }`.
app_poll :: proc(app: ^App, timeout_ms := -1) -> (ev: Event, ok: bool) {
	if app.quitting {
		return event_of(.Quit), false
	}
	for {
		if !queue_empty(&app.queue) {
			ev = queue_pop(&app.queue)
			process(app, &ev)
			if ev.kind == .Quit {
				app.quitting = true
				return ev, false
			}
			return ev, true
		}
		app_draw(app)
		if backend_quit_requested(app.backend) {
			queue_post(&app.queue, event_of(.Quit))
			continue
		}
		pending := parser_pending(&app.parser)
		data := backend_read(app.backend, pending ? 25 : timeout_ms)
		if backend_take_resize(app.backend) {
			s := backend_size(app.backend)
			canvas_resize(&app.canvas, s.w, s.h)
			flusher_invalidate(&app.flusher)
			queue_post(&app.queue, event_resize(s))
		}
		clear(&app.parsed)
		if len(data) > 0 {
			parser_feed(&app.parser, data, &app.parsed)
		} else if pending {
			parser_flush_pending(&app.parser, &app.parsed)
		} else if timeout_ms >= 0 && queue_empty(&app.queue) {
			return event_of(.Timer), true
		}
		for e in app.parsed {
			queue_post(&app.queue, e)
		}
	}
}

@(private = "file")
DOUBLE_CLICK :: 400 * time.Millisecond

@(private = "file")
process :: proc(app: ^App, ev: ^Event) {
	context.temp_allocator = runtime.arena_allocator(&app.scratch)
	defer runtime.arena_free_all(&app.scratch)

	if ev.kind == .Mouse && ev.mouse.kind == .Press {
		now := time.tick_now()
		pos := Point{ev.mouse.x, ev.mouse.y}
		if app.last_press_pos == pos &&
		   app.last_press != {} &&
		   time.tick_diff(app.last_press, now) < DOUBLE_CLICK {
			ev.mouse.clicks = 2
			app.last_press = {}
		} else {
			app.last_press = now
		}
		app.last_press_pos = pos
	}
	desktop_dispatch(&app.ctx, app.desktop, ev)
	if dlg, r := desktop_take_close(&app.ctx, app.desktop); dlg != nil {
		queue_post(&app.queue, event_dialog_closed(dlg, r))
	}
	// Ctrl-C that no widget used (e.g. as copy) quits.
	if ev.kind == .Key && !ev.handled && key_is_char(ev.key, 'c', {.Ctrl}) {
		ev.kind = .Quit
	}
}

// Run a dialog modally in a nested loop; returns the id of the button
// pressed (ID_CANCEL on Esc or quit). On quit the `Quit` event is posted
// again for the outer loop. The caller keeps ownership of `d`.
app_run_modal :: proc(app: ^App, d: ^Dialog) -> int {
	if !app_show(app, d) {
		return ID_CANCEL
	}
	for !d.done {
		if _, ok := app_poll(app); !ok {
			app_abort_modal(app, d)
			return ID_CANCEL
		}
	}
	return d.result
}

// For custom modal loops: call when `app_poll` returned false (Quit) while
// `d` is shown. Takes the dialog off the desktop (its owner is about to
// destroy it), marks it cancelled and posts `Quit` again for the outer loop.
// Dialogs above `d` on the stack (not expected: nested loops close them
// first) are removed too.
app_abort_modal :: proc(app: ^App, d: ^Dialog) {
	desktop_remove_modal(&app.ctx, app.desktop, d)
	d.done = true
	d.result = ID_CANCEL
	queue_post(&app.queue, event_of(.Quit))
	app.quitting = false
}

// Message box with buttons ("~O~K", ...); returns the id of the chosen
// button: `ids[i]` if given, else the 1-based button index.
app_message_box :: proc(
	app: ^App,
	title, text: string,
	buttons: []string = {"~O~K"},
	ids: []int = nil,
) -> int {
	lbl := new_label(text, nil, app.allocator)
	lbl.plain = true
	d := new_dialog(title, lbl, app.allocator)
	defer widget_destroy(d)
	for b, i in buttons {
		dialog_add_button(d, b, i < len(ids) ? ids[i] : i + 1)
	}
	return app_run_modal(app, d)
}

// Prompt for a line of text. On OK returns the entered text, allocated
// with `allocator`, and true.
app_input_box :: proc(
	app: ^App,
	title, prompt: string,
	initial := "",
	allocator := context.allocator,
) -> (
	value: string,
	ok: bool,
) {
	model: Text_Model
	text_model_init(&model, initial, app.allocator)
	defer text_model_destroy(&model)
	input := new_text_input(&model, app.allocator)
	input.pref_width = 40
	body := vbox(0, app.allocator)
	box_add(body, new_label(prompt, input, app.allocator))
	box_add(body, input)
	d := new_dialog(title, body, app.allocator)
	defer widget_destroy(d)
	dialog_add_button(d, "~O~K", ID_OK, true)
	dialog_add_button(d, "~C~ancel", ID_CANCEL)
	if app_run_modal(app, d) != ID_OK {
		return "", false
	}
	return strings.clone(model.text, allocator), true
}
