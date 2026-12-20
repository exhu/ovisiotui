package ovisiotui

// Event type, terminal input parser and event queue.

import "core:unicode/utf8"

Event_Kind :: enum u8 {
	None,
	Key, // key press: `key`
	Mouse, // mouse press/release/drag/wheel: `mouse`
	Resize, // terminal resized: `size`
	Timer, // poll() timeout elapsed (or a posted timer)
	Activated, // a widget (button, list item, menu item...) fired: `id`
	Dialog_Closed, // modal dialog closed: `id` is its result, `dialog` it
	Quit, // request to terminate (Ctrl-C or hangup)
}

Event :: struct {
	kind:    Event_Kind,
	key:     Key_Event,
	mouse:   Mouse_Event,
	size:    Size,
	id:      int,
	// Set on Dialog_Closed: the dialog that closed. Compare the pointer
	// only: its owner may already have destroyed it.
	dialog:  ^Dialog,
	handled: bool, // set when the library already acted on this event
}

event_key :: proc "contextless" (k: Key_Event) -> Event {
	return {kind = .Key, key = k}
}

event_mouse :: proc "contextless" (m: Mouse_Event) -> Event {
	return {kind = .Mouse, mouse = m}
}

event_resize :: proc "contextless" (s: Size) -> Event {
	return {kind = .Resize, size = s}
}

event_of :: proc "contextless" (kind: Event_Kind, id := 0) -> Event {
	return {kind = kind, id = id}
}

event_dialog_closed :: proc "contextless" (
	dlg: ^Dialog,
	result: int,
) -> Event {
	return {kind = .Dialog_Closed, id = result, dialog = dlg}
}

// FIFO of pending events.
Event_Queue :: struct {
	items: [dynamic]Event,
	head:  int,
}

queue_init :: proc(q: ^Event_Queue, allocator := context.allocator) {
	q.items = make([dynamic]Event, allocator)
	q.head = 0
}

queue_destroy :: proc(q: ^Event_Queue) {
	delete(q.items)
	q^ = {}
}

queue_post :: proc(q: ^Event_Queue, e: Event) {
	append(&q.items, e)
}

queue_empty :: proc(q: ^Event_Queue) -> bool {
	return q.head >= len(q.items)
}

queue_len :: proc(q: ^Event_Queue) -> int {
	return len(q.items) - q.head
}

queue_pop :: proc(q: ^Event_Queue) -> Event {
	e := q.items[q.head]
	q.head += 1
	if q.head == len(q.items) {
		clear(&q.items)
		q.head = 0
	}
	return e
}

// Incremental parser turning terminal bytes into events (keys, SGR mouse).
Input_Parser :: struct {
	buf: [dynamic]u8,
}

parser_init :: proc(p: ^Input_Parser, allocator := context.allocator) {
	p.buf = make([dynamic]u8, allocator)
}

parser_destroy :: proc(p: ^Input_Parser) {
	delete(p.buf)
	p^ = {}
}

// True while an incomplete sequence is buffered.
parser_pending :: proc(p: ^Input_Parser) -> bool {
	return len(p.buf) != 0
}

// Feed bytes and append the completed events to `out`. A trailing lone ESC
// is kept until `parser_flush_pending`.
parser_feed :: proc(p: ^Input_Parser, data: []u8, out: ^[dynamic]Event) {
	append(&p.buf, ..data)
	pos := 0
	for pos < len(p.buf) {
		e, n := parse_one(p.buf[pos:])
		if n == 0 {
			break // incomplete
		}
		pos += n
		if e.kind != .None {
			append(out, e)
		}
	}
	remove_range(&p.buf, 0, pos)
}

// Called after an input timeout: an incomplete sequence beginning with ESC
// is a plain Escape key.
parser_flush_pending :: proc(p: ^Input_Parser, out: ^[dynamic]Event) {
	if len(p.buf) > 0 && p.buf[0] == 27 {
		append(out, event_key({key = .Escape}))
		ordered_remove(&p.buf, 0)
		parser_feed(p, nil, out)
	}
	clear(&p.buf)
}

@(private = "file")
parse_one :: proc(buf: []u8) -> (Event, int) {
	if buf[0] == 27 {
		return parse_esc(buf)
	}
	return parse_char(buf, {}, 0)
}

@(private = "file")
parse_char :: proc(buf: []u8, mods: Mods, off: int) -> (e: Event, n: int) {
	b := buf[off]
	if b < 0x80 {
		return event_key(ctrl_key(b, mods)), off + 1
	}
	size := b >= 0xF0 ? 4 : b >= 0xE0 ? 3 : b >= 0xC0 ? 2 : 1
	if len(buf) < off + size {
		return {}, 0
	}
	c, _ := utf8.decode_rune(buf[off:off + size])
	if c == utf8.RUNE_ERROR {
		c = '?'
	}
	return event_key({key = .Character, ch = c, mods = mods}), off + size
}

