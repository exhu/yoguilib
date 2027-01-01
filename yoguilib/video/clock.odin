// Media time for video presentation.
package video

import "core:time"

// The media time at one moment.
Clock_State :: struct {
	// Microseconds.
	now_us: i64,
	// Media time is frozen.
	paused: bool,
	// Playback rate; 1 is real time.
	rate:   f32,
}

// Read only view of the media time. The presentation only samples it, on the
// main thread; the client controls it. A client with audio implements it from
// the audio device position, so that audio is the master clock; `sample` may
// read atomics written by an audio thread.
Media_Clock :: struct {
	sample: proc(data: rawptr) -> Clock_State,
	data:   rawptr,
}

// A source of monotonic microseconds; the zero value is the system's.
Time_Source :: struct {
	now_us: proc(data: rawptr) -> i64,
	data:   rawptr,
}

// A clock driven by a monotonic time source: `base + (source - anchor) * rate`
// while running and `base` while paused. The zero value is paused at 0 with
// rate 1. Main thread.
System_Clock :: struct {
	source:  Time_Source,
	base:    i64,
	anchor:  i64,
	// 0 means 1.
	rate:    f32,
	running: bool,
}

// `c` must stay where it is while the returned clock is in use.
system_clock_media :: proc(c: ^System_Clock) -> Media_Clock {
	return {proc(data: rawptr) -> Clock_State {
			c := (^System_Clock)(data)
			return {system_clock_now(c^), !c.running, system_clock_rate(c^)}
		}, c}
}

// Current media time in microseconds.
system_clock_now :: proc(c: System_Clock) -> i64 {
	if !c.running {
		return c.base
	}
	passed := f64(source_now(c.source) - c.anchor)
	return c.base + i64(passed * f64(system_clock_rate(c)))
}

system_clock_rate :: proc(c: System_Clock) -> f32 {
	return c.rate if c.rate != 0 else 1
}

// Freezes media time at its current value. No-op when paused.
system_clock_pause :: proc(c: ^System_Clock) {
	if c.running {
		c.base = system_clock_now(c^)
		c.running = false
	}
}

// Lets media time advance again. No-op when running.
system_clock_resume :: proc(c: ^System_Clock) {
	if !c.running {
		c.anchor = source_now(c.source)
		c.running = true
	}
}

// Jumps to `us`; keeps the paused or running state.
system_clock_seek :: proc(c: ^System_Clock, us: i64) {
	c.base = us
	c.anchor = source_now(c.source)
}

// Sets the rate (> 0); media time stays continuous.
system_clock_set_rate :: proc(
	c: ^System_Clock,
	rate: f32,
	loc := #caller_location,
) {
	assert(rate > 0, "clock rate must be > 0", loc)
	rebase(c)
	c.rate = rate
}

// Replaces the time source; media time stays continuous.
system_clock_set_source :: proc(c: ^System_Clock, source: Time_Source) {
	rebase(c)
	c.source = source
	c.anchor = source_now(source)
}

// Pts in microseconds of frame `index` at `fps` (> 0).
pts_from_frame :: proc(index: i64, fps: int) -> i64 {
	return index * 1_000_000 / i64(fps)
}

// Index of the frame nearest to `pts_us` at `fps` (> 0).
frame_from_pts :: proc(pts_us: i64, fps: int) -> i64 {
	return (pts_us * i64(fps) + 500_000) / 1_000_000
}

@(private = "file")
rebase :: proc(c: ^System_Clock) {
	if c.running {
		c.base = system_clock_now(c^)
		c.anchor = source_now(c.source)
	}
}

@(private = "file")
source_now :: proc(s: Time_Source) -> i64 {
	if s.now_us != nil {
		return s.now_us(s.data)
	}
	since := time.tick_diff(time.Tick{}, time.tick_now())
	return i64(since / time.Microsecond)
}
