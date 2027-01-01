package yoguilib

// Timer and frame types, and a time counter for animations.

import "core:math"
import sdl "vendor:sdl3"

// A source of monotonic nanoseconds; the zero value is SDL's clock.
Clock :: struct {
	now:  proc(data: rawptr) -> i64,
	data: rawptr,
}

clock_now_ns :: proc(clock: Clock) -> i64 {
	if clock.now != nil {
		return clock.now(clock.data)
	}
	return i64(sdl.GetTicksNS())
}

Timer_Mode :: enum u8 {
	One_Shot,
	Repeat,
}

// 0 is invalid or inactive.
Timer_Id :: distinct u32
INVALID_TIMER_ID :: Timer_Id(0)

// Standard interval of one frame at 60 fps, in milliseconds.
TIMER_60_FPS_MS :: 16

// Time of one animation frame, the same for everything animated in it.
Frame_Time :: struct {
	now_ns: i64,
	// Seconds since the previous frame of this animation, limited after a
	// stall; one frame interval for the first.
	dt_sec: f32,
}

// `max_fps` of frame requests: every frame the display shows.
DISPLAY_FPS :: 0

Animation_Wrap_Mode :: enum u8 {
	// Wraps continuously in [0, 1).
	Loop,
	// Reaches 1 for one update, then resets to 0.
	Loop_Inclusive,
	// Clamps at 1 and pauses.
	Once,
	// Bounces between 0 and 1.
	Ping_Pong,
}

// Time counter primarily for animations, in seconds. The zero value is paused
// and has no duration: call `animation_start`.
Animation_Timer :: struct {
	elapsed:  f32,
	duration: f32,
	mode:     Animation_Wrap_Mode,
	running:  bool,
}

// Sets duration and wrap mode and rewinds; stays as paused or running.
animation_start :: proc(
	t: ^Animation_Timer,
	duration: f32,
	mode: Animation_Wrap_Mode,
) {
	t.duration = duration
	t.mode = mode
	t.elapsed = 0
}

// Rewinds and pauses.
animation_stop :: proc(t: ^Animation_Timer) {
	t.running = false
	t.elapsed = 0
}

// Appends the seconds passed.
animation_update :: proc(t: ^Animation_Timer, step: f32) {
	if !t.running || !is_positive(t.duration) || !is_positive(step) {
		return
	}
	switch t.mode {
	case .Once:
		t.elapsed += step
		if t.elapsed >= t.duration {
			t.elapsed = t.duration
			t.running = false
		}
	case .Loop:
		t.elapsed = math.mod(t.elapsed + step, t.duration)
	case .Loop_Inclusive:
		// reset on the update after the duration, so that 1 can be seen
		if t.elapsed >= t.duration {
			t.elapsed = 0
		}
		t.elapsed = min(t.elapsed + step, t.duration)
	case .Ping_Pong:
		t.elapsed = math.mod(t.elapsed + step, 2 * t.duration)
	}
}

animation_set_duration :: proc(t: ^Animation_Timer, duration: f32) {
	t.duration = duration
	if !is_positive(duration) {
		t.elapsed = 0
	} else {
		limit := 2 * duration if t.mode == .Ping_Pong else duration
		t.elapsed = min(t.elapsed, limit)
	}
}

// Advances towards the duration (`forward`) or 0.
animation_step_towards :: proc(
	t: ^Animation_Timer,
	step: f32,
	forward: bool,
) {
	if !is_positive(t.duration) || !is_positive(step) {
		return
	}
	target := t.duration if forward else 0
	if t.elapsed < target {
		t.elapsed = min(t.elapsed + step, target)
	} else if t.elapsed > target {
		t.elapsed = max(t.elapsed - step, target)
	}
	t.running = t.elapsed != target
}

animation_is_at_target :: proc(t: Animation_Timer, forward: bool) -> bool {
	if !is_positive(t.duration) {
		return true
	}
	return t.elapsed >= t.duration if forward else t.elapsed <= 0
}

// In 0..1.
animation_progress :: proc(t: Animation_Timer) -> f32 {
	if !is_positive(t.duration) {
		return 0
	}
	p := t.elapsed / t.duration
	if t.mode == .Ping_Pong && p > 1 {
		p = 2 - p
	}
	return clamp(p, 0, 1)
}

// The progress mapped linearly into `lo`..`hi`.
animation_map :: proc(t: Animation_Timer, lo, hi: f32) -> f32 {
	return lo + (hi - lo) * animation_progress(t)
}

@(private = "file")
is_positive :: proc(v: f32) -> bool {
	return v > 0 && !math.is_inf(v)
}