@(private = "file")
ctrl_key :: proc(b: u8, mods: Mods) -> Key_Event {
	switch b {
	case 9:
		return {key = .Tab, mods = mods}
	case 10, 13:
		return {key = .Enter, mods = mods}
	case 8, 127:
		return {key = .Backspace, mods = mods}
	case 0:
		return {key = .Character, ch = ' ', mods = mods + {.Ctrl}}
	case 1 ..< 32:
		ch := 'a' + rune(b) - 1
		return {key = .Character, ch = ch, mods = mods + {.Ctrl}}
	}
	return {key = .Character, ch = rune(b), mods = mods}
}

@(private = "file")
ss3_key :: proc(b: u8) -> Key {
	switch b {
	case 'P':
		return .F1
	case 'Q':
		return .F2
	case 'R':
		return .F3
	case 'S':
		return .F4
	case 'A':
		return .Up
	case 'B':
		return .Down
	case 'C':
		return .Right
	case 'D':
		return .Left
	case 'H':
		return .Home
	case 'F':
		return .End
	}
	return .None
}

@(private = "file")
parse_esc :: proc(buf: []u8) -> (e: Event, n: int) {
	if len(buf) < 2 {
		return {}, 0
	}
	switch buf[1] {
	case '[':
		return parse_csi(buf)
	case 'O':
		if len(buf) < 3 {
			return {}, 0
		}
		if k := ss3_key(buf[2]); k != .None {
			e = event_key({key = k})
		}
		return e, 3
	case 27:
		// ESC ESC: treat the first one as the Escape key.
		return event_key({key = .Escape}), 1
	}
	return parse_char(buf, {.Alt}, 1) // Alt + char
}

@(private = "file")
tilde_key :: proc(n: int) -> Key {
	switch n {
	case 1, 7:
		return .Home
	case 2:
		return .Insert
	case 3:
		return .Delete
	case 4, 8:
		return .End
	case 5:
		return .Page_Up
	case 6:
		return .Page_Down
	case 11:
		return .F1
	case 12:
		return .F2
	case 13:
		return .F3
	case 14:
		return .F4
	case 15:
		return .F5
	case 17:
		return .F6
	case 18:
		return .F7
	case 19:
		return .F8
	case 20:
		return .F9
	case 21:
		return .F10
	case 23:
		return .F11
	case 24:
		return .F12
	}
	return .None
}

@(private = "file")
parse_csi :: proc(buf: []u8) -> (e: Event, n: int) {
	i := 2
	for i < len(buf) && buf[i] >= 0x20 && buf[i] <= 0x3F {
		i += 1
	}
	if i >= len(buf) {
		return {}, 0
	}
	fin := buf[i]
	params := buf[2:i]
	consumed := i + 1
	if len(params) > 0 && params[0] == '<' && (fin == 'M' || fin == 'm') {
		return parse_sgr_mouse(params[1:], fin == 'm'), consumed
	}

	// Up to two numeric parameters are relevant: key code and modifiers.
	nums: [2]int
	count := 0
	{
		cur := -1
		for ch in params {
			switch ch {
			case '0' ..= '9':
				cur = max(cur, 0) * 10 + int(ch - '0')
			case ';':
				if count < len(nums) {
					nums[count] = max(cur, 0)
				}
				count += 1
				cur = -1
			}
		}
		if count < len(nums) {
			nums[count] = max(cur, 0)
		}
		count += 1
	}
	mods: Mods
	if count >= 2 && nums[1] > 1 {
		mods = transmute(Mods)u8((nums[1] - 1) & 7)
	}
	k := Key.None
	switch fin {
	case 'A':
		k = .Up
	case 'B':
		k = .Down
	case 'C':
		k = .Right
	case 'D':
		k = .Left
	case 'H':
		k = .Home
	case 'F':
		k = .End
	case 'P':
		k = .F1
	case 'Q':
		k = .F2
	case 'S':
		k = .F4
	case 'Z':
		k = .Backtab
		mods += {.Shift}
	case '~':
		k = tilde_key(nums[0])
	}
	if k != .None {
		e = event_key({key = k, mods = mods})
	}
	return e, consumed
}

@(private = "file")
parse_sgr_mouse :: proc(p: []u8, release: bool) -> Event {
	v: [3]int
	idx := 0
	loop: for ch in p {
		switch ch {
		case ';':
			idx += 1
			if idx > 2 {
				break loop
			}
		case '0' ..= '9':
			v[idx] = v[idx] * 10 + int(ch - '0')
		}
	}
	cb := v[0]
	m := Mouse_Event {
		x      = v[1] - 1,
		y      = v[2] - 1,
		clicks = 1,
	}
	if cb & 4 != 0 {
		m.mods += {.Shift}
	}
	if cb & 8 != 0 {
		m.mods += {.Alt}
	}
	if cb & 16 != 0 {
		m.mods += {.Ctrl}
	}
	if cb & 64 != 0 {
		m.kind = cb & 1 != 0 ? .Wheel_Down : .Wheel_Up
	} else {
		m.button = u8(cb & 3)
		if cb & 32 != 0 {
			m.kind = m.button == 3 ? .Move : .Drag
		} else {
			m.kind = release ? .Release : .Press
		}
		if m.button == 3 {
			m.button = 0
		}
	}
	return event_mouse(m)
}
