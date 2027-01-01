package tests

// Window tests which need no GL context; the others are in tests/gl.

import "core:testing"

import yg "../yoguilib"

// An expected assertion ends an inline test run, so skip there.
when !testing.INLINE {
	@(test)
	test_window_rejects_zero_width :: proc(t: ^testing.T) {
		testing.expect_assert(t, "window dimensions must be > 0")
		window: yg.Window
		yg.window_init(&window, "bad", 0, 100)
	}

	@(test)
	test_window_rejects_negative_height :: proc(t: ^testing.T) {
		testing.expect_assert(t, "window dimensions must be > 0")
		window: yg.Window
		yg.window_init(&window, "bad", 100, -5)
	}

	@(test)
	test_window_rejects_zero_scaling :: proc(t: ^testing.T) {
		testing.expect_assert(t, "scaling must be finite and > 0")
		window: yg.Window
		yg.window_set_units_scaling(&window, 0)
	}
}

@(test)
test_window_destroy_of_zero_window :: proc(t: ^testing.T) {
	window: yg.Window
	yg.window_destroy(&window)
	testing.expect_value(t, window, yg.Window{})
}
