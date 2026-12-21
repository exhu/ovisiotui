// Interactive preview tool for ovisiotui JSON UI descriptions: loads a file,
// shows it live, reloads it on save, and inspects its models and events.
// Run: make run-ui_preview ARGS=examples/json_app.json
package ui_preview

import tui "../.."
import ui "../../json_ui"
import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"

PV_OPEN :: 900_001
PV_RELOAD :: 900_002
PV_TOGGLE_WATCH :: 900_003
PV_EXIT :: 900_004
PV_INSPECTOR :: 900_005
PV_DIALOGS :: 900_006
PV_REOPEN_DIALOG :: 900_007
PV_RAW_MODE :: 900_008
PV_CYCLE_THEME :: 900_009
PV_THEME_BASE :: 900_100
PV_SHORTCUTS :: 900_200
PV_ABOUT :: 900_201
PV_PICK_LIST :: 900_300

THEME_LABELS := [?]string {
	"~T~urbo Vision",
	"Turbo Vision (~A~SCII)",
	"~M~onochrome",
	"Mi~d~night",
	"~G~ruvbox Dark",
	"~C~atppuccin Mocha",
	"~N~ord",
	"~S~olarized Light",
	"Am~b~er CRT",
}

MAX_EVENTS :: 12

Preview :: struct {
	app:            ^tui.App,
	themes:         [len(tui.BUILTIN_THEMES)]tui.Theme,
	theme_idx:      int,
	theme_pinned:   bool,
	auto_reload:    bool,
	show_inspector: bool,
	raw_mode:       bool,
	file_path:      string, // owned
	doc:            ^ui.Document,
	load_error:     string, // owned
	mtime:          time.Time,
	has_mtime:      bool,
	last_event:     string, // points into event_log
	event_log:      [dynamic]string, // owned strings
	seen_versions:  map[string]tui.Model_Version, // owned keys
	reload_count:   int,
	status_info:    tui.Text_Model,
	inspector_text: tui.Text_Model,
	dialog_status:  tui.Text_Model,
	// Owned by the preview, attached to the desktop only when shown.
	inspector:      ^tui.Pane,
	// What rebuild attached, so teardown can give the document its widgets
	// back before destroying the preview's own ones.
	split:          ^tui.Split, // preview body | inspector
	wrapper:        ^tui.Pane, // a preview pane around doc.root
	doc_root_shown: ^tui.Widget, // doc.root shown directly (Pane or Split)
	raw_attached:   bool, // the desktop shows the document's menu/status
}

clip :: proc(s: string, max_len := 32) -> string {
	flat, _ := strings.replace_all(s, "\n", "\\n", context.temp_allocator)
	flat, _ = strings.remove_all(flat, "\r", context.temp_allocator)
	if len(flat) <= max_len {
		return flat
	}
	return fmt.tprintf("%s...", flat[:max_len - 3])
}

format_model :: proc(m: tui.Model) -> string {
	switch v in m {
	case ^tui.Text_Model:
		return fmt.tprintf("Text v%d = %q", v.version, clip(v.text))
	case ^tui.Bool_Model:
		return fmt.tprintf("Bool v%d = %v", v.version, v.value)
	case ^tui.Choice_Model:
		return fmt.tprintf("Choice v%d = %d", v.version, v.selected)
	case ^tui.List_Model:
		n := tui.list_model_len(v)
		return fmt.tprintf(
			"List v%d = [%d/%d] %q",
			v.version,
			n > 0 ? v.selected + 1 : 0,
			n,
			clip(tui.list_model_current(v), 18),
		)
	case ^tui.Progress_Model:
		lbl := ""
		if v.label != "" {
			lbl = fmt.tprintf("(%s)", clip(v.label, 14))
		}
		pct := int(v.value * 100 + 0.5)
		return fmt.tprintf("Prog v%d = %d%% %s", v.version, pct, lbl)
	case ^tui.Action_Model:
		return fmt.tprintf("Action v%d = count %d", v.version, v.count)
	}
	return "nil"
}

kind_name :: proc(k: ui.Kind) -> string {
	switch k {
	case .Widget:
		return "widget"
	case .Dialog:
		return "dialog"
	case .Desktop:
		return "desktop"
	}
	return "?"
}

