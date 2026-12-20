package ovisiotui

// In-memory backend for headless tests.

import "core:strings"

Test_Backend :: struct {
	size:    Size,
	output:  strings.Builder, // everything written so far
	inputs:  [dynamic]string, // pending reads, owned copies
	current: string, // the slice returned by the last read
	resized: bool, // reported once by take_resize
}

test_backend_init :: proc(
	b: ^Test_Backend,
	w := 80,
	h := 25,
	allocator := context.allocator,
) {
	b.size = {w, h}
	b.output = strings.builder_make(allocator)
	b.inputs = make([dynamic]string, allocator)
}

test_backend_destroy :: proc(b: ^Test_Backend) {
	allocator := b.inputs.allocator
	for s in b.inputs {
		delete(s, allocator)
	}
	delete(b.inputs)
	delete(b.current, allocator)
	strings.builder_destroy(&b.output)
	b^ = {}
}

// Queue bytes to be returned by a later read (one read per call).
test_backend_feed :: proc(b: ^Test_Backend, s: string) {
	append(&b.inputs, strings.clone(s, b.inputs.allocator))
}

// Simulate a terminal resize: the App picks it up on its next poll.
test_backend_resize :: proc(b: ^Test_Backend, w, h: int) {
	b.size = {w, h}
	b.resized = true
}

// A Backend over `b`, which must outlive it.
test_backend :: proc(b: ^Test_Backend) -> Backend {
	return {
		data = b,
		size = test_backend_size,
		enter = test_backend_nop,
		leave = test_backend_nop,
		write = test_backend_write,
		read = test_backend_read,
		take_resize = test_backend_take_resize,
		quit_requested = test_backend_quit_requested,
	}
}

@(private = "file")
test_backend_size :: proc(data: rawptr) -> Size {
	return (^Test_Backend)(data).size
}

@(private = "file")
test_backend_nop :: proc(_: rawptr) {}

@(private = "file")
test_backend_write :: proc(data: rawptr, s: string) {
	strings.write_string(&(^Test_Backend)(data).output, s)
}

@(private = "file")
test_backend_take_resize :: proc(data: rawptr) -> bool {
	b := (^Test_Backend)(data)
	r := b.resized
	b.resized = false
	return r
}

@(private = "file")
test_backend_quit_requested :: proc(_: rawptr) -> bool {
	return false
}

@(private = "file")
test_backend_read :: proc(data: rawptr, _: int) -> []u8 {
	b := (^Test_Backend)(data)
	delete(b.current, b.inputs.allocator)
	b.current = ""
	if len(b.inputs) == 0 {
		return nil
	}
	b.current = pop_front(&b.inputs)
	return transmute([]u8)b.current
}
