package ovisiotui

// Frame and glyph sets.

// Characters for drawing a rectangular frame.
Frame_Set :: struct {
	tl, tr, bl, br, h, v:              rune,
	tee_l, tee_r, tee_t, tee_b, cross: rune,
}

// All glyphs used by widgets, so an ASCII theme can swap them.
Glyphs :: struct {
	single, double:                Frame_Set,
	shadow_fill:                   rune,
	desktop:                       rune,
	scroll_up, scroll_down:        rune,
	scroll_left, scroll_right:     rune,
	scroll_track, scroll_thumb:    rune,
	progress_full, progress_empty: rune,
	check_on, check_off:           string,
	menu_check:                    rune,
	radio_on, radio_off:           string,
	button_shadow_right:           rune,
	button_shadow_bottom:          rune,
	list_marker:                   rune,
}

UNICODE_SINGLE :: Frame_Set {
	'┌',
	'┐',
	'└',
	'┘',
	'─',
	'│',
	'├',
	'┤',
	'┬',
	'┴',
	'┼',
}
UNICODE_DOUBLE :: Frame_Set {
	'╔',
	'╗',
	'╚',
	'╝',
	'═',
	'║',
	'╠',
	'╣',
	'╦',
	'╩',
	'╬',
}
ASCII_FRAME :: Frame_Set{'+', '+', '+', '+', '-', '|', '+', '+', '+', '+', '+'}
ASCII_DOUBLE :: Frame_Set {
	'+',
	'+',
	'+',
	'+',
	'=',
	'|',
	'+',
	'+',
	'+',
	'+',
	'+',
}

UNICODE_GLYPHS :: Glyphs {
	single               = UNICODE_SINGLE,
	double               = UNICODE_DOUBLE,
	shadow_fill          = ' ',
	desktop              = '░',
	scroll_up            = '▲',
	scroll_down          = '▼',
	scroll_left          = '◄',
	scroll_right         = '►',
	scroll_track         = '░',
	scroll_thumb         = '█',
	progress_full        = '█',
	progress_empty       = '░',
	check_on             = "[X]",
	check_off            = "[ ]",
	radio_on             = "(•)",
	radio_off            = "( )",
	button_shadow_right  = '▄',
	button_shadow_bottom = '▀',
	list_marker          = '►',
	menu_check           = '✓',
}

ASCII_GLYPHS :: Glyphs {
	single               = ASCII_FRAME,
	double               = ASCII_DOUBLE,
	shadow_fill          = ' ',
	desktop              = '.',
	scroll_up            = '^',
	scroll_down          = 'v',
	scroll_left          = '<',
	scroll_right         = '>',
	scroll_track         = ':',
	scroll_thumb         = '#',
	progress_full        = '#',
	progress_empty       = '.',
	check_on             = "[X]",
	check_off            = "[ ]",
	radio_on             = "(*)",
	radio_off            = "( )",
	button_shadow_right  = ' ',
	button_shadow_bottom = ' ',
	list_marker          = '>',
	menu_check           = 'x',
}