print_usage :: proc() {
	fmt.println("Usage: ui_preview [options] [file.json]")
	fmt.println("Options:")
	fmt.println(
		"  --theme=<name>   Initial theme (turboVision, turboVisionAscii,",
	)
	fmt.println(
		"                   monochrome, midnight, gruvboxDark, " +
		"catppuccinMocha,",
	)
	fmt.println("                   nord, solarizedLight, amberCrt)")
	fmt.println("  --no-watch       Do not reload when the file changes")
	fmt.println("  -h, --help       Show this help")
}

main :: proc() {
	context.allocator = tui.memcheck_begin()

	p: Preview
	p.auto_reload = true
	builtin := tui.BUILTIN_THEMES
	for make_theme, i in builtin {
		p.themes[i] = make_theme()
	}
	path := ""
	for a in os.args[1:] {
		switch {
		case a == "-h" || a == "--help":
			print_usage()
			return
		case a == "--no-watch":
			p.auto_reload = false
		case strings.has_prefix(a, "--theme="):
			t, ok := tui.theme_by_name(a[len("--theme="):])
			if !ok {
				fmt.eprintln("Unknown theme:", a[len("--theme="):])
				os.exit(2)
			}
			for th, i in p.themes {
				if th.name == t.name {
					p.theme_idx = i
				}
			}
			p.theme_pinned = true
		case path == "":
			path = a
		}
	}

	tui.text_model_init(&p.status_info)
	tui.text_model_init(&p.inspector_text)
	tui.text_model_init(&p.dialog_status)
	defer {
		tui.text_model_destroy(&p.status_info)
		tui.text_model_destroy(&p.inspector_text)
		tui.text_model_destroy(&p.dialog_status)
	}

	app: tui.App
	tui.app_init(&app, nil, p.themes[p.theme_idx])
	defer tui.app_destroy(&app)
	p.app = &app

	area := tui.new_text_area(&p.inspector_text)
	area.read_only = true
	p.inspector = tui.new_pane("Inspector (F2)", area)
	defer preview_destroy(&p)

	if path != "" {
		load(&p, path, false)
	} else {
		rebuild(&p)
	}
	run(&p)
}

// Free everything the preview owns (the App is destroyed after this).
preview_destroy :: proc(p: ^Preview) {
	if tui.desktop_modal(p.app.desktop) != nil {
		tui.app_close_dialog(p.app, tui.ID_CANCEL)
	}
	teardown(p)
	tui.widget_destroy(p.inspector)
	ui.destroy(p.doc)
	delete(p.file_path)
	delete(p.load_error)
	clear_events(p)
	delete(p.event_log)
	clear_seen(p)
	delete(p.seen_versions)
}

clear_events :: proc(p: ^Preview) {
	for s in p.event_log {
		delete(s)
	}
	clear(&p.event_log)
	p.last_event = ""
}

clear_seen :: proc(p: ^Preview) {
	for k in p.seen_versions {
		delete(k)
	}
	clear(&p.seen_versions)
}

push_event :: proc(p: ^Preview, line: string) {
	if len(p.event_log) == MAX_EVENTS {
		delete(p.event_log[0])
		ordered_remove(&p.event_log, 0)
	}
	append(&p.event_log, strings.clone(line))
	p.last_event = p.event_log[len(p.event_log) - 1]
}

set_seen :: proc(p: ^Preview, name: string, version: tui.Model_Version) {
	if _, ok := p.seen_versions[name]; ok {
		p.seen_versions[name] = version
	} else {
		p.seen_versions[strings.clone(name)] = version
	}
}

doc_ok :: proc(p: ^Preview) -> bool {
	return p.doc != nil && p.load_error == ""
}

// ----------------------------------------------------------- chrome --

