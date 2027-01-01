package tests

import "core:mem"
import "core:testing"

import yg "../yoguilib"

@(test)
test_memcheck_report :: proc(t: ^testing.T) {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	allocator := mem.tracking_allocator(&track)

	testing.expect(t, yg.memcheck_report(&track))
	leaked := new(int, allocator)
	// prints the report of one expected leak
	testing.expect(t, !yg.memcheck_report(&track))
	free(leaked, allocator)
	testing.expect(t, yg.memcheck_report(&track))
}
