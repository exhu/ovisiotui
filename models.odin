package ovisiotui

// Versioned models: widgets read and write them; applications pull changes by
// comparing `version`. Every mutation that changes the value bumps `version`.
//
// Models are owned by the application (or a json_ui document) and must
// outlive the widgets bound to them. String data is copied into the model
// and released by the matching `*_destroy` procedure.

import "base:runtime"
import "core:mem"

Model_Version :: distinct u32

// Use versioned_model_edit, then update fields, then versioned_model_commit or
// versioned_model_commit_no_change to mark transactions

Versioned_Model :: struct {
	version:      Model_Version,
	edit_started: bool,
}

versioned_model_init :: proc(vm: ^Versioned_Model) {
	vm.version = 1
	vm.edit_started = false
}

versioned_model_edit :: proc(vm: ^Versioned_Model) {
	assert(!vm.edit_started, "contains previously undeclared changes")
	vm.edit_started = true
}

versioned_model_commit :: proc(vm: ^Versioned_Model) {
	assert(vm.edit_started, "changes not previously declared")
	vm.version += 1
	vm.edit_started = false
}

versioned_model_commit_no_change :: proc(vm: ^Versioned_Model) {
	assert(vm.edit_started, "changes not previously declared")
	vm.edit_started = false
}


// Detects changes of a model since the last query: `changed(&w)`.
Watch :: struct {
	version: ^Model_Version,
	seen:    Model_Version,
}

