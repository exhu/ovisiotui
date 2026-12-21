package json_ui

// Construction of widgets, models and ids from the parsed JSON tree.

import tui ".."
import "base:runtime"
import "core:encoding/json"
import "core:fmt"
import "core:strings"

@(private)
Pending_Target :: struct {
	label: ^tui.Label,
	name:  string,
	path:  string,
}

@(private)
Builder :: struct {
	doc:     ^Document,
	extra:   Bindings, // take precedence; not stored in the document
	widgets: ^map[string]^tui.Widget, // named widgets of this build
	pending: [dynamic]Pending_Target, // label targets to resolve
}

@(private)
fail :: proc(path: string, format: string, args: ..any) -> Error {
	return fmt.tprintf("%s: %s", path, fmt.tprintf(format, ..args))
}

@(private)
lower :: proc(s: string) -> string {
	return strings.to_lower(s, context.temp_allocator)
}

@(private)
field_path :: proc(path, key: string) -> string {
	return fmt.tprintf("%s.%s", path, key)
}

@(private)
index_path :: proc(path: string, i: int) -> string {
	return fmt.tprintf("%s[%d]", path, i)
}

// ------------------------------------------------------- ids, models --

@(private)
arena_clone :: proc(b: ^Builder, s: string) -> string {
	return strings.clone(s, runtime.arena_allocator(&b.doc.arena))
}

@(private)
register_id :: proc(b: ^Builder, name: string, val: int) {
	key := arena_clone(b, name)
	b.doc.ids[key] = val
	if val not_in b.doc.id_names {
		b.doc.id_names[val] = key
	}
}

@(private)
lookup_id :: proc(b: ^Builder, name: string) -> (int, bool) {
	for e in b.extra.ids {
		if e.name == name {
			return e.id, true
		}
	}
	v, ok := b.doc.ids[name]
	return v, ok
}

@(private)
id_in_use :: proc(b: ^Builder, val: int) -> bool {
	for e in b.extra.ids {
		if e.id == val {
			return true
		}
	}
	return val in b.doc.id_names
}

// The id of a symbolic name, allocating a new one (>= 1000) if unknown.
@(private)
alloc_id :: proc(b: ^Builder, name: string) -> int {
	if v, ok := lookup_id(b, name); ok {
		return v
	}
	if v, ok := lookup_id(b, lower(name)); ok {
		return v
	}
	for id_in_use(b, b.doc.next_auto_id) {
		b.doc.next_auto_id += 1
	}
	v := b.doc.next_auto_id
	b.doc.next_auto_id += 1
	register_id(b, name, v)
	return v
}

@(private)
init_fresh :: proc(b: ^Builder, bindings: Bindings) {
	register_id(b, "none", tui.ID_NONE)
	register_id(b, "ok", tui.ID_OK)
	register_id(b, "cancel", tui.ID_CANCEL)
	register_id(b, "yes", tui.ID_YES)
	register_id(b, "no", tui.ID_NO)
	register_id(b, "close", tui.ID_CLOSE)
	for e in bindings.ids {
		register_id(b, e.name, e.id)
	}
	for e in bindings.models {
		if e.model != nil {
			b.doc.models[arena_clone(b, e.name)] = {e.model, false}
		}
	}
}

@(private)
lookup_model :: proc(b: ^Builder, name: string) -> (tui.Model, bool) {
	for e in b.extra.models {
		if e.name == name && e.model != nil {
			return e.model, true
		}
	}
	e, ok := b.doc.models[name]
	return e.model, ok
}

@(private)
model_type_name :: proc(m: tui.Model) -> string {
	switch _ in m {
	case ^tui.Text_Model:
		return "text"
	case ^tui.Bool_Model:
		return "bool"
	case ^tui.Choice_Model:
		return "choice"
	case ^tui.List_Model:
		return "list"
	case ^tui.Progress_Model:
		return "progress"
	case ^tui.Action_Model:
		return "action"
	}
	return "nil"
}

@(private)
model_kind_name :: proc($T: typeid) -> string {
	when T == tui.Text_Model {
		return "text"
	} else when T == tui.Bool_Model {
		return "bool"
	} else when T == tui.Choice_Model {
		return "choice"
	} else when T == tui.List_Model {
		return "list"
	} else when T == tui.Progress_Model {
		return "progress"
	} else {
		return "action"
	}
}

// The named model of type T, created (and owned by the document) if it does
// not exist yet; `created` tells whether initial values should be applied.
@(private)
get_or_create :: proc(
	b: ^Builder,
	$T: typeid,
	name, path: string,
) -> (
	m: ^T,
	created: bool,
	err: Error,
) {
	if existing, ok := lookup_model(b, name); ok {
		typed, is_t := existing.(^T)
		if !is_t {
			return nil, false, fail(
				path,
				"model %q already bound as %s, expected %s",
				name,
				model_type_name(existing),
				model_kind_name(T),
			)
		}
		return typed, false, nil
	}
	m = new(T, b.doc.allocator)
	when T == tui.Text_Model {
		tui.text_model_init(m, "", b.doc.allocator)
	} else when T == tui.Bool_Model {
		tui.bool_model_init(m)
	} else when T == tui.Choice_Model {
		tui.choice_model_init(m)
	} else when T == tui.List_Model {
		tui.list_model_init(m, nil, b.doc.allocator)
	} else when T == tui.Progress_Model {
		tui.progress_model_init(m, b.doc.allocator)
	} else when T == tui.Action_Model {
		tui.action_model_init(m)
	}
	b.doc.models[arena_clone(b, name)] = {m, true}
	return m, true, nil
}

