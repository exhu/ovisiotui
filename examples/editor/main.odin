// A small text editor: menu bar, status bar, text area, file dialogs and a
// find prompt.
// Run: make run-editor ARGS=file
package editor

import tui "../.."
import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"

CMD_NEW :: 100
CMD_OPEN :: 101
CMD_SAVE :: 102
CMD_SAVE_AS :: 103
CMD_QUIT :: 104
CMD_FIND :: 105
CMD_FIND_NEXT :: 106
CMD_GOTO :: 107
CMD_ABOUT :: 108
CMD_READ_ONLY :: 109

Editor :: struct {
	app:           ^tui.App,
	doc:           tui.Text_Model,
	pos:           tui.Text_Model,
	read_only:     tui.Bool_Model,
	ta:            ^tui.Text_Area,
	pane:          ^tui.Pane,
	path:          string, // owned
	last_find:     string, // owned
	saved_version: tui.Model_Version,
}

main :: proc() {
	context.allocator = tui.memcheck_begin()

	e: Editor
	tui.text_model_init(&e.doc)
	tui.text_model_init(&e.pos)
	defer {
		tui.text_model_destroy(&e.doc)
		tui.text_model_destroy(&e.pos)
		delete(e.path)
		delete(e.last_find)
	}
	e.saved_version = e.doc.version
	tui.bool_model_init(&e.read_only)

	app: tui.App
	tui.app_init(&app)
	defer tui.app_destroy(&app)
	e.app = &app

	e.ta = tui.new_text_area(&e.doc)
	e.pane = tui.new_pane("Untitled", e.ta)
	tui.desktop_set_root(app.desktop, e.pane)
	tui.desktop_set_menu(
		app.desktop,
		tui.new_menu_bar(
			{
				{
					"~F~ile",
					{
						{text = "~N~ew", id = CMD_NEW},
						{text = "~O~pen...", id = CMD_OPEN, shortcut = "F3"},
						{text = "~S~ave", id = CMD_SAVE, shortcut = "F2"},
						{text = "Save ~a~s...", id = CMD_SAVE_AS},
						tui.MENU_SEPARATOR,
						{text = "E~x~it", id = CMD_QUIT},
					},
				},
				{
					"~E~dit",
					{
						{text = "~F~ind...", id = CMD_FIND, shortcut = "F7"},
						{
							text = "Find ~n~ext",
							id = CMD_FIND_NEXT,
							shortcut = "F8",
						},
						{text = "~G~o to line...", id = CMD_GOTO},
						tui.MENU_SEPARATOR,
						{
							text = "~R~ead only",
							id = CMD_READ_ONLY,
							checked = &e.read_only,
						},
					},
				},
				{"~H~elp", {{text = "~A~bout", id = CMD_ABOUT}}},
			},
		),
	)
	sb := tui.new_status_bar(
		{
			{"~F2~ Save", .F2, CMD_SAVE},
			{"~F3~ Open", .F3, CMD_OPEN},
			{"~F7~ Find", .F7, CMD_FIND},
			{"~F8~ Next", .F8, CMD_FIND_NEXT},
		},
	)
	sb.info = &e.pos
	tui.desktop_set_status(app.desktop, sb)

	if len(os.args) > 1 && os.exists(os.args[1]) {
		load(&e, os.args[1])
	}
	tui.app_focus(&app, e.ta)

	for ev in tui.app_poll(&app) {
		free_all(context.temp_allocator)
		e.ta.read_only = e.read_only.value
		tui.text_model_set(
			&e.pos,
			fmt.tprintf(
				"Ln %d, Col %d %s ",
				tui.text_area_cursor_row(e.ta) + 1,
				tui.text_area_cursor_col(e.ta) + 1,
				e.doc.version != e.saved_version ? "*" : " ",
			),
		)
		if ev.kind != .Activated {
			continue
		}
		switch ev.id {
		case CMD_NEW:
			if confirm_discard(&e) {
				tui.text_model_set(&e.doc, "")
				set_path(&e, "")
				e.saved_version = e.doc.version
			}
		case CMD_OPEN:
			if confirm_discard(&e) {
				p, ok := tui.file_dialog(&app, "Open", start_dir(&e))
				if ok {
					load(&e, p)
					delete(p)
				}
			}
		case CMD_SAVE:
			if len(e.path) > 0 {
				save(&e, e.path)
			} else {
				save_as(&e)
			}
		case CMD_SAVE_AS:
			save_as(&e)
		case CMD_FIND:
			s, ok := tui.app_input_box(
				&app,
				"Find",
				"~T~ext to find:",
				e.last_find,
			)
			if ok {
				delete(e.last_find)
				e.last_find = s
				find(&e)
			}
		case CMD_FIND_NEXT:
			if len(e.last_find) > 0 {
				find(&e)
			}
		case CMD_GOTO:
			s, ok := tui.app_input_box(&app, "Go to line", "~L~ine number:")
			if ok {
				if n, num_ok := strconv.parse_int(strings.trim_space(s));
				   num_ok {
					tui.text_area_goto_line(e.ta, n - 1)
				}
				delete(s)
			}
		case CMD_READ_ONLY:
		// The toggle already happened; the loop above applies it.
		case CMD_ABOUT:
			tui.app_message_box(&app, "About", "ovisiotui editor demo")
		case CMD_QUIT:
			if confirm_discard(&e) {
				return
			}
		}
	}
}

// Remember `p` as the document path and show its name as the title.
set_path :: proc(e: ^Editor, p: string) {
	np := strings.clone(p)
	delete(e.path)
	e.path = np
	tui.pane_set_title(e.pane, len(p) > 0 ? os.base(p) : "Untitled")
}

start_dir :: proc(e: ^Editor) -> string {
	return len(e.path) > 0 ? os.dir(e.path) : "."
}

load :: proc(e: ^Editor, p: string) {
	data, err := os.read_entire_file(p, context.allocator)
	if err != nil {
		tui.app_message_box(e.app, "Error", os.error_string(err))
		return
	}
	defer delete(data)
	tui.text_model_set(&e.doc, string(data))
	set_path(e, p)
	e.saved_version = e.doc.version
	tui.text_area_goto_line(e.ta, 0)
}

save :: proc(e: ^Editor, p: string) -> bool {
	if err := os.write_entire_file(p, e.doc.text); err != nil {
		tui.app_message_box(e.app, "Error", os.error_string(err))
		return false
	}
	set_path(e, p)
	e.saved_version = e.doc.version
	return true
}

save_as :: proc(e: ^Editor) -> bool {
	name := len(e.path) > 0 ? os.base(e.path) : "untitled.txt"
	p, ok := tui.file_dialog(
		e.app,
		"Save as",
		start_dir(e),
		save = true,
		default_name = name,
	)
	if !ok {
		return false
	}
	defer delete(p)
	return save(e, p)
}

confirm_discard :: proc(e: ^Editor) -> bool {
	if e.doc.version == e.saved_version {
		return true
	}
	r := tui.app_message_box(
		e.app,
		"Unsaved changes",
		"Discard changes?",
		{"~Y~es", "~N~o"},
		{tui.ID_YES, tui.ID_NO},
	)
	return r == tui.ID_YES
}

find :: proc(e: ^Editor) {
	if !tui.text_area_find(e.ta, e.last_find) {
		msg := fmt.tprintf("Not found: %s", e.last_find)
		tui.app_message_box(e.app, "Find", msg)
	}
}