build_menu :: proc(p: ^Preview) -> ^tui.Menu_Bar {
	theme_items: [len(tui.BUILTIN_THEMES)]tui.Menu_Item
	for t, i in p.themes {
		label := i < len(THEME_LABELS) ? THEME_LABELS[i] : t.name
		theme_items[i] = {
			text = label,
			id   = PV_THEME_BASE + i,
		}
	}
	file_items := [?]tui.Menu_Item {
		{text = "~O~pen JSON...", id = PV_OPEN, shortcut = "F3"},
		{text = "~R~eload", id = PV_RELOAD, shortcut = "F5"},
		{
			text = p.auto_reload ? "Auto-re~l~oad [x]" : "Auto-re~l~oad [ ]",
			id = PV_TOGGLE_WATCH,
		},
		tui.MENU_SEPARATOR,
		{text = "E~x~it", id = PV_EXIT, shortcut = "Alt+X"},
	}
	preview_items := [?]tui.Menu_Item {
		{
			text = p.show_inspector ? "Hide ~I~nspector" : "Show ~I~nspector",
			id = PV_INSPECTOR,
			shortcut = "F2",
		},
		{text = "Launch ~D~ialog...", id = PV_DIALOGS, shortcut = "F7"},
		{text = "Re-open ~M~odal", id = PV_REOPEN_DIALOG, shortcut = "F8"},
		tui.MENU_SEPARATOR,
		{text = "Toggle ~R~aw Chrome", id = PV_RAW_MODE, shortcut = "F12"},
	}
	help_items := [?]tui.Menu_Item {
		{text = "~S~hortcuts", id = PV_SHORTCUTS},
		{text = "~A~bout", id = PV_ABOUT},
	}
	return tui.new_menu_bar(
		{
			{"~F~ile", file_items[:]},
			{"~P~review", preview_items[:]},
			{"~T~heme", theme_items[:]},
			{"~H~elp", help_items[:]},
		},
	)
}

build_status :: proc(p: ^Preview) -> ^tui.Status_Bar {
	sb := tui.new_status_bar(
		{
			{"~F2~ Inspect", .F2, PV_INSPECTOR},
			{"~F3~ Open", .F3, PV_OPEN},
			{"~F4~ Theme", .F4, PV_CYCLE_THEME},
			{"~F5~ Reload", .F5, PV_RELOAD},
			{"~F7~ Dialogs", .F7, PV_DIALOGS},
			{"~F10~ Menu", .None, 0},
		},
	)
	sb.info = &p.status_info
	return sb
}

update_status_info :: proc(p: ^Preview) {
	f := p.file_path != "" ? os.base(p.file_path) : "(none)"
	ev :=
		p.last_event != "" ? fmt.tprintf(" | %s", clip(p.last_event, 22)) : ""
	tui.text_model_set(
		&p.status_info,
		fmt.tprintf(
			"%s [%s] %s%s ",
			f,
			p.auto_reload ? "W" : "-",
			p.themes[p.theme_idx].name,
			ev,
		),
	)
}

update_inspector :: proc(p: ^Preview) {
	b := strings.builder_make(context.temp_allocator)
	defer tui.text_model_set(&p.inspector_text, strings.to_string(b))
	fmt.sbprintf(
		&b,
		"File:   %s\n",
		p.file_path != "" ? p.file_path : "(none)",
	)
	fmt.sbprintf(&b, "Theme:  %s\n", p.themes[p.theme_idx].name)
	fmt.sbprintf(
		&b,
		"Watch:  %s (reloads: %d)\n",
		p.auto_reload ? "on" : "off",
		p.reload_count,
	)
	if p.load_error != "" {
		fmt.sbprintf(&b, "\nERROR:\n%s\n", p.load_error)
		return
	}
	doc := p.doc
	if doc == nil {
		strings.write_string(&b, "\nPress F3 to open a JSON file.\n")
		return
	}
	fmt.sbprintf(&b, "Kind:   %s\n", kind_name(doc.kind))
	if doc.kind == .Desktop && (doc.menu != nil || doc.status != nil) {
		strings.write_string(&b, "Chrome: JSON menu/status (F12 raw)\n")
	}

	models := ui.model_names(doc)
	fmt.sbprintf(&b, "\nModels (%d):\n", len(models))
	if len(models) == 0 {
		strings.write_string(&b, "  (none)\n")
	}
	for name in models {
		m, _ := ui.model(doc, name)
		fmt.sbprintf(&b, "  %s: %s\n", name, format_model(m))
		set_seen(p, name, tui.model_version(m))
	}

	if dialogs := ui.dialog_names(doc); len(dialogs) > 0 {
		fmt.sbprintf(&b, "\nDialogs (%d, F7):\n", len(dialogs))
		for name in dialogs {
			fmt.sbprintf(&b, "  %s\n", name)
		}
	}
	if widgets := ui.widget_names(doc); len(widgets) > 0 {
		fmt.sbprintf(&b, "\nNamed Widgets (%d):\n", len(widgets))
		for name in widgets {
			fmt.sbprintf(&b, "  %s\n", name)
		}
	}

	strings.write_string(&b, "\nRecent Events:\n")
	if len(p.event_log) == 0 {
		strings.write_string(&b, "  (none)\n")
	}
	#reverse for line in p.event_log {
		fmt.sbprintf(&b, "  %s\n", line)
	}
}