// --------------------------------------------------- value accessors --

@(private)
req_object :: proc(v: json.Value, path: string) -> (json.Object, Error) {
	if o, ok := v.(json.Object); ok {
		return o, nil
	}
	return nil, fail(path, "expected JSON object")
}

@(private)
req_array :: proc(v: json.Value, path: string) -> (json.Array, Error) {
	if a, ok := v.(json.Array); ok {
		return a, nil
	}
	return nil, fail(path, "expected JSON array")
}

@(private)
req_field :: proc(obj: json.Object, key, path: string) -> (json.Value, Error) {
	if v, ok := obj[key]; ok {
		return v, nil
	}
	return nil, fail(path, "missing required field %q", key)
}

@(private)
req_string :: proc(v: json.Value, path: string) -> (string, Error) {
	if s, ok := v.(json.String); ok {
		return s, nil
	}
	return "", fail(path, "expected string")
}

@(private)
opt_string :: proc(
	obj: json.Object,
	key, def, path: string,
) -> (
	string,
	Error,
) {
	if v, ok := obj[key]; ok {
		return req_string(v, field_path(path, key))
	}
	return def, nil
}

@(private)
req_int :: proc(v: json.Value, path: string) -> (int, Error) {
	if i, ok := v.(json.Integer); ok {
		return int(i), nil
	}
	return 0, fail(path, "expected integer")
}

@(private)
opt_int :: proc(
	obj: json.Object,
	key: string,
	def: int,
	path: string,
) -> (
	int,
	Error,
) {
	if v, ok := obj[key]; ok {
		return req_int(v, field_path(path, key))
	}
	return def, nil
}

@(private)
req_number :: proc(v: json.Value, path: string) -> (f64, Error) {
	#partial switch n in v {
	case json.Float:
		return n, nil
	case json.Integer:
		return f64(n), nil
	}
	return 0, fail(path, "expected number")
}

@(private)
opt_number :: proc(
	obj: json.Object,
	key: string,
	def: f64,
	path: string,
) -> (
	f64,
	Error,
) {
	if v, ok := obj[key]; ok {
		return req_number(v, field_path(path, key))
	}
	return def, nil
}

@(private)
req_bool :: proc(v: json.Value, path: string) -> (bool, Error) {
	if x, ok := v.(json.Boolean); ok {
		return x, nil
	}
	return false, fail(path, "expected boolean")
}

@(private)
opt_bool :: proc(
	obj: json.Object,
	key: string,
	def: bool,
	path: string,
) -> (
	bool,
	Error,
) {
	if v, ok := obj[key]; ok {
		return req_bool(v, field_path(path, key))
	}
	return def, nil
}

// A string array (temp allocated slice, strings from the JSON tree).
@(private)
req_string_array :: proc(
	v: json.Value,
	path: string,
) -> (
	out: []string,
	err: Error,
) {
	arr := req_array(v, path) or_return
	out = make([]string, len(arr), context.temp_allocator)
	for item, i in arr {
		out[i] = req_string(item, index_path(path, i)) or_return
	}
	return out, nil
}

@(private)
parse_id_value :: proc(
	b: ^Builder,
	v: json.Value,
	path: string,
) -> (
	int,
	Error,
) {
	#partial switch x in v {
	case json.Integer:
		return int(x), nil
	case json.String:
		return alloc_id(b, x), nil
	}
	return 0, fail(path, "id must be an integer or string")
}

@(private)
opt_id :: proc(
	b: ^Builder,
	obj: json.Object,
	key: string,
	def: int,
	path: string,
) -> (
	int,
	Error,
) {
	if v, ok := obj[key]; ok {
		return parse_id_value(b, v, field_path(path, key))
	}
	return def, nil
}

@(private)
parse_align :: proc(s, path: string) -> (tui.Align, Error) {
	switch lower(s) {
	case "start":
		return .Start, nil
	case "center", "centre":
		return .Center, nil
	case "end":
		return .End, nil
	}
	return .Start, fail(path, "unknown alignment %q", s)
}

// True for side by side (horizontal), false for stacked (vertical).
@(private)
parse_orientation :: proc(s, path: string) -> (bool, Error) {
	switch lower(s) {
	case "horizontal", "h", "sidebyside", "side-by-side":
		return true, nil
	case "vertical", "v", "stacked":
		return false, nil
	}
	return false, fail(path, "unknown split orientation %q", s)
}

