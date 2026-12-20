#+build linux, darwin, freebsd, openbsd, netbsd
package ovisiotui

// POSIX termios + ANSI/xterm backend.

import "core:sync"
import "core:sys/posix"
import "core:terminal"

@(private = "file")
g_resized: bool
@(private = "file")
g_quit: bool

@(private = "file")
on_winch :: proc "c" (_: posix.Signal) {
	sync.atomic_store(&g_resized, true)
}

@(private = "file")
on_term :: proc "c" (_: posix.Signal) {
	sync.atomic_store(&g_quit, true)
}

// Alternate screen, hide cursor, mouse buttons + drag, SGR mouse encoding.
@(private = "file")
ENTER_SEQ ::
	"\x1b[?1049h\x1b[?25l\x1b[?1000h\x1b[?1002h\x1b[?1006h\x1b[2J"
@(private = "file")
LEAVE_SEQ ::
	"\x1b[0m\x1b[?1006l\x1b[?1002l\x1b[?1000l\x1b[?25h\x1b[?1049l"

Ansi_Backend :: struct {
	saved:  posix.termios,
	active: bool,
	rbuf:   [4096]u8,
}

// A Backend over the process' terminal (stdin/stdout). `b` must outlive it.
ansi_backend :: proc(b: ^Ansi_Backend) -> Backend {
	return {
		data = b,
		size = ansi_size,
		enter = ansi_enter,
		leave = ansi_leave,
		write = ansi_write,
		read = ansi_read,
		take_resize = ansi_take_resize,
		quit_requested = ansi_quit_requested,
	}
}

// True if the terminal advertises 24-bit colour (COLORTERM).
ansi_true_color_supported :: proc() -> bool {
	s := string(posix.getenv("COLORTERM"))
	return s == "truecolor" || s == "24bit"
}

@(private = "file")
ansi_size :: proc(_: rawptr) -> Size {
	if w, h, ok := terminal.get_terminal_size(); ok {
		return {w, h}
	}
	return {80, 25}
}

@(private = "file")
ansi_enter :: proc(data: rawptr) {
	b := (^Ansi_Backend)(data)
	if b.active {
		return
	}
	posix.tcgetattr(posix.STDIN_FILENO, &b.saved)
	raw := b.saved
	raw.c_iflag -= {.BRKINT, .ICRNL, .INPCK, .ISTRIP, .IXON}
	raw.c_oflag -= {.OPOST}
	raw.c_cflag += {.CS8}
	raw.c_lflag -= {.ECHO, .ICANON, .IEXTEN, .ISIG}
	raw.c_cc[.VMIN] = 0
	raw.c_cc[.VTIME] = 0
	posix.tcsetattr(posix.STDIN_FILENO, .TCSAFLUSH, &raw)

	sa := posix.sigaction_t {
		sa_handler = on_winch,
	}
	posix.sigaction(posix.Signal(posix.SIGWINCH), &sa, nil)
	st := posix.sigaction_t {
		sa_handler = on_term,
	}
	posix.sigaction(.SIGTERM, &st, nil)
	posix.sigaction(.SIGHUP, &st, nil)

	ansi_write(b, ENTER_SEQ)
	b.active = true
}

@(private = "file")
ansi_leave :: proc(data: rawptr) {
	b := (^Ansi_Backend)(data)
	if !b.active {
		return
	}
	ansi_write(b, LEAVE_SEQ)
	posix.tcsetattr(posix.STDIN_FILENO, .TCSAFLUSH, &b.saved)
	b.active = false
}

@(private = "file")
ansi_write :: proc(_: rawptr, s: string) {
	s := s
	for len(s) > 0 {
		n := posix.write(posix.STDOUT_FILENO, raw_data(s), uint(len(s)))
		if n < 0 {
			#partial switch posix.errno() {
			case .EINTR, .EAGAIN:
				continue
			}
			return
		}
		s = s[n:]
	}
}

@(private = "file")
ansi_read :: proc(data: rawptr, timeout_ms: int) -> []u8 {
	b := (^Ansi_Backend)(data)
	pf := posix.pollfd {
		fd     = posix.STDIN_FILENO,
		events = {.IN},
	}
	if posix.poll(&pf, 1, i32(timeout_ms)) <= 0 {
		return nil
	}
	n := posix.read(posix.STDIN_FILENO, &b.rbuf[0], len(b.rbuf))
	if n <= 0 {
		return nil
	}
	return b.rbuf[:n]
}

@(private = "file")
ansi_take_resize :: proc(_: rawptr) -> bool {
	return sync.atomic_exchange(&g_resized, false)
}

@(private = "file")
ansi_quit_requested :: proc(_: rawptr) -> bool {
	return sync.atomic_load(&g_quit)
}
