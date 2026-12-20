// Optional declarative UI construction from JSON with pull-based model
// wiring: describe desktops, dialogs, layouts, widgets, models and symbolic
// command ids in JSON, then pull the models by name.
package json_ui

import tui ".."
import "base:runtime"
import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:slice"
import "core:strings"

// A build failure: "path: message" (temp allocated), nil on success.
Error :: Maybe(string)

Model_Binding :: struct {
	name:  string,
	model: tui.Model,
}

Id_Binding :: struct {
	name: string,
	id:   int,
}

// Pre-bound models and symbolic command ids passed to the loader. Bound
// models stay owned by the caller and must outlive the document's widgets.
Bindings :: struct {
	models: []Model_Binding,
	ids:    []Id_Binding,
}

Kind :: enum u8 {
	Widget,
	Dialog,
	Desktop,
}

@(private)
Model_Entry :: struct {
	model: tui.Model,
	owned: bool, // created by the document, freed with it
}

// The result of parsing a JSON UI description: constructed widgets, models,
// symbolic ids and validated named dialog templates.
//
// Ownership: the document owns its models and, until `apply` hands them to
// an App's desktop, `root`, `menu` and `status`. A standalone `dialog` stays
// owned by the document. Dialogs from `build_dialog` belong to the caller.
Document :: struct {
	kind:          Kind,
	root:          ^tui.Widget,
	menu:          ^tui.Menu_Bar,
	status:        ^tui.Status_Bar,
	dialog:        ^tui.Dialog,
	theme:         Maybe(tui.Theme),
	initial_focus: string,
	allocator:     runtime.Allocator,
	arena:         runtime.Arena, // names, maps and the JSON tree
	models:        map[string]Model_Entry,
	widgets:       map[string]^tui.Widget,
	ids:           map[string]int,
	id_names:      map[int]string,
	templates:     map[string]json.Value,
	next_auto_id:  int,
	transferred:   bool,
}

// Parse JSON text into a constructed Document.
parse :: proc(
	json_text: string,
	bindings := Bindings{},
	allocator := context.allocator,
) -> (
	doc: ^Document,
	err: Error,
) {
	doc = new(Document, allocator)
	doc.allocator = allocator
	_ = runtime.arena_init(&doc.arena, 0, allocator)
	a := runtime.arena_allocator(&doc.arena)
	doc.models = make(map[string]Model_Entry, a)
	doc.widgets = make(map[string]^tui.Widget, a)
	doc.ids = make(map[string]int, a)
	doc.id_names = make(map[int]string, a)
	doc.templates = make(map[string]json.Value, a)
	doc.next_auto_id = 1000

	text := strings.clone(json_text, a)
	root, jerr := json.parse(text, .JSON, true, a)
	if jerr != nil {
		err = fmt.tprintf("invalid JSON: %v", jerr)
	} else {
		b := Builder {
			doc     = doc,
			widgets = &doc.widgets,
		}
		err = build_document(&b, root, bindings)
		delete(b.pending)
	}
	if err != nil {
		destroy(doc)
		return nil, err
	}
	return doc, nil
}

// Read a JSON file and construct a Document.
load_file :: proc(
	path: string,
	bindings := Bindings{},
	allocator := context.allocator,
) -> (
	doc: ^Document,
	err: Error,
) {
	data, rerr := os.read_entire_file(path, allocator)
	if rerr != nil {
		return nil, fmt.tprintf(
			"cannot read %q: %s",
			path,
			os.error_string(rerr),
		)
	}
	defer delete(data, allocator)
	return parse(string(data), bindings, allocator)
}

// Free the document, its models and any widgets it still owns.
destroy :: proc(doc: ^Document) {
	if doc == nil {
		return
	}
	if !doc.transferred {
		tui.widget_destroy(doc.root)
		tui.widget_destroy(doc.menu)
		tui.widget_destroy(doc.status)
	}
	if doc.dialog != nil && doc.dialog != doc.root {
		tui.widget_destroy(doc.dialog)
	}
	for _, e in doc.models {
		if e.owned {
			tui.model_destroy(e.model)
			free_model(e.model, doc.allocator)
		}
	}
	runtime.arena_destroy(&doc.arena)
	free(doc, doc.allocator)
}

@(private)
free_model :: proc(m: tui.Model, allocator: runtime.Allocator) {
	switch v in m {
	case ^tui.Text_Model:
		free(v, allocator)
	case ^tui.Bool_Model:
		free(v, allocator)
	case ^tui.Choice_Model:
		free(v, allocator)
	case ^tui.List_Model:
		free(v, allocator)
	case ^tui.Progress_Model:
		free(v, allocator)
	case ^tui.Action_Model:
		free(v, allocator)
	}
}

