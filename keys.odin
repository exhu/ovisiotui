package ovisiotui

// Key and mouse event types.

Key :: enum u8 {
	None,
	Character,
	Enter,
	Tab,
	Backtab,
	Escape,
	Backspace,
	Delete,
	Insert,
	Up,
	Down,
	Left,
	Right,
	Home,
	End,
	Page_Up,
	Page_Down,
	F1,
	F2,
	F3,
	F4,
	F5,
	F6,
	F7,
	F8,
	F9,
	F10,
	F11,
	F12,
}

// Bit order matches the xterm modifier encoding (value - 1).
Mod :: enum u8 {
	Shift,
	Alt,
	Ctrl,
}

Mods :: bit_set[Mod;u8]

Key_Event :: struct {
	key:  Key,
	ch:   rune, // for Key.Character: the (lower-case for Ctrl) character
	mods: Mods,
}

// True for a plain printable character (no Ctrl/Alt).
key_printable :: proc "contextless" (k: Key_Event) -> bool {
	if k.key != .Character || k.mods & {.Ctrl, .Alt} != {} {
		return false
	}
	return k.ch >= 32 && k.ch != 127
}

key_is_char :: proc "contextless" (k: Key_Event, c: rune, m: Mods) -> bool {
	return k.key == .Character && k.ch == c && k.mods == m
}

Mouse_Kind :: enum u8 {
	Press,
	Release,
	Drag,
	Move,
	Wheel_Up,
	Wheel_Down,
}

Mouse_Event :: struct {
	kind:   Mouse_Kind,
	button: u8, // 0 left, 1 middle, 2 right
	x, y:   int, // 0-based cell
	mods:   Mods,
	clicks: int, // 1 = single, 2 = double click (set by the App)
}
