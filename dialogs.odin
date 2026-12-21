package ovisiotui

// Ready-made dialogs built from the public widget API.

import "base:runtime"
import "core:os"
import "core:slice"
import "core:strings"

@(private = "file")
LIST_ID :: 1000
@(private = "file")
OK_ID :: 1001

@(private = "file")
File_Dialog_State :: struct {
	app:       ^App,
	// Path strings and directory listings live here until the dialog ends.
	arena:     runtime.Allocator,
	cwd:       string,
	path_m:    Text_Model,
	name_m:    Text_Model,
	filter_m:  Text_Model,
	status_m:  Text_Model,
	list_m:    List_Model,
	names:     [dynamic]string,
	is_dir:    [dynamic]bool,
	confirmed: string,
}

// `p` made absolute against `base` and cleaned (arena allocated).
@(private = "file")
resolve :: proc(s: ^File_Dialog_State, p, base: string) -> string {
	full := p
	if !os.is_absolute_path(p) {
		full, _ = os.join_path({base, p}, s.arena)
	}
	clean, _ := os.clean_path(full, s.arena)
	return clean
}

@(private = "file")
refresh :: proc(s: ^File_Dialog_State) {
	dirs := make([dynamic]string, s.arena)
	files := make([dynamic]string, s.arena)
	filter := s.filter_m.text
	entries, _ := os.read_all_directory_by_path(s.cwd, s.arena)
	for fi in entries {
		dir := fi.type == .Directory
		if fi.type == .Symlink {
			dir = os.is_directory(fi.fullpath)
		}
		if dir {
			append(&dirs, fi.name)
		} else if len(filter) == 0 {
			append(&files, fi.name)
		} else if ok, _ := os.match(filter, fi.name); ok {
			append(&files, fi.name)
		}
	}
	slice.sort(dirs[:])
	slice.sort(files[:])
	clear(&s.names)
	clear(&s.is_dir)
	shown := make([dynamic]string, s.arena)
	append(&s.names, "..")
	append(&s.is_dir, true)
	append(&shown, "../")
	for d in dirs {
		append(&s.names, d)
		append(&s.is_dir, true)
		append(&shown, strings.concatenate({d, "/"}, s.arena))
	}
	for f in files {
		append(&s.names, f)
		append(&s.is_dir, false)
		append(&shown, f)
	}
	list_model_set_items(&s.list_m, shown[:])
	list_model_set_selected(&s.list_m, 0)
	text_model_set(&s.path_m, s.cwd)
}

// Change to directory `p` (relative to the current one) if it exists.
@(private = "file")
go :: proc(s: ^File_Dialog_State, p: string) -> bool {
	np := resolve(s, p, s.cwd)
	if !os.is_directory(np) {
		return false
	}
	s.cwd = np
	refresh(s)
	return true
}

// Modal file open/save dialog. Returns the chosen path (allocated with
// `allocator`) and true, or "" and false if cancelled. `filter` is a glob
// such as "*.odin" (empty = everything).
file_dialog :: proc(
	app: ^App,
	title: string,
	start_dir: string,
	save := false,
	default_name := "",
	filter := "*",
	allocator := context.allocator,
) -> (
	path: string,
	ok: bool,
) {
	context.allocator = app.allocator
	arena_data: runtime.Arena
	_ = runtime.arena_init(&arena_data, 0, app.allocator)
	defer runtime.arena_destroy(&arena_data)
	s := File_Dialog_State {
		app   = app,
		arena = runtime.arena_allocator(&arena_data),
	}
	wd, _ := os.get_working_directory(s.arena)
	s.cwd = resolve(&s, len(start_dir) > 0 ? start_dir : ".", wd)
	if !os.is_directory(s.cwd) {
		s.cwd = wd
	}
	text_model_init(&s.path_m, s.cwd)
	defer text_model_destroy(&s.path_m)
	text_model_init(&s.name_m, default_name)
	defer text_model_destroy(&s.name_m)
	text_model_init(&s.filter_m, filter)
	defer text_model_destroy(&s.filter_m)
	text_model_init(&s.status_m)
	defer text_model_destroy(&s.status_m)
	list_model_init(&s.list_m)
	defer list_model_destroy(&s.list_m)
	s.names = make([dynamic]string, s.arena)
	s.is_dir = make([dynamic]bool, s.arena)
	refresh(&s)

	path_in := new_text_input(&s.path_m)
	path_in.pref_width = 52
	name_in := new_text_input(&s.name_m)
	filter_in := new_text_input(&s.filter_m)
	filter_in.pref_width = 12
	filter_in.weight_x = 0
	list := new_list_box(&s.list_m)
	list.id = LIST_ID
	list.pref_height = 12
	body := vbox(0)
	add(body, new_label("~D~irectory:", path_in))
	add(body, path_in)
	fl := hbox(1)
	add(fl, new_label("~F~iles:", list))
	add(fl, new_spacer(0, 0, 1))
	add(fl, new_label("Fi~l~ter:", filter_in))
	add(fl, filter_in)
	add(body, fl)
	add(body, list, 1)
	add(body, new_label("File ~n~ame:", name_in))
	add(body, name_in)
	status_lbl := new_label(&s.status_m)
	status_lbl.plain = true
	add(body, status_lbl)

	d := new_dialog(title, body)
	defer widget_destroy(d)
	dialog_add_button(d, save ? "~S~ave" : "~O~pen", OK_ID, true, false)
	dialog_add_button(d, "Cancel", ID_CANCEL)
	if !app_show(app, d) {
		return "", false
	}
	// Focus the file list for opening, the name for saving.
	if save {
		app_focus(app, name_in)
	} else {
		app_focus(app, list)
	}

	filter_w := watch(&s.filter_m)
	changed(&filter_w)
	result: string
	for !d.done {
		ev, alive := app_poll(app)
		if !alive {
			app_abort_modal(app, d)
			return "", false
		}
		if changed(&filter_w) {
			refresh(&s)
		}
		if ev.kind != .Activated {
			continue
		}
		switch ev.id {
		case LIST_ID:
			i := s.list_m.selected
			if i < 0 || i >= len(s.names) {
				continue
			}
			if s.is_dir[i] {
				go(&s, s.names[i])
			} else {
				text_model_set(&s.name_m, s.names[i])
				result, _ = os.join_path({s.cwd, s.names[i]}, s.arena)
				app_close_dialog(app, ID_OK)
			}
		case OK_ID:
			target := len(s.name_m.text) > 0 ? s.name_m.text : s.path_m.text
			if go(&s, target) {
				text_model_set(&s.name_m, "")
				continue
			}
			full := resolve(&s, target, s.cwd)
			if !save && !os.exists(full) {
				msg := []string{"File not found: ", os.base(full)}
				text_model_set(&s.status_m, strings.concatenate(msg, s.arena))
				continue
			}
			if save && os.exists(full) && s.confirmed != full {
				s.confirmed = full
				msg := []string {
					os.base(full),
					" exists - press Save again to overwrite",
				}
				text_model_set(&s.status_m, strings.concatenate(msg, s.arena))
				continue
			}
			result = full
			app_close_dialog(app, ID_OK)
		}
	}
	if d.result != ID_OK {
		return "", false
	}
	return strings.clone(result, allocator), true
}
