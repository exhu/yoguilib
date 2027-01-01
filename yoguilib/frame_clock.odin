package yoguilib

// One shot frame requests of animations, run together once per displayed
// frame.
//
// - After a frame whose buffer swap waits for the display, the next one is due
//   at once: the swap is the wait.
// - Otherwise (nothing drawn, no vsync, hidden window) it is due one display
//   period later, so that the event loop never spins.
// - A swap that should wait but returns at once several times in a row is not
//   trusted until the animations end.

import "base:runtime"

// Refresh rate used when the display does not report one.
FALLBACK_REFRESH_HZ :: 60

// Upper limit of `Frame_Time.dt_sec` for normal rates, so that animations do
// not jump after a stall.
@(private = "file")
MAX_DT_SEC :: 0.1
// Swaps that may return early in a row: they fill the driver's queue.
@(private = "file")
MAX_SHORT_GAPS :: 4

Frame_Entry :: struct {
	owner:        Timer_Owner,
	max_fps:      int,
	due_ns:       i64,
	last_ns:      i64,
	is_requested: bool,
	// No frame yet: `last_ns` is not a frame time.
	is_first:     bool,
}

Frame_Proc :: #type proc(data: rawptr, owner: Timer_Owner, time: Frame_Time)

// The zero value is usable and assumes `FALLBACK_REFRESH_HZ`.
Frame_Clock :: struct {
	entries:        [dynamic]Frame_Entry,
	// Display period; 0 for the fallback.
	period_ns:      i64,
	// Start time of the last frame.
	frame_ns:       i64,
	// Earliest time of the next frame.
	next_frame_ns:  i64,
	// The last swap should have waited for the display.
	expect_wait:    bool,
	swap_untrusted: bool,
	short_gaps:     int,
}

frame_clock_init :: proc(
	c: ^Frame_Clock,
	allocator := context.allocator,
	loc := #caller_location,
) {
	c^ = {}
	c.entries = make([dynamic]Frame_Entry, 0, 0, allocator, loc)
}

frame_clock_destroy :: proc(c: ^Frame_Clock) {
	delete(c.entries)
	c^ = {}
}

frame_clock_period_ns :: proc(c: ^Frame_Clock) -> i64 {
	if c.period_ns != 0 {
		return c.period_ns
	}
	return 1_000_000_000 / FALLBACK_REFRESH_HZ
}

// An unusable rate means `FALLBACK_REFRESH_HZ`.
frame_clock_set_refresh_hz :: proc(c: ^Frame_Clock, hz: f32) {
	usable: f64 = FALLBACK_REFRESH_HZ
	if hz >= 1 && hz <= 1000 {
		usable = f64(hz)
	}
	c.period_ns = i64(1e9 / usable)
}

// Requests one frame for `owner`, at most `max_fps` per second
// (`DISPLAY_FPS` = no limit). Requests for one frame are merged and the
// highest rate wins.
frame_clock_request :: proc(
	c: ^Frame_Clock,
	owner: Timer_Owner,
	max_fps: int,
	now: i64,
	loc := #caller_location,
) {
	assert(owner != nil, "frame owner must not be nil", loc)
	i := frame_index(c, owner)
	if i < 0 {
		if len(c.entries) == 0 {
			c.short_gaps = 0
			c.swap_untrusted = false
		}
		append(
			&c.entries,
			Frame_Entry{owner, max_fps, now, now, true, true},
			loc,
		)
		return
	}
	e := &c.entries[i]
	fps := max_fps
	if e.is_requested {
		if e.max_fps == DISPLAY_FPS || max_fps == DISPLAY_FPS {
			fps = DISPLAY_FPS
		} else {
			fps = max(e.max_fps, max_fps)
		}
	}
	e.max_fps = fps
	e.is_requested = true
}

// Drops the request of `owner`, if any.
frame_clock_cancel :: proc(c: ^Frame_Clock, owner: Timer_Owner) {
	if i := frame_index(c, owner); i >= 0 {
		ordered_remove(&c.entries, i)
	}
}

frame_clock_is_requested :: proc(
	c: ^Frame_Clock,
	owner: Timer_Owner,
) -> bool {
	i := frame_index(c, owner)
	return i >= 0 && c.entries[i].is_requested
}

// Milliseconds until the next frame, rounded up; -1 without a request.
frame_clock_next_wait_ms :: proc(c: ^Frame_Clock, now: i64) -> int {
	found := false
	earliest: i64
	for e in c.entries {
		if e.is_requested && (!found || e.due_ns < earliest) {
			earliest = e.due_ns
			found = true
		}
	}
	if !found {
		return -1
	}
	return wait_ms(max(earliest, c.next_frame_ns) - now)
}

// Calls `on_frame` for every owner whose frame is due; it requests again to
// continue. Returns true if there was one: call `frame_clock_end` after
// rendering.
frame_clock_run :: proc(
	c: ^Frame_Clock,
	now: i64,
	data: rawptr,
	on_frame: Frame_Proc,
) -> bool {
	if now < c.next_frame_ns {
		return false
	}
	runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()
	due := make([dynamic]Timer_Owner, context.temp_allocator)
	period := frame_clock_period_ns(c)
	for e in c.entries {
		// the nearest display frame is good enough for a limited rate
		if e.is_requested && e.due_ns - period / 2 <= now {
			append(&due, e.owner)
		}
	}
	if len(due) == 0 {
		return false
	}
	if c.expect_wait && now - c.frame_ns < period / 2 {
		c.short_gaps += 1
		c.swap_untrusted |= c.short_gaps >= MAX_SHORT_GAPS
	} else {
		c.short_gaps = 0
	}
	c.frame_ns = now

	for owner in due {
		// else cancelled by an earlier `on_frame`
		if i := frame_index(c, owner); i >= 0 {
			time := frame_advance(&c.entries[i], now, period)
			on_frame(data, owner, time)
		}
	}
	n := 0
	for e in c.entries {
		if e.is_requested {
			c.entries[n] = e
			n += 1
		}
	}
	resize(&c.entries, n)
	return true
}

// Ends the frame of `frame_clock_run`. `swap_waits`: it was drawn and the
// buffer swap is expected to have waited for the display.
frame_clock_end :: proc(c: ^Frame_Clock, swap_waits: bool) {
	c.expect_wait = swap_waits && !c.swap_untrusted
	if c.expect_wait {
		c.next_frame_ns = 0
		return
	}
	period := frame_clock_period_ns(c)
	next := c.next_frame_ns + period
	c.next_frame_ns = next if next > c.frame_ns else c.frame_ns + period
}

@(private = "file")
frame_index :: proc(c: ^Frame_Clock, owner: Timer_Owner) -> int {
	for e, i in c.entries {
		if e.owner == owner {
			return i
		}
	}
	return -1
}

// Consumes the request of `e` and returns the time of its frame.
@(private = "file")
frame_advance :: proc(e: ^Frame_Entry, now, period: i64) -> Frame_Time {
	limit: i64
	if e.max_fps != DISPLAY_FPS {
		limit = 1_000_000_000 / i64(e.max_fps)
	}
	interval := max(limit, period)
	elapsed := interval if e.is_first else now - e.last_ns
	interval_sec := f32(f64(interval) / 1e9)
	dt := min(
		max(MAX_DT_SEC, 2 * interval_sec),
		f32(f64(max(elapsed, 0)) / 1e9),
	)
	// counting from the due time keeps the average rate
	next := e.due_ns + limit
	e.due_ns = next if next > now else now + limit
	e.last_ns = now
	e.is_requested = false
	e.is_first = false
	return {now, dt}
}
