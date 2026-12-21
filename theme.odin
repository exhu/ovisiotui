package ovisiotui

// Theme: named style slots and glyph sets. A Theme is a plain value; its
// strings are expected to be literals (built-in themes) or to outlive it.

Theme :: struct {
	name:                string,
	glyphs:              Glyphs,
	shadows:             bool,
	// Use the double frame for the focused/modal window (Turbo Vision).
	double_frame_active: bool,
	desktop:             Style,
	window:              Style, // window interior (labels, text)
	frame:               Style,
	frame_active:        Style,
	title:               Style,
	shadow:              Style,
	button:              Style,
	button_default:      Style,
	button_focus:        Style,
	button_disabled:     Style,
	button_shadow:       Style,
	button_hotkey:       Style,
	hotkey:              Style, // hotkey letter in labels
	input:               Style,
	input_focus:         Style,
	input_selection:     Style,
	disabled:            Style,
	check:               Style, // clusters (check boxes, radio groups)
	check_focus:         Style,
	check_hotkey:        Style,
	check_disabled:      Style,
	list_item:           Style,
	list_selected:       Style,
	list_focused:        Style,
	scrollbar:           Style,
	scroll_thumb:        Style,
	progress:            Style,
	progress_done:       Style,
	menu:                Style,
	menu_selected:       Style,
	menu_hotkey:         Style,
	menu_disabled:       Style,
	status:              Style,
	status_hotkey:       Style,
	error:               Style,
}