@(private)
parse_key :: proc(s, path: string) -> (tui.Key, Error) {
	switch lower(s) {
	case "none":
		return .None, nil
	case "enter":
		return .Enter, nil
	case "tab":
		return .Tab, nil
	case "backtab":
		return .Backtab, nil
	case "escape", "esc":
		return .Escape, nil
	case "backspace":
		return .Backspace, nil
	case "del", "delete":
		return .Delete, nil
	case "insert", "ins":
		return .Insert, nil
	case "up":
		return .Up, nil
	case "down":
		return .Down, nil
	case "left":
		return .Left, nil
	case "right":
		return .Right, nil
	case "home":
		return .Home, nil
	case "end":
		return .End, nil
	case "pageup", "pgup":
		return .Page_Up, nil
	case "pagedown", "pgdn":
		return .Page_Down, nil
	case "f1":
		return .F1, nil
	case "f2":
		return .F2, nil
	case "f3":
		return .F3, nil
	case "f4":
		return .F4, nil
	case "f5":
		return .F5, nil
	case "f6":
		return .F6, nil
	case "f7":
		return .F7, nil
	case "f8":
		return .F8, nil
	case "f9":
		return .F9, nil
	case "f10":
		return .F10, nil
	case "f11":
		return .F11, nil
	case "f12":
		return .F12, nil
	}
	return .None, fail(path, "unknown key %q", s)
}

// "text" or, as an alternative spelling, "label" (or the reverse).
@(private)
text_or :: proc(
	obj: json.Object,
	first, second, what, path: string,
) -> (
	string,
	Error,
) {
	if v, ok := obj[first]; ok {
		return req_string(v, field_path(path, first))
	}
	if v, ok := obj[second]; ok {
		return req_string(v, field_path(path, second))
	}
	return "", fail(path, "%s missing %q", what, first)
}

// Like text_or, but "" when neither key is present.
@(private)
opt_text :: proc(
	obj: json.Object,
	first, second, path: string,
) -> (
	string,
	Error,
) {
	if first not_in obj && second not_in obj {
		return "", nil
	}
	return text_or(obj, first, second, "", path)
}

// ------------------------------------------------------------ document --

@(private)
build_document :: proc(
	b: ^Builder,
	root: json.Value,
	bindings: Bindings,
) -> (
	err: Error,
) {
	doc := b.doc
	init_fresh(b, bindings)
	obj := req_object(root, "$") or_return

	if v, ok := obj["theme"]; ok {
		name := req_string(v, "$.theme") or_return
		t, found := tui.theme_by_name(name)
		if !found {
			return fail("$.theme", "unknown theme %q", name)
		}
		doc.theme = t
	}
	if v, ok := obj["ids"]; ok {
		ids := req_object(v, "$.ids") or_return
		for k, iv in ids {
			register_id(b, k, req_int(iv, field_path("$.ids", k)) or_return)
		}
	}
	if v, ok := obj["models"]; ok {
		parse_models(b, v, "$.models") or_return
	}

	type_name: string
	if v, ok := obj["type"]; ok {
		type_name = lower(req_string(v, "$.type") or_return)
	} else if "root" in obj ||
	   "menu" in obj ||
	   "status" in obj ||
	   "dialogs" in obj {
		type_name = "desktop"
	} else {
		return fail(
			"$",
			"missing \"type\" (or desktop fields root/menu/status)",
		)
	}

	switch type_name {
	case "desktop":
		doc.kind = .Desktop
		if v, ok := obj["menu"]; ok {
			doc.menu = parse_menu_bar(b, v, "$.menu") or_return
		}
		if v, ok := obj["status"]; ok {
			doc.status = parse_status_bar(b, v, "$.status") or_return
		}
		if v, ok := obj["root"]; ok {
			doc.root = build_widget(b, v, "$.root") or_return
		}
	case "dialog":
		doc.kind = .Dialog
		doc.dialog = build_dialog_node(b, root, "$") or_return
		doc.root = doc.dialog
	case:
		doc.kind = .Widget
		doc.root = build_widget(b, root, "$") or_return
	}
	focus := opt_string(obj, "focus", "", "$") or_return
	doc.initial_focus = arena_clone(b, focus)

	resolve_targets(b) or_return
	if focus != "" && focus not_in b.widgets {
		return fail("$.focus", "unknown focus widget %q", focus)
	}

	// Validate the named dialog templates eagerly, each in its own widget
	// scope, then keep their JSON for build_dialog.
	if v, ok := obj["dialogs"]; ok {
		dialogs := req_object(v, "$.dialogs") or_return
		for name, dj in dialogs {
			validate_template(b, name, dj) or_return
			doc.templates[name] = dj
		}
	}
	return nil
}