// ------------------------------------------------------ desktop tree --

HELP_TEXT :: `No JSON UI loaded.

  F3         Open a JSON file
  F2         Toggle live model/event inspector
  F4         Cycle theme
  F5         Reload file (auto-reloads on save)
  F7         Launch a named dialog from JSON
  F12        Toggle raw JSON menu/status bar
  Alt+X      Exit`

// The preview body; records in `p` which parts belong to the document.
make_body :: proc(p: ^Preview) -> ^tui.Widget {
	name := os.base(p.file_path)
	if p.load_error != "" {
		ta := tui.new_text_area()
		tui.text_model_set(
			&ta.own_model,
			fmt.tprintf(
				"Failed to load JSON UI:\n\n%s\n\n" +
				"Fix the file and press F5 to reload%s",
				p.load_error,
				p.auto_reload ? " (or save to auto-reload)." : ".",
			),
		)
		ta.read_only = true
		return tui.new_pane(fmt.tprintf("JSON Error - %s", name), ta)
	}
	doc := p.doc
	if doc == nil {
		return tui.new_pane("ovisiotui JSON Preview", tui.new_label(HELP_TEXT))
	}
	if doc.kind == .Dialog {
		box := tui.vbox(1)
		tui.add(box, tui.new_label(&p.dialog_status))
		tui.add(box, tui.new_button("Re-~o~pen Dialog (F8)", PV_REOPEN_DIALOG))
		return tui.new_pane(fmt.tprintf("Dialog Preview - %s", name), box)
	}
	if doc.root == nil {
		return tui.new_pane(
			"Preview (empty root)",
			tui.new_label("(no root widget)"),
		)
	}
	#partial switch _ in doc.root.variant {
	case ^tui.Pane, ^tui.Split:
		p.doc_root_shown = doc.root
		return doc.root
	}
	p.wrapper = tui.new_pane(fmt.tprintf("Preview - %s", name), doc.root)
	return p.wrapper
}

// Take the preview tree off the desktop: the document gets its widgets
// back, the preview's own chrome is destroyed (the inspector is kept).
teardown :: proc(p: ^Preview) {
	d := p.app.desktop
	body := tui.desktop_take_root(d)
	if p.split != nil {
		kids := tui.split_take_children(p.split)
		tui.widget_destroy(p.split)
		p.split = nil
		body = kids[0]
	}
	if p.wrapper != nil {
		tui.pane_take_child(p.wrapper)
		p.wrapper = nil
	}
	if body != p.doc_root_shown {
		tui.widget_destroy(body)
	}
	p.doc_root_shown = nil
	if p.raw_attached {
		tui.desktop_take_menu(d)
		tui.desktop_take_status(d)
		p.raw_attached = false
	} else {
		tui.desktop_set_menu(d, nil)
		tui.desktop_set_status(d, nil)
	}
}

rebuild :: proc(p: ^Preview) {
	teardown(p)
	d := p.app.desktop
	body := make_body(p)
	if p.raw_mode && doc_ok(p) && p.doc.kind == .Desktop {
		tui.desktop_set_menu(d, p.doc.menu)
		tui.desktop_set_status(d, p.doc.status)
		tui.desktop_set_root(d, body)
		p.raw_attached = true
	} else {
		p.raw_mode = false
		tui.desktop_set_menu(d, build_menu(p))
		tui.desktop_set_status(d, build_status(p))
		if p.show_inspector {
			p.split = tui.new_split(true, body, p.inspector, 0.68)
			tui.desktop_set_root(d, p.split)
		} else {
			tui.desktop_set_root(d, body)
		}
	}
	update_status_info(p)
	update_inspector(p)
}

focus_initial :: proc(p: ^Preview) {
	if w := ui.widget(p.doc, p.doc.initial_focus); w != nil {
		tui.app_focus(p.app, w)
	}
}

show_standalone_dialog :: proc(p: ^Preview) {
	if !doc_ok(p) || p.doc.dialog == nil {
		return
	}
	tui.app_show(p.app, p.doc.dialog)
	focus_initial(p)
}

// ---------------------------------------------------------- loading --

