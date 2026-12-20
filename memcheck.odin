package ovisiotui

// Memory debugging: an optional tracking allocator for programs using the
// library. Build with `-define:OVISIOTUI_TRACK_MEMORY=true` (`make debug`)
// and start `main` with
//
//	context.allocator = tui.memcheck_begin()
//
// When `main` returns, every allocation that was not freed (leak) and every
// free of memory not allocated by it (double or invalid free) is reported on
// stderr with its source location, and the process exits with status 1.
// Close the App before that (it restores the terminal), e.g. with a `defer`
// placed after the line above. Without the define this is a no-op.
//
// Use after free is not visible to the tracker: build with `make asan`
// (`-sanitize:address`) for that.

import "base:runtime"
import "core:fmt"
import "core:mem"
import "core:os"

TRACK_MEMORY :: #config(OVISIOTUI_TRACK_MEMORY, false)

_ :: os // only used when TRACK_MEMORY

@(private = "file")
g_tracking: mem.Tracking_Allocator

// Returns the allocator to install as `context.allocator`; reports at the
// end of the calling scope (see the package comment).
@(deferred_out = memcheck_end)
memcheck_begin :: proc() -> runtime.Allocator {
	when TRACK_MEMORY {
		mem.tracking_allocator_init(&g_tracking, context.allocator)
		// Record bad frees instead of panicking with the terminal still in
		// raw mode; they are reported at exit with the leaks.
		g_tracking.bad_free_callback =
			mem.tracking_allocator_bad_free_callback_add_to_array
		return mem.tracking_allocator(&g_tracking)
	} else {
		return context.allocator
	}
}

// Print the leak / bad free report; exits with status 1 on problems.
memcheck_end :: proc(_: runtime.Allocator) {
	when TRACK_MEMORY {
		free_all(context.temp_allocator)
		ok := memcheck_report(&g_tracking)
		mem.tracking_allocator_destroy(&g_tracking)
		if !ok {
			os.exit(1)
		}
	}
}

// Write the report of `t` to stderr; true if there were no problems.
memcheck_report :: proc(t: ^mem.Tracking_Allocator) -> bool {
	leaks := len(t.allocation_map)
	bad := len(t.bad_free_array)
	if leaks == 0 && bad == 0 {
		fmt.eprintfln(
			"memcheck: no leaks, no bad frees (peak %v bytes, %v allocations)",
			t.peak_memory_allocated,
			t.total_allocation_count,
		)
		return true
	}
	if leaks > 0 {
		fmt.eprintfln("memcheck: %v allocation(s) not freed:", leaks)
		for _, entry in t.allocation_map {
			fmt.eprintfln(
				"  %v: leaked %v bytes at %p",
				entry.location,
				entry.size,
				entry.memory,
			)
		}
	}
	if bad > 0 {
		fmt.eprintfln("memcheck: %v bad free(s):", bad)
		for entry in t.bad_free_array {
			fmt.eprintfln(
				"  %v: freed %p which was not allocated",
				entry.location,
				entry.memory,
			)
		}
	}
	return false
}
