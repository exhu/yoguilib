package yoguilib

// Memory debugging: an optional tracking allocator for programs using the
// library. Build with `-define:YOGUILIB_TRACK_MEMORY=true` (`make debug`)
// and start `main` with
//
//	context.allocator = yg.memcheck_begin()
//
// When `main` returns, every allocation that was not freed (leak) and every
// free of memory not allocated by it (double or invalid free) is reported on
// stderr with its source location, and the process exits with status 1.
// Without the define this is a no-op.
//
// Only Odin allocations are seen, not those of SDL or the GL driver. Use
// after free is not visible to the tracker: build with `make asan`
// (`-sanitize:address`) for that.

import "base:runtime"
import "core:mem"

TRACK_MEMORY :: #config(YOGUILIB_TRACK_MEMORY, false)

@(private = "file")
g_tracking: mem.Tracking_Allocator

// Returns the allocator to install as `context.allocator`; reports at the
// end of the calling scope (see the comment above).
@(deferred_out = memcheck_end)
memcheck_begin :: proc() -> runtime.Allocator {
	when TRACK_MEMORY {
		mem.tracking_allocator_init(&g_tracking, context.allocator)
		// Record bad frees instead of panicking; they are reported at exit
		// with the leaks.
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
			runtime.exit(1)
		}
	}
}

// Write the report of `t` to stderr; true if there were no problems.
// Uses the runtime printers to keep `fmt` out of the library.
memcheck_report :: proc(t: ^mem.Tracking_Allocator) -> bool {
	leaks := len(t.allocation_map)
	bad := len(t.bad_free_array)
	if leaks == 0 && bad == 0 {
		runtime.print_string("memcheck: no leaks, no bad frees (peak ")
		runtime.print_int(int(t.peak_memory_allocated))
		runtime.print_string(" bytes, ")
		runtime.print_int(int(t.total_allocation_count))
		runtime.print_string(" allocations)\n")
		return true
	}
	if leaks > 0 {
		runtime.print_string("memcheck: ")
		runtime.print_int(leaks)
		runtime.print_string(" allocation(s) not freed:\n")
		for _, entry in t.allocation_map {
			runtime.print_string("  ")
			runtime.print_caller_location(entry.location)
			runtime.print_string(": leaked ")
			runtime.print_int(entry.size)
			runtime.print_string(" bytes\n")
		}
	}
	if bad > 0 {
		runtime.print_string("memcheck: ")
		runtime.print_int(bad)
		runtime.print_string(" bad free(s):\n")
		for entry in t.bad_free_array {
			runtime.print_string("  ")
			runtime.print_caller_location(entry.location)
			runtime.print_string(": freed memory which was not allocated\n")
		}
	}
	return false
}