@(private)
validate_template :: proc(
	b: ^Builder,
	name: string,
	dj: json.Value,
) -> (
	err: Error,
) {
	saved_widgets, saved_pending := b.widgets, b.pending
	widgets := make(map[string]^tui.Widget, context.temp_allocator)
	b.widgets = &widgets
	b.pending = nil
	defer {
		delete(b.pending)
		b.widgets, b.pending = saved_widgets, saved_pending
	}
	path := fmt.tprintf("$.dialogs.%s", name)
	d := build_dialog_node(b, dj, path) or_return
	defer tui.widget_destroy(d)
	resolve_targets(b) or_return
	if obj, is_obj := dj.(json.Object); is_obj {
		focus := opt_string(obj, "focus", "", path) or_return
		if focus != "" && focus not_in widgets {
			return fail(
				field_path(path, "focus"),
				"unknown focus widget %q",
				focus,
			)
		}
	}
	return nil
}

@(private)
resolve_targets :: proc(b: ^Builder) -> Error {
	for pt in b.pending {
		w, ok := b.widgets[pt.name]
		if !ok {
			return fail(pt.path, "unresolved Label target %q", pt.name)
		}
		pt.label.target = w
	}
	clear(&b.pending)
	return nil
}

@(private)
parse_models :: proc(
	b: ^Builder,
	v: json.Value,
	path: string,
) -> (
	err: Error,
) {
	obj := req_object(v, path) or_return
	for name, spec in obj {
		mpath := field_path(path, name)
		mobj := req_object(spec, mpath) or_return
		tv := req_field(mobj, "type", mpath) or_return
		t := lower(req_string(tv, field_path(mpath, "type")) or_return)
		switch t {
		case "text":
			m, created := get_or_create(
				b,
				tui.Text_Model,
				name,
				mpath,
			) or_return
			if created {
				s := opt_text(mobj, "value", "text", mpath) or_return
				tui.text_model_set(m, s)
			}
		case "bool":
			m, created := get_or_create(
				b,
				tui.Bool_Model,
				name,
				mpath,
			) or_return
			if created {
				val := opt_bool(mobj, "value", false, mpath) or_return
				tui.bool_model_set(m, val)
			}
		case "choice":
			m, created := get_or_create(
				b,
				tui.Choice_Model,
				name,
				mpath,
			) or_return
			if created {
				sel := opt_int(mobj, "value", 0, mpath) or_return
				sel = opt_int(mobj, "selected", sel, mpath) or_return
				tui.choice_model_set(m, sel)
			}
		case "list":
			m, created := get_or_create(
				b,
				tui.List_Model,
				name,
				mpath,
			) or_return
			if created {
				if iv, ok := mobj["items"]; ok {
					ipath := field_path(mpath, "items")
					items := req_string_array(iv, ipath) or_return
					tui.list_model_set_items(m, items)
				}
				sel := opt_int(mobj, "selected", 0, mpath) or_return
				tui.list_model_set_selected(m, sel)
			}
		case "progress":
			m, created := get_or_create(
				b,
				tui.Progress_Model,
				name,
				mpath,
			) or_return
			if created {
				val := opt_number(mobj, "value", 0, mpath) or_return
				tui.progress_model_set(m, val)
				lbl := opt_string(mobj, "label", "", mpath) or_return
				tui.progress_model_set_label(m, lbl)
			}
		case "action":
			get_or_create(b, tui.Action_Model, name, mpath) or_return
		case:
			return fail(field_path(mpath, "type"), "unknown model type %q", t)
		}
	}
	return nil
}

// ------------------------------------------------------- menu, status --

@(private)
parse_menu_bar :: proc(
	b: ^Builder,
	v: json.Value,
	path: string,
) -> (
	mb: ^tui.Menu_Bar,
	err: Error,
) {
	arr := req_array(v, path) or_return
	menus := make([]tui.Menu, len(arr), context.temp_allocator)
	for mv, i in arr {
		mp := index_path(path, i)
		mo := req_object(mv, mp) or_return
		tv := req_field(mo, "title", mp) or_return
		menus[i].title = req_string(tv, field_path(mp, "title")) or_return
		iv, has_items := mo["items"]
		if !has_items {
			continue
		}
		items_path := field_path(mp, "items")
		items_arr := req_array(iv, items_path) or_return
		items := make([]tui.Menu_Item, len(items_arr), context.temp_allocator)
		for item, k in items_arr {
			ipath := index_path(items_path, k)
			if s, is_str := item.(json.String); is_str {
				if s == "---" || s == "-" {
					items[k] = tui.MENU_SEPARATOR
					continue
				}
				return nil, fail(ipath, "expected menu item object or \"---\"")
			}
			io := req_object(item, ipath) or_return
			sep := opt_bool(io, "separator", false, ipath) or_return
			sep = opt_bool(io, "sep", sep, ipath) or_return
			if sep {
				items[k] = tui.MENU_SEPARATOR
				continue
			}
			it := &items[k]
			it.text = text_or(
				io,
				"text",
				"label",
				"menu item",
				ipath,
			) or_return
			it.id = opt_id(b, io, "id", tui.ID_NONE, ipath) or_return
			it.shortcut = opt_string(io, "shortcut", "", ipath) or_return
			enabled := opt_bool(io, "enabled", true, ipath) or_return
			it.disabled = !enabled
			if cv, has := io["checked"]; has {
				cpath := field_path(ipath, "checked")
				name := req_string(cv, cpath) or_return
				m, _ := get_or_create(b, tui.Bool_Model, name, cpath) or_return
				it.checked = m
			}
		}
		menus[i].items = items
	}
	return tui.new_menu_bar(menus), nil
}

