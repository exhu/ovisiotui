// File open/save dialogs (the built-in `file_dialog`) on a tiled desktop.
// Run: make run-file_dialog
package file_dialog

import tui "../.."
import "core:os"
import "core:strings"

OPEN_ID :: 100
SAVE_ID :: 101
QUIT_ID :: 102

main :: proc() {
	context.allocator = tui.memcheck_begin()

	info: tui.Text_Model
	tui.text_model_init(&info, "No file chosen yet.")
	defer tui.text_model_destroy(&info)

	app: tui.App
	tui.app_init(&app)
	defer tui.app_destroy(&app)

	body := tui.vbox(1)
	tui.add(body, tui.new_label(&info))
	row := tui.hbox(2)
	tui.add(row, tui.new_button("~O~pen...", OPEN_ID))
	tui.add(row, tui.new_button("~S~ave as...", SAVE_ID))
	tui.add(row, tui.new_button("~Q~uit", QUIT_ID))
	tui.add(body, row)
	tui.desktop_set_root(app.desktop, tui.new_pane("File dialog demo", body))

	dir, _ := os.get_working_directory(context.allocator)
	defer delete(dir)
	for ev in tui.app_poll(&app) {
		if ev.kind != .Activated {
			continue
		}
		path: string
		ok: bool
		switch ev.id {
		case OPEN_ID:
			path, ok = tui.file_dialog(&app, "Open file", dir)
		case SAVE_ID:
			path, ok = tui.file_dialog(
				&app,
				"Save file as",
				dir,
				save = true,
				default_name = "untitled.txt",
			)
		case QUIT_ID:
			return
		case:
			continue
		}
		if ok {
			msg := strings.concatenate({"Chosen: ", path})
			tui.text_model_set(&info, msg)
			delete(msg)
			delete(path)
		} else {
			tui.text_model_set(&info, "Cancelled.")
		}
	}
}