// Watch any model (`Versioned_Model` or a struct embedding it with `using`).
watch :: proc "contextless" (m: ^Versioned_Model) -> Watch {
	return {version = &m.version, seen = max(Model_Version)}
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
model_version :: proc "contextless" (m: Model) -> Model_Version {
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
	using base: Versioned_Model,
	text:       string, // read-only: use text_model_set
	allocator:  runtime.Allocator,
}

text_model_init :: proc(
	m: ^Text_Model,
	text := "",
	allocator := context.allocator,
	loc := #caller_location,
) {
	versioned_model_init(m)
	m.allocator = allocator
	m.text = clone(text, allocator, loc)
}

text_model_destroy :: proc(m: ^Text_Model) {
	delete(m.text, m.allocator)
	m.text = ""
}

text_model_set :: proc(m: ^Text_Model, text: string, loc := #caller_location) {
	versioned_model_edit(m)
	if text == m.text {
		versioned_model_commit_no_change(m)
		return
	}
	// `text` may alias the current value: copy before freeing.
	s := clone(text, m.allocator, loc)
	delete(m.text, m.allocator)
	m.text = s
	versioned_model_commit(m)
}

// Explicitly zero the text bytes, free them and reset the model to "".
text_model_wipe :: proc(m: ^Text_Model) {
	versioned_model_edit(m)
	if len(m.text) == 0 {
		versioned_model_commit_no_change(m)
		return
	}
	mem.zero_explicit(raw_data(m.text), len(m.text))
	delete(m.text, m.allocator)
	m.text = ""
	versioned_model_commit(m)
}

// ---------------------------------------------------------------- bool --

Bool_Model :: struct {
	using base: Versioned_Model,
	value:      bool, // read-only: use bool_model_set / bool_model_toggle
}

bool_model_init :: proc(m: ^Bool_Model, value := false) {
	versioned_model_init(m)
	m.value = value
}

bool_model_set :: proc(m: ^Bool_Model, value: bool) {
	versioned_model_edit(m)
	if value != m.value {
		m.value = value
		versioned_model_commit(m)
	} else {
		versioned_model_commit_no_change(m)
	}
}

bool_model_toggle :: proc(m: ^Bool_Model) {
	versioned_model_edit(m)
	m.value = !m.value
	versioned_model_commit(m)
}

// -------------------------------------------------------------- choice --

// Selected index among alternatives (radio groups).
Choice_Model :: struct {
	using base: Versioned_Model,
	selected:   int, // read-only: use choice_model_set
}

choice_model_init :: proc(m: ^Choice_Model, selected := 0) {
	versioned_model_init(m)
	m.selected = selected
}

choice_model_set :: proc(m: ^Choice_Model, selected: int) {
	versioned_model_edit(m)
	if selected != m.selected {
		m.selected = selected
		versioned_model_commit(m)
	} else {
		versioned_model_commit_no_change(m)
	}
}

// ---------------------------------------------------------------- list --

// A list of strings with selection and scroll position (list boxes).
List_Model :: struct {
	using base: Versioned_Model,
	items:      [dynamic]string, // read-only: use the list_model_* procs
	selected:   int,
	top:        int,
}

list_model_init :: proc(
	m: ^List_Model,
	items: []string = nil,
	allocator := context.allocator,
	loc := #caller_location,
) {
	versioned_model_init(m)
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

// Replace all items (copied); keeps the selection in range and scrolls to
// top unless `keep_scroll` is set.
list_model_set_items :: proc(
	m: ^List_Model,
	items: []string,
	keep_scroll := false,
	loc := #caller_location,
) {
	versioned_model_edit(m)
	list_model_free_items(m)
	for it in items {
		append(&m.items, clone(it, m.items.allocator, loc))
	}
	m.selected = max(0, min(m.selected, len(m.items) - 1))
	if !keep_scroll {
		m.top = 0
	}
	versioned_model_commit(m)
}

list_model_set_selected :: proc(m: ^List_Model, sel: int) {
	versioned_model_edit(m)
	s := max(0, min(sel, len(m.items) - 1))
	if s != m.selected {
		m.selected = s
		versioned_model_commit(m)
	} else {
		versioned_model_commit_no_change(m)
	}
}

list_model_set_top :: proc(m: ^List_Model, t: int) {
	versioned_model_edit(m)
	if t != m.top {
		m.top = t
		versioned_model_commit(m)
	} else {
		versioned_model_commit_no_change(m)
	}
}

// Selected item text, or "" if the list is empty.
list_model_current :: proc "contextless" (m: ^List_Model) -> string {
	return len(m.items) > 0 ? m.items[m.selected] : ""
}

list_model_add :: proc(m: ^List_Model, s: string, loc := #caller_location) {
	versioned_model_edit(m)
	append(&m.items, clone(s, m.items.allocator, loc))
	versioned_model_commit(m)
}

list_model_clear :: proc(m: ^List_Model) {
	versioned_model_edit(m)
	list_model_free_items(m)
	m.selected = 0
	m.top = 0
	versioned_model_commit(m)
}

// ------------------------------------------------------------ progress --

// Progress 0..1 with an optional label.
Progress_Model :: struct {
	using base: Versioned_Model,
	value:      f64, // read-only: use progress_model_set
	label:      string, // read-only: use progress_model_set_label
	allocator:  runtime.Allocator,
}

progress_model_init :: proc(
	m: ^Progress_Model,
	allocator := context.allocator,
) {
	versioned_model_init(m)
	m.allocator = allocator
}

progress_model_destroy :: proc(m: ^Progress_Model) {
	delete(m.label, m.allocator)
	m.label = ""
}

progress_model_set :: proc(m: ^Progress_Model, value: f64) {
	versioned_model_edit(m)
	x := clamp(value, 0, 1)
	if x != m.value {
		m.value = x
		versioned_model_commit(m)
	} else {
		versioned_model_commit_no_change(m)
	}
}

progress_model_set_label :: proc(
	m: ^Progress_Model,
	label: string,
	loc := #caller_location,
) {
	versioned_model_edit(m)
	if label == m.label {
		versioned_model_commit_no_change(m)
		return
	}
	s := clone(label, m.allocator, loc)
	delete(m.label, m.allocator)
	m.label = s
	versioned_model_commit(m)
}

// -------------------------------------------------------------- action --

// Counts activations of a button; pull `count` to see how often it was
// pressed.
Action_Model :: struct {
	using base: Versioned_Model,
	count:      int,
}

action_model_init :: proc(m: ^Action_Model, count := 0) {
	versioned_model_init(m)
	m.count = count
}

action_model_trigger :: proc(m: ^Action_Model) {
	versioned_model_edit(m)
	m.count += 1
	versioned_model_commit(m)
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