@(private)
parse_status_bar :: proc(
	b: ^Builder,
	v: json.Value,
	path: string,
) -> (
	sb: ^tui.Status_Bar,
	err: Error,
) {
	items_arr: json.Array
	info_model: string
	if arr, is_arr := v.(json.Array); is_arr {
		items_arr = arr
	} else {
		obj := req_object(v, path) or_return
		if iv, ok := obj["items"]; ok {
			items_arr = req_array(iv, field_path(path, "items")) or_return
		}
		info_model = opt_string(obj, "info", "", path) or_return
	}
	items := make([]tui.Status_Item, len(items_arr), context.temp_allocator)
	for iv, i in items_arr {
		ipath := index_path(path, i)
		io := req_object(iv, ipath) or_return
		it := &items[i]
		it.text = text_or(io, "text", "label", "status item", ipath) or_return
		if ks := opt_string(io, "key", "", ipath) or_return; ks != "" {
			it.key = parse_key(ks, field_path(ipath, "key")) or_return
		}
		it.id = opt_id(b, io, "id", tui.ID_NONE, ipath) or_return
	}
	info: ^tui.Text_Model
	if info_model != "" {
		ipath := field_path(path, "info")
		info, _ = get_or_create(b, tui.Text_Model, info_model, ipath) or_return
	}
	sb = tui.new_status_bar(items)
	sb.info = info
	return sb, nil
}

// ------------------------------------------------------------- widgets --

@(private)
build_dialog_node :: proc(
	b: ^Builder,
	v: json.Value,
	path: string,
) -> (
	d: ^tui.Dialog,
	err: Error,
) {
	obj := req_object(v, path) or_return
	if tv, ok := obj["type"]; ok {
		t := lower(req_string(tv, field_path(path, "type")) or_return)
		if t != "dialog" {
			return nil, fail(
				field_path(path, "type"),
				"expected \"dialog\", got %q",
				t,
			)
		}
	}
	title := opt_string(obj, "title", "", path) or_return
	content: ^tui.Widget
	if cv, ok := obj["content"]; ok {
		content = build_widget(b, cv, field_path(path, "content")) or_return
	}
	dlg := tui.new_dialog(title, content)
	defer if err != nil {
		tui.widget_destroy(dlg)
	}
	dlg.pad_x = opt_int(obj, "padX", dlg.pad_x, path) or_return
	dlg.pad_y = opt_int(obj, "padY", dlg.pad_y, path) or_return
	dlg.esc_cancels = opt_bool(obj, "escCancels", true, path) or_return
	if bv, ok := obj["buttons"]; ok {
		bpath := field_path(path, "buttons")
		buttons := req_array(bv, bpath) or_return
		for btn, i in buttons {
			ip := index_path(bpath, i)
			bo := req_object(btn, ip) or_return
			label := text_or(
				bo,
				"label",
				"text",
				"dialog button",
				ip,
			) or_return
			bid := opt_id(b, bo, "id", tui.ID_NONE, ip) or_return
			def := opt_bool(bo, "isDefault", false, ip) or_return
			def = opt_bool(bo, "default", def, ip) or_return
			closes := opt_bool(bo, "closes", true, ip) or_return
			button := tui.dialog_add_button(dlg, label, bid, def, closes)
			if av, has := bo["action"]; has {
				apath := field_path(ip, "action")
				name := req_string(av, apath) or_return
				button.action, _ = get_or_create(
					b,
					tui.Action_Model,
					name,
					apath,
				) or_return
			}
			apply_common(b, button, bo, ip, false) or_return
		}
	}
	apply_common(b, dlg, obj, path, false) or_return
	return dlg, nil
}

@(private)
build_widget :: proc(
	b: ^Builder,
	v: json.Value,
	path: string,
) -> (
	w: ^tui.Widget,
	err: Error,
) {
	obj := req_object(v, path) or_return
	tv := req_field(obj, "type", path) or_return
	t := lower(req_string(tv, field_path(path, "type")) or_return)
	switch t {
	case "vbox", "hbox":
		w = build_box(b, t == "vbox", obj, path) or_return
	case "grid":
		w = build_grid(b, obj, path) or_return
	case "spacer":
		w = build_spacer(obj, path) or_return
	case "pane":
		w = build_pane(b, obj, path) or_return
	case "split":
		w = build_split(b, obj, path) or_return
	case "dialog":
		return build_dialog_node(b, v, path)
	case "label":
		w = build_label(b, obj, path) or_return
	case "separator":
		w = tui.new_separator()
	case "button":
		w = build_button(b, obj, path) or_return
	case "checkbox":
		w = build_checkbox(b, obj, path) or_return
	case "radio", "radiogroup":
		w = build_radio(b, obj, path) or_return
	case "progress", "progressbar":
		w = build_progress(b, obj, path) or_return
	case "textinput":
		w = build_text_input(b, obj, path) or_return
	case "listbox":
		w = build_list_box(b, obj, path) or_return
	case "combobox", "combo":
		w = build_combo_box(b, obj, path) or_return
	case "textarea":
		w = build_text_area(b, obj, path) or_return
	case:
		return nil, fail(field_path(path, "type"), "unknown widget type %q", t)
	}
	if err = apply_common(b, w, obj, path, true); err != nil {
		tui.widget_destroy(w)
		return nil, err
	}
	return w, nil
}