load :: proc(p: ^Preview, path: string, is_reload: bool) {
	if tui.desktop_modal(p.app.desktop) != nil {
		tui.app_close_dialog(p.app, tui.ID_CANCEL)
	}
	// Give the old document its widgets back before destroying it.
	teardown(p)
	ui.destroy(p.doc)
	p.doc = nil
	if path != p.file_path {
		delete(p.file_path)
		p.file_path = strings.clone(path)
	}
	delete(p.load_error)
	p.load_error = ""
	clear_seen(p)

	mt, merr := os.modification_time_by_path(p.file_path)
	p.mtime, p.has_mtime = mt, merr == nil

	doc, err := ui.load_file(p.file_path)
	if msg, failed := err.?; failed {
		p.load_error = strings.clone(msg)
		p.raw_mode = false
	} else {
		p.doc = doc
		if is_reload {
			p.reload_count += 1
		} else {
			p.reload_count = 0
			clear_events(p)
		}
		if t, has := doc.theme.?; has && !p.theme_pinned && !is_reload {
			for th, i in p.themes {
				if th.name == t.name {
					p.theme_idx = i
					tui.app_set_theme(p.app, th)
				}
			}
		}
		title := doc.dialog != nil ? doc.dialog.title : ""
		tui.text_model_set(
			&p.dialog_status,
			fmt.tprintf(
				"Loaded dialog %q from %s.\n" +
				"Press F8 or click below to re-open.",
				title,
				os.base(p.file_path),
			),
		)
	}

	rebuild(p)
	if doc_ok(p) {
		if p.doc.kind == .Dialog {
			show_standalone_dialog(p)
		} else {
			focus_initial(p)
		}
	}
}

set_theme :: proc(p: ^Preview, idx: int) {
	p.theme_idx = idx % len(p.themes)
	p.theme_pinned = true
	tui.app_set_theme(p.app, p.themes[p.theme_idx])
	update_status_info(p)
	update_inspector(p)
}

// Let the user pick one of the document's named dialogs and run it.
launch_named_dialog :: proc(p: ^Preview) {
	if !doc_ok(p) {
		return
	}
	names := ui.dialog_names(p.doc, context.allocator)
	defer delete(names)
	if len(names) == 0 {
		tui.app_message_box(
			p.app,
			"Dialogs",
			"No named dialogs in this JSON file.",
		)
		return
	}
	lm: tui.List_Model
	tui.list_model_init(&lm, names)
	defer tui.list_model_destroy(&lm)
	lb := tui.new_list_box(&lm)
	lb.id = PV_PICK_LIST
	lb.pref_width = 30
	lb.pref_height = min(10, len(names) + 1)
	box := tui.vbox(0)
	tui.add(box, tui.new_label("Choose a ~d~ialog:", lb))
	tui.add(box, lb, 1)
	picker := tui.new_dialog("Named Dialogs", box)
	defer tui.widget_destroy(picker)
	tui.dialog_add_button(picker, "~O~pen", tui.ID_OK, true)
	tui.dialog_add_button(picker, "~C~ancel", tui.ID_CANCEL)

	tui.app_show(p.app, picker)
	tui.app_focus(p.app, lb)
	for !picker.done {
		ev, ok := tui.app_poll(p.app)
		if !ok {
			tui.app_abort_modal(p.app, picker)
			return
		}
		if ev.kind == .Activated && ev.id == PV_PICK_LIST {
			tui.app_close_dialog(p.app, tui.ID_OK)
		}
	}
	if picker.result != tui.ID_OK {
		return
	}
	chosen := tui.list_model_current(&lm)
	if chosen == "" {
		return
	}
	d, err := ui.build_dialog(p.doc, chosen)
	if msg, failed := err.?; failed {
		tui.app_message_box(p.app, "Dialog Error", msg)
		return
	}
	defer tui.widget_destroy(d)
	res := tui.app_run_modal(p.app, d)
	rn := ui.id_name(p.doc, res)
	push_event(
		p,
		fmt.tprintf("dialog(%s): %s(%d)", chosen, rn != "" ? rn : "id", res),
	)
	update_status_info(p)
	update_inspector(p)
}

// True when any document model changed since the last inspector update.
models_changed :: proc(p: ^Preview) -> bool {
	if !doc_ok(p) {
		return false
	}
	for name in ui.model_names(p.doc) {
		m, _ := ui.model(p.doc, name)
		v, ok := p.seen_versions[name]
		if !ok || v != tui.model_version(m) {
			return true
		}
	}
	return false
}

