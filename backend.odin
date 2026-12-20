package ovisiotui

// Terminal abstraction: a small table of procedures over backend data, so
// the App runs on a real terminal (Ansi_Backend) or headless (Test_Backend).

Backend :: struct {
	data:           rawptr,
	// Current terminal size in cells.
	size:           proc(data: rawptr) -> Size,
	// Put the terminal in raw / alternate screen / mouse mode.
	enter:          proc(data: rawptr),
	// Restore the terminal.
	leave:          proc(data: rawptr),
	// Write output (escape sequences and text).
	write:          proc(data: rawptr, s: string),
	// Wait up to `timeout_ms` (-1 = forever) and return the available bytes
	// (empty on timeout or interruption). Valid until the next call.
	read:           proc(data: rawptr, timeout_ms: int) -> []u8,
	// True once if the terminal was resized since the last call.
	take_resize:    proc(data: rawptr) -> bool,
	// True if the process was asked to terminate (SIGTERM, SIGHUP).
	quit_requested: proc(data: rawptr) -> bool,
}

backend_size :: proc(b: Backend) -> Size {
	return b.size(b.data)
}

backend_enter :: proc(b: Backend) {
	b.enter(b.data)
}

backend_leave :: proc(b: Backend) {
	b.leave(b.data)
}

backend_write :: proc(b: Backend, s: string) {
	b.write(b.data, s)
}

backend_read :: proc(b: Backend, timeout_ms: int) -> []u8 {
	return b.read(b.data, timeout_ms)
}

backend_take_resize :: proc(b: Backend) -> bool {
	return b.take_resize(b.data)
}

backend_quit_requested :: proc(b: Backend) -> bool {
	return b.quit_requested(b.data)
}