@(private)
apply_common :: proc(
	b: ^Builder,
	w: ^tui.Widget,
	obj: json.Object,
	path: string,
	set_id: bool,
) -> (
	err: Error,
) {
	if name := opt_string(obj, "name", "", path) or_return; name != "" {
		if name in b.widgets {
			return fail(
				field_path(path, "name"),
				"duplicate widget name %q",
				name,
			)
		}
		b.widgets[name] = w
	}
	w.hidden = !(opt_bool(obj, "visible", !w.hidden, path) or_return)
	w.disabled = !(opt_bool(obj, "enabled", !w.disabled, path) or_return)
	w.weight_x = opt_int(obj, "weightX", w.weight_x, path) or_return
	w.weight_y = opt_int(obj, "weightY", w.weight_y, path) or_return
	w.stretch = opt_bool(obj, "stretch", w.stretch, path) or_return
	if set_id {
		w.id = opt_id(b, obj, "id", w.id, path) or_return
	}
	return nil
}

@(private)
build_box :: proc(
	b: ^Builder,
	vertical: bool,
	obj: json.Object,
	path: string,
) -> (
	w: ^tui.Widget,
	err: Error,
) {
	gap := opt_int(obj, "gap", vertical ? 0 : 1, path) or_return
	box := tui.new_box(vertical, gap)
	defer if err != nil {
		tui.widget_destroy(box)
	}
	box.pad_x = opt_int(obj, "padX", 0, path) or_return
	box.pad_y = opt_int(obj, "padY", 0, path) or_return
	al := opt_string(obj, "mainAlign", "", path) or_return
	al = opt_string(obj, "align", al, path) or_return
	if al != "" {
		box.main_align = parse_align(al, field_path(path, "align")) or_return
	}
	if cv, ok := obj["children"]; ok {
		cpath := field_path(path, "children")
		children := req_array(cv, cpath) or_return
		for c, i in children {
			ip := index_path(cpath, i)
			weight := -1
			if co, is_obj := c.(json.Object); is_obj {
				weight = opt_int(co, "weight", -1, ip) or_return
			}
			tui.box_add(box, build_widget(b, c, ip) or_return, weight)
		}
	}
	return box, nil
}

@(private)
build_grid :: proc(
	b: ^Builder,
	obj: json.Object,
	path: string,
) -> (
	w: ^tui.Widget,
	err: Error,
) {
	cv := req_field(obj, "cols", path) or_return
	cols := req_int(cv, field_path(path, "cols")) or_return
	if cols < 1 {
		return nil, fail(
			field_path(path, "cols"),
			"grid \"cols\" must be >= 1",
		)
	}
	g := tui.new_grid(cols)
	defer if err != nil {
		tui.widget_destroy(g)
	}
	g.gap_x = opt_int(obj, "gapX", 1, path) or_return
	g.gap_y = opt_int(obj, "gapY", 0, path) or_return
	if kv, ok := obj["children"]; ok {
		cpath := field_path(path, "children")
		children := req_array(kv, cpath) or_return
		for c, i in children {
			tui.grid_add(g, build_widget(b, c, index_path(cpath, i)) or_return)
		}
	}
	return g, nil
}

@(private)
build_spacer :: proc(
	obj: json.Object,
	path: string,
) -> (
	w: ^tui.Widget,
	err: Error,
) {
	sw := opt_int(obj, "w", 0, path) or_return
	sh := opt_int(obj, "h", 0, path) or_return
	weight := opt_int(obj, "weight", 0, path) or_return
	return tui.new_spacer(sw, sh, weight), nil
}

@(private)
build_pane :: proc(
	b: ^Builder,
	obj: json.Object,
	path: string,
) -> (
	w: ^tui.Widget,
	err: Error,
) {
	title := opt_string(obj, "title", "", path) or_return
	p := tui.new_pane(title)
	defer if err != nil {
		tui.widget_destroy(p)
	}
	if cv, ok := obj["child"]; ok {
		child := build_widget(b, cv, field_path(path, "child")) or_return
		tui.pane_set_child(p, child)
	}
	p.pad_x = opt_int(obj, "padX", 1, path) or_return
	p.pad_y = opt_int(obj, "padY", 0, path) or_return
	return p, nil
}