// ------------------------------------------------------------- loop --

SHORTCUTS_TEXT :: `F2   Toggle live model/event inspector
F3   Open JSON UI file
F4   Cycle built-in theme
F5   Reload JSON file
F7   Launch named dialog from JSON
F8   Re-open standalone dialog JSON
F12  Toggle raw JSON menu/status bar
Alt+X / Ctrl+C  Quit`

ABOUT_TEXT :: `ovisiotui JSON UI Preview Tool

Load, inspect, and interact with
declarative JSON UI files live.`

run :: proc(p: ^Preview) {
	app := p.app
	for ev in tui.app_poll(app, 250) {
		free_all(context.temp_allocator)
		raw_capable := doc_ok(p) && p.doc.kind == .Desktop

		#partial switch ev.kind {
		case .Key:
			if tui.key_is_char(ev.key, 'x', {.Alt}) {
				return
			}
			// F12 toggles raw mode even when the JSON chrome is shown.
			if ev.key.key == .F12 {
				if raw_capable {
					p.raw_mode = !p.raw_mode
					rebuild(p)
				}
				continue
			}
			if ev.key.key == .F8 && !p.raw_mode {
				show_standalone_dialog(p)
				continue
			}
		case .Timer:
			if p.auto_reload && p.file_path != "" {
				mt, err := os.modification_time_by_path(p.file_path)
				if err == nil && (!p.has_mtime || mt != p.mtime) {
					load(p, p.file_path, true)
				}
			}
			if models_changed(p) {
				update_inspector(p)
			}
			continue
		case .Dialog_Closed:
			if p.doc != nil && p.doc.kind == .Dialog {
				rn := ui.id_name(p.doc, ev.id)
				label := fmt.tprintf("%d", ev.id)
				if rn != "" {
					label = fmt.tprintf("%s (%d)", rn, ev.id)
				}
				push_event(p, fmt.tprintf("dialogClosed: %s", label))
				tui.text_model_set(
					&p.dialog_status,
					fmt.tprintf(
						"Dialog closed with result: %s\n\n" +
						"Press F8 or click below to re-open.",
						label,
					),
				)
				update_status_info(p)
				update_inspector(p)
				continue
			}
		}

		if models_changed(p) {
			update_inspector(p)
		}
		if ev.kind != .Activated {
			continue
		}

		switch ev.id {
		case PV_EXIT:
			return
		case PV_OPEN:
			dir := p.file_path != "" ? os.dir(p.file_path) : "."
			path, ok := tui.file_dialog(
				app,
				"Open JSON UI",
				dir,
				filter = "*.json",
			)
			if ok {
				load(p, path, false)
				delete(path)
			}
		case PV_RELOAD:
			if p.file_path != "" {
				load(p, p.file_path, true)
			}
		case PV_TOGGLE_WATCH:
			p.auto_reload = !p.auto_reload
			rebuild(p)
		case PV_INSPECTOR:
			p.show_inspector = !p.show_inspector
			rebuild(p)
		case PV_DIALOGS:
			launch_named_dialog(p)
		case PV_REOPEN_DIALOG:
			show_standalone_dialog(p)
		case PV_RAW_MODE:
			if raw_capable {
				p.raw_mode = !p.raw_mode
				rebuild(p)
			} else {
				tui.app_message_box(
					app,
					"Raw Chrome",
					"Raw chrome mode applies to \"desktop\" JSON files.",
				)
			}
		case PV_CYCLE_THEME:
			set_theme(p, p.theme_idx + 1)
		case PV_THEME_BASE ..< PV_THEME_BASE + len(p.themes):
			set_theme(p, ev.id - PV_THEME_BASE)
		case PV_SHORTCUTS:
			tui.app_message_box(app, "Shortcuts", SHORTCUTS_TEXT)
		case PV_ABOUT:
			tui.app_message_box(app, "About ui_preview", ABOUT_TEXT)
		case:
			// An event emitted by the previewed UI itself.
			if p.doc != nil {
				nm := ui.id_name(p.doc, ev.id)
				line := fmt.tprintf("activated: %d", ev.id)
				if nm != "" {
					line = fmt.tprintf("activated: %s (%d)", nm, ev.id)
				}
				push_event(p, line)
				update_status_info(p)
				update_inspector(p)
			}
		}
	}
}