// Apply the document to an App: theme, desktop root / menu / status (whose
// ownership moves to the desktop) or the standalone modal dialog, and the
// initial focus.
apply :: proc(doc: ^Document, app: ^tui.App) {
	if t, ok := doc.theme.?; ok {
		tui.app_set_theme(app, t)
	}
	switch doc.kind {
	case .Desktop:
		tui.desktop_set_root(app.desktop, doc.root)
		tui.desktop_set_menu(app.desktop, doc.menu)
		tui.desktop_set_status(app.desktop, doc.status)
		doc.transferred = true
	case .Dialog:
		if doc.dialog != nil {
			tui.app_show(app, doc.dialog)
		}
	case .Widget:
		tui.desktop_set_root(app.desktop, doc.root)
		doc.transferred = true
	}
	if w := widget(doc, doc.initial_focus); w != nil {
		tui.app_focus(app, w)
	}
}

// The named model, if any.
model :: proc(doc: ^Document, name: string) -> (tui.Model, bool) {
	e, ok := doc.models[name]
	return e.model, ok
}

// The named model as ^T (e.g. tui.Text_Model); nil if missing or another
// type.
model_as :: proc(doc: ^Document, name: string, $T: typeid) -> ^T {
	if e, ok := doc.models[name]; ok {
		return e.model.(^T) or_else nil
	}
	return nil
}

text_model :: proc(doc: ^Document, name: string) -> ^tui.Text_Model {
	return model_as(doc, name, tui.Text_Model)
}

bool_model :: proc(doc: ^Document, name: string) -> ^tui.Bool_Model {
	return model_as(doc, name, tui.Bool_Model)
}

choice_model :: proc(doc: ^Document, name: string) -> ^tui.Choice_Model {
	return model_as(doc, name, tui.Choice_Model)
}

list_model :: proc(doc: ^Document, name: string) -> ^tui.List_Model {
	return model_as(doc, name, tui.List_Model)
}

progress_model :: proc(doc: ^Document, name: string) -> ^tui.Progress_Model {
	return model_as(doc, name, tui.Progress_Model)
}

action_model :: proc(doc: ^Document, name: string) -> ^tui.Action_Model {
	return model_as(doc, name, tui.Action_Model)
}

// The named widget, or nil.
widget :: proc(doc: ^Document, name: string) -> ^tui.Widget {
	return doc.widgets[name] or_else nil
}

// The named widget as ^T (e.g. tui.Text_Input); nil if missing or another
// type.
widget_as :: proc(doc: ^Document, name: string, $T: typeid) -> ^T {
	if w := widget(doc, name); w != nil {
		return w.variant.(^T) or_else nil
	}
	return nil
}

// Look up a symbolic command id.
id :: proc(doc: ^Document, name: string) -> (int, bool) {
	v, ok := doc.ids[name]
	return v, ok
}

// Reverse lookup of a command id to its symbolic name ("" if unnamed).
id_name :: proc(doc: ^Document, value: int) -> string {
	return doc.id_names[value] or_else ""
}

@(private)
sorted_keys :: proc(
	m: $M/map[string]$V,
	allocator: runtime.Allocator,
) -> []string {
	keys := make([]string, len(m), allocator)
	i := 0
	for k in m {
		keys[i] = k
		i += 1
	}
	slice.sort(keys)
	return keys
}

// Sorted names of all models (the slice is allocated with `allocator`).
model_names :: proc(
	doc: ^Document,
	allocator := context.temp_allocator,
) -> []string {
	return sorted_keys(doc.models, allocator)
}

widget_names :: proc(
	doc: ^Document,
	allocator := context.temp_allocator,
) -> []string {
	return sorted_keys(doc.widgets, allocator)
}

id_names :: proc(
	doc: ^Document,
	allocator := context.temp_allocator,
) -> []string {
	return sorted_keys(doc.ids, allocator)
}

dialog_names :: proc(
	doc: ^Document,
	allocator := context.temp_allocator,
) -> []string {
	return sorted_keys(doc.templates, allocator)
}

// Instantiate a fresh Dialog from a named template in "dialogs", sharing
// the document's models and ids; `extra` bindings take precedence. Models
// and ids the template introduces are added to the document. The caller
// owns the dialog.
build_dialog :: proc(
	doc: ^Document,
	name: string,
	extra := Bindings{},
) -> (
	d: ^tui.Dialog,
	err: Error,
) {
	tmpl, ok := doc.templates[name]
	if !ok {
		return nil, fmt.tprintf("unknown dialog %q", name)
	}
	widgets := make(map[string]^tui.Widget, context.temp_allocator)
	b := Builder {
		doc     = doc,
		extra   = extra,
		widgets = &widgets,
	}
	defer delete(b.pending)
	d = build_dialog_node(
		&b,
		tmpl,
		fmt.tprintf("$.dialogs.%s", name),
	) or_return
	if err = resolve_targets(&b); err != nil {
		tui.widget_destroy(d)
		return nil, err
	}
	return d, nil
}
