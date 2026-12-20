package ovisiotui

// Versioned models: widgets read and write them; applications pull changes by
// comparing `version`. Every mutation that changes the value bumps `version`.
//
// Models are owned by the application (or a json_ui document) and must
// outlive the widgets bound to them. String data is copied into the model
// and released by the matching `*_destroy` procedure.

import "base:runtime"

// Detects changes of a model since the last query: `changed(&w)`.
Watch :: struct {
	version: ^u32,
	seen:    u32,
}

// Watch any model (anything with a `version: u32` field).
watch :: proc "contextless" (m: ^$T) -> Watch {
	return {version = &m.version, seen = max(u32)}
}

// True (once) if the model changed since the previous call; also true on the
// first call.
changed :: proc "contextless" (w: ^Watch) -> bool {
	if w.seen == w.version^ {
		return false
	}
	w.seen = w.version^
	return true
}

// A reference to any model, used by the JSON UI loader.
Model :: union {
	^Text_Model,
	^Bool_Model,
	^Choice_Model,
	^List_Model,
	^Progress_Model,
	^Action_Model,
}

// Version of any model behind a `Model` reference (0 for nil).
model_version :: proc "contextless" (m: Model) -> u32 {
	switch v in m {
	case ^Text_Model:
		return v.version
	case ^Bool_Model:
		return v.version
	case ^Choice_Model:
		return v.version
	case ^List_Model:
		return v.version
	case ^Progress_Model:
		return v.version
	case ^Action_Model:
		return v.version
	}
	return 0
}

// Release the resources of any model (not the model memory itself).
model_destroy :: proc(m: Model) {
	switch v in m {
	case ^Text_Model:
		text_model_destroy(v)
	case ^List_Model:
		list_model_destroy(v)
	case ^Progress_Model:
		progress_model_destroy(v)
	case ^Bool_Model, ^Choice_Model, ^Action_Model:
	}
}

// ---------------------------------------------------------------- text --

Text_Model :: struct {
	version:   u32,
	text:      string, // read-only: use text_model_set
	allocator: runtime.Allocator,
}

text_model_init :: proc(
	m: ^Text_Model,
	text := "",
	allocator := context.allocator,
	loc := #caller_location,
) {
	m.allocator = allocator
	m.text = clone(text, allocator, loc)
}

text_model_destroy :: proc(m: ^Text_Model) {
	delete(m.text, m.allocator)
	m.text = ""
}

text_model_set :: proc(m: ^Text_Model, text: string, loc := #caller_location) {
	if text == m.text {
		return
	}
	// `text` may alias the current value: copy before freeing.
	s := clone(text, m.allocator, loc)
	delete(m.text, m.allocator)
	m.text = s
	m.version += 1
}

// ---------------------------------------------------------------- bool --

Bool_Model :: struct {
	version: u32,
	value:   bool, // read-only: use bool_model_set / bool_model_toggle
}

bool_model_init :: proc "contextless" (m: ^Bool_Model, value := false) {
	m.value = value
}

bool_model_set :: proc "contextless" (m: ^Bool_Model, value: bool) {
	if value != m.value {
		m.value = value
		m.version += 1
	}
}

bool_model_toggle :: proc "contextless" (m: ^Bool_Model) {
	m.value = !m.value
	m.version += 1
}

// -------------------------------------------------------------- choice --

// Selected index among alternatives (radio groups).
Choice_Model :: struct {
	version:  u32,
	selected: int, // read-only: use choice_model_set
}

choice_model_init :: proc "contextless" (m: ^Choice_Model, selected := 0) {
	m.selected = selected
}

choice_model_set :: proc "contextless" (m: ^Choice_Model, selected: int) {
	if selected != m.selected {
		m.selected = selected
		m.version += 1
	}
}

// ---------------------------------------------------------------- list --

// A list of strings with selection and scroll position (list boxes).
List_Model :: struct {
	version:  u32,
	items:    [dynamic]string, // read-only: use the list_model_* procs
	selected: int,
	top:      int,
}

list_model_init :: proc(
	m: ^List_Model,
	items: []string = nil,
	allocator := context.allocator,
	loc := #caller_location,
) {
	m.items = make([dynamic]string, 0, len(items), allocator, loc)
	for it in items {
		append(&m.items, clone(it, allocator, loc))
	}
}

list_model_destroy :: proc(m: ^List_Model) {
	list_model_free_items(m)
	delete(m.items)
	m.items = nil
}

@(private = "file")
list_model_free_items :: proc(m: ^List_Model) {
	for it in m.items {
		delete(it, m.items.allocator)
	}
	clear(&m.items)
}

list_model_len :: proc "contextless" (m: ^List_Model) -> int {
	return len(m.items)
}

// Replace all items (copied); keeps the selection in range, scrolls to top.
list_model_set_items :: proc(
	m: ^List_Model,
	items: []string,
	loc := #caller_location,
) {
	list_model_free_items(m)
	for it in items {
		append(&m.items, clone(it, m.items.allocator, loc))
	}
	m.selected = max(0, min(m.selected, len(m.items) - 1))
	m.top = 0
	m.version += 1
}

list_model_set_selected :: proc "contextless" (m: ^List_Model, sel: int) {
	s := max(0, min(sel, len(m.items) - 1))
	if s != m.selected {
		m.selected = s
		m.version += 1
	}
}

list_model_set_top :: proc "contextless" (m: ^List_Model, t: int) {
	if t != m.top {
		m.top = t
		m.version += 1
	}
}

// Selected item text, or "" if the list is empty.
list_model_current :: proc "contextless" (m: ^List_Model) -> string {
	return len(m.items) > 0 ? m.items[m.selected] : ""
}

list_model_add :: proc(m: ^List_Model, s: string, loc := #caller_location) {
	append(&m.items, clone(s, m.items.allocator, loc))
	m.version += 1
}

list_model_clear :: proc(m: ^List_Model) {
	list_model_free_items(m)
	m.selected = 0
	m.top = 0
	m.version += 1
}

// ------------------------------------------------------------ progress --

// Progress 0..1 with an optional label.
Progress_Model :: struct {
	version:   u32,
	value:     f64, // read-only: use progress_model_set
	label:     string, // read-only: use progress_model_set_label
	allocator: runtime.Allocator,
}

progress_model_init :: proc(
	m: ^Progress_Model,
	allocator := context.allocator,
) {
	m.allocator = allocator
}

progress_model_destroy :: proc(m: ^Progress_Model) {
	delete(m.label, m.allocator)
	m.label = ""
}

progress_model_set :: proc "contextless" (m: ^Progress_Model, value: f64) {
	x := clamp(value, 0, 1)
	if x != m.value {
		m.value = x
		m.version += 1
	}
}

progress_model_set_label :: proc(
	m: ^Progress_Model,
	label: string,
	loc := #caller_location,
) {
	if label == m.label {
		return
	}
	s := clone(label, m.allocator, loc)
	delete(m.label, m.allocator)
	m.label = s
	m.version += 1
}

// -------------------------------------------------------------- action --

// Counts activations of a button; pull `count` to see how often it was
// pressed.
Action_Model :: struct {
	version: u32,
	count:   int,
}

action_model_trigger :: proc "contextless" (m: ^Action_Model) {
	m.count += 1
	m.version += 1
}

// ------------------------------------------------------------- helpers --

// Copy a string; the empty string is not allocated.
@(private)
clone :: proc(
	s: string,
	allocator := context.allocator,
	loc := #caller_location,
) -> string {
	if len(s) == 0 {
		return ""
	}
	b := make([]u8, len(s), allocator, loc)
	copy(b, s)
	return string(b)
}