@(private)
build_split :: proc(
	b: ^Builder,
	obj: json.Object,
	path: string,
) -> (
	w: ^tui.Widget,
	err: Error,
) {
	side_by_side := true
	if "orientation" in obj || "direction" in obj {
		key := "orientation" in obj ? "orientation" : "direction"
		kp := field_path(path, key)
		o := req_string(obj[key], kp) or_return
		side_by_side = parse_orientation(o, kp) or_return
	} else if v, ok := obj["sideBySide"]; ok {
		side_by_side = req_bool(v, field_path(path, "sideBySide")) or_return
	}
	ratio := opt_number(obj, "ratio", 0.5, path) or_return
	ratio = clamp(ratio, 0.1, 0.9)

	av, bv: json.Value
	apath, bpath: string
	if cv, ok := obj["children"]; ok {
		cpath := field_path(path, "children")
		children := req_array(cv, cpath) or_return
		if len(children) != 2 {
			return nil, fail(cpath, "split requires exactly 2 children")
		}
		av, bv = children[0], children[1]
		apath, bpath = index_path(cpath, 0), index_path(cpath, 1)
	} else if "a" in obj && "b" in obj {
		av, bv = obj["a"], obj["b"]
		apath, bpath = field_path(path, "a"), field_path(path, "b")
	} else {
		return nil, fail(
			path,
			"split requires \"children\" (2 items) or \"a\" and \"b\"",
		)
	}
	first := build_widget(b, av, apath) or_return
	second, berr := build_widget(b, bv, bpath)
	if berr != nil {
		tui.widget_destroy(first)
		return nil, berr
	}
	return tui.new_split(side_by_side, first, second, ratio), nil
}

@(private)
build_label :: proc(
	b: ^Builder,
	obj: json.Object,
	path: string,
) -> (
	w: ^tui.Widget,
	err: Error,
) {
	lbl: ^tui.Label
	if mv, ok := obj["model"]; ok {
		mpath := field_path(path, "model")
		name := req_string(mv, mpath) or_return
		m, created := get_or_create(b, tui.Text_Model, name, mpath) or_return
		if created {
			tui.text_model_set(m, opt_string(obj, "text", "", path) or_return)
		}
		lbl = tui.new_label(m)
	} else {
		lbl = tui.new_label(opt_string(obj, "text", "", path) or_return)
	}
	plain, perr := opt_bool(obj, "plain", false, path)
	if perr != nil {
		tui.widget_destroy(lbl)
		return nil, perr
	}
	lbl.plain = plain
	target, terr := opt_string(obj, "target", "", path)
	if terr != nil {
		tui.widget_destroy(lbl)
		return nil, terr
	}
	if target != "" {
		append(
			&b.pending,
			Pending_Target{lbl, target, field_path(path, "target")},
		)
	}
	return lbl, nil
}

@(private)
build_button :: proc(
	b: ^Builder,
	obj: json.Object,
	path: string,
) -> (
	w: ^tui.Widget,
	err: Error,
) {
	label := text_or(obj, "label", "text", "button", path) or_return
	bid := opt_id(b, obj, "id", tui.ID_NONE, path) or_return
	closes := opt_bool(obj, "closes", false, path) or_return
	def := opt_bool(obj, "isDefault", false, path) or_return
	def = opt_bool(obj, "default", def, path) or_return
	action: ^tui.Action_Model
	if av, ok := obj["action"]; ok {
		apath := field_path(path, "action")
		name := req_string(av, apath) or_return
		action, _ = get_or_create(b, tui.Action_Model, name, apath) or_return
	}
	btn := tui.new_button(label, bid, closes)
	btn.is_default = def
	btn.action = action
	return btn, nil
}

// The model named by obj["model"] (created = whether to apply initial
// values), or nil (use the widget's own model; initial values apply).
@(private)
bound_model :: proc(
	b: ^Builder,
	$T: typeid,
	obj: json.Object,
	path: string,
) -> (
	m: ^T,
	init: bool,
	err: Error,
) {
	mv, ok := obj["model"]
	if !ok {
		return nil, true, nil
	}
	mpath := field_path(path, "model")
	name := req_string(mv, mpath) or_return
	return get_or_create(b, T, name, mpath)
}

@(private)
build_checkbox :: proc(
	b: ^Builder,
	obj: json.Object,
	path: string,
) -> (
	w: ^tui.Widget,
	err: Error,
) {
	label := text_or(obj, "label", "text", "checkbox", path) or_return
	m, init := bound_model(b, tui.Bool_Model, obj, path) or_return
	value := opt_bool(obj, "value", false, path) or_return
	cb := tui.new_checkbox(label, m)
	if init && "value" in obj {
		tui.bool_model_set(cb.model, value)
	}
	return cb, nil
}

@(private)
build_radio :: proc(
	b: ^Builder,
	obj: json.Object,
	path: string,
) -> (
	w: ^tui.Widget,
	err: Error,
) {
	iv := req_field(obj, "items", path) or_return
	items := req_string_array(iv, field_path(path, "items")) or_return
	m, init := bound_model(b, tui.Choice_Model, obj, path) or_return
	sel := opt_int(obj, "selected", -1, path) or_return
	rg := tui.new_radio_group(items, m)
	if init && sel >= 0 {
		tui.choice_model_set(rg.model, sel)
	}
	return rg, nil
}

@(private)
build_progress :: proc(
	b: ^Builder,
	obj: json.Object,
	path: string,
) -> (
	w: ^tui.Widget,
	err: Error,
) {
	m, init := bound_model(b, tui.Progress_Model, obj, path) or_return
	value := opt_number(obj, "value", -1, path) or_return
	label := opt_string(obj, "label", "", path) or_return
	show := opt_bool(obj, "showPercent", true, path) or_return
	width := opt_int(obj, "prefWidth", 30, path) or_return
	pb := tui.new_progress_bar(m)
	if init {
		if value >= 0 {
			tui.progress_model_set(pb.model, value)
		}
		if "label" in obj {
			tui.progress_model_set_label(pb.model, label)
		}
	}
	pb.show_percent = show
	pb.pref_width = width
	return pb, nil
}

@(private)
build_text_input :: proc(
	b: ^Builder,
	obj: json.Object,
	path: string,
) -> (
	w: ^tui.Widget,
	err: Error,
) {
	m, init := bound_model(b, tui.Text_Model, obj, path) or_return
	text := opt_text(obj, "text", "value", path) or_return
	password := opt_bool(obj, "password", false, path) or_return
	width := opt_int(obj, "prefWidth", 20, path) or_return
	max_len := opt_int(obj, "maxLength", 0, path) or_return
	ti := tui.new_text_input(m)
	if init && ("text" in obj || "value" in obj) {
		tui.text_model_set(ti.model, text)
	}
	ti.password = password
	ti.pref_width = width
	ti.max_length = max_len
	return ti, nil
}

@(private)
build_list_box :: proc(
	b: ^Builder,
	obj: json.Object,
	path: string,
) -> (
	w: ^tui.Widget,
	err: Error,
) {
	m, init := bound_model(b, tui.List_Model, obj, path) or_return
	items: []string
	if iv, ok := obj["items"]; ok {
		items = req_string_array(iv, field_path(path, "items")) or_return
	}
	sel := opt_int(obj, "selected", -1, path) or_return
	width := opt_int(obj, "prefWidth", 24, path) or_return
	height := opt_int(obj, "prefHeight", 8, path) or_return
	no_ta := opt_bool(obj, "noTypeahead", false, path) or_return
	lb := tui.new_list_box(m)
	if init {
		if "items" in obj {
			tui.list_model_set_items(lb.model, items)
		}
		if sel >= 0 {
			tui.list_model_set_selected(lb.model, sel)
		}
	}
	lb.pref_width = width
	lb.pref_height = height
	lb.no_typeahead = no_ta
	return lb, nil
}

// A drop-down list: "items" and "selected" fill the List_Model ("model").
// With "editable": true the field is a text model ("textModel", else its
// own); "text" sets it, and it starts as the selected item if not given.
@(private)
build_combo_box :: proc(
	b: ^Builder,
	obj: json.Object,
	path: string,
) -> (
	w: ^tui.Widget,
	err: Error,
) {
	m, init := bound_model(b, tui.List_Model, obj, path) or_return
	items: []string
	if iv, ok := obj["items"]; ok {
		items = req_string_array(iv, field_path(path, "items")) or_return
	}
	sel := opt_int(obj, "selected", -1, path) or_return
	editable := opt_bool(obj, "editable", false, path) or_return
	width := opt_int(obj, "prefWidth", 20, path) or_return
	max_rows := opt_int(obj, "maxRows", 8, path) or_return
	cb := tui.new_combo_box(m)
	if init {
		if "items" in obj {
			tui.list_model_set_items(cb.model, items)
		}
		if sel >= 0 {
			tui.list_model_set_selected(cb.model, sel)
		}
	}
	cb.editable = editable
	cb.pref_width = width
	cb.max_rows = max_rows
	if !editable {
		return cb, nil
	}
	tm, tinit := cb.text, true
	if tv, ok := obj["textModel"]; ok {
		tpath := field_path(path, "textModel")
		name := req_string(tv, tpath) or_return
		tm, tinit = get_or_create(b, tui.Text_Model, name, tpath) or_return
		cb.text = tm
		cb.input.model = tm
	}
	if tinit {
		if "text" in obj || "value" in obj {
			text := opt_text(obj, "text", "value", path) or_return
			tui.text_model_set(cb.text, text)
		} else {
			tui.text_model_set(cb.text, tui.list_model_current(cb.model))
		}
	}
	return cb, nil
}

@(private)
build_text_area :: proc(
	b: ^Builder,
	obj: json.Object,
	path: string,
) -> (
	w: ^tui.Widget,
	err: Error,
) {
	m, init := bound_model(b, tui.Text_Model, obj, path) or_return
	text := opt_text(obj, "text", "value", path) or_return
	read_only := opt_bool(obj, "readOnly", false, path) or_return
	ta := tui.new_text_area(m)
	if init && ("text" in obj || "value" in obj) {
		tui.text_model_set(ta.model, text)
	}
	ta.read_only = read_only
	return ta, nil
}
