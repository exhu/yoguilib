package tests

import "core:math"
import "core:testing"

import yg "../yoguilib"

@(private = "file")
close :: proc(a, b: f32) -> bool {
	return abs(a - b) < 1e-4
}

@(test)
test_animation_timer_modes :: proc(t: ^testing.T) {
	timer: yg.Animation_Timer
	progress :: proc(timer: yg.Animation_Timer) -> f32 {
		return yg.animation_progress(timer)
	}
	update :: yg.animation_update

	yg.animation_start(&timer, 1, .Loop_Inclusive)
	update(&timer, 0.5)
	testing.expect(t, progress(timer) == 0)
	timer.running = true
	update(&timer, 0.5)
	testing.expect(t, close(progress(timer), 0.5))
	update(&timer, 0.5)
	testing.expect(t, close(progress(timer), 1))
	update(&timer, 0.25)
	testing.expect(t, close(progress(timer), 0.25))
	update(&timer, 0.9)
	testing.expect(t, close(progress(timer), 1))
	update(&timer, 0.2)
	testing.expect(t, close(progress(timer), 0.2))

	yg.animation_start(&timer, 1, .Loop)
	update(&timer, 0.5)
	update(&timer, 0.75)
	testing.expect(t, close(progress(timer), 0.25))

	yg.animation_start(&timer, 1, .Once)
	update(&timer, 0.6)
	update(&timer, 0.8)
	testing.expect(t, close(progress(timer), 1) && !timer.running)
	update(&timer, 0.5)
	testing.expect(t, close(progress(timer), 1))

	yg.animation_start(&timer, 1, .Ping_Pong)
	timer.running = true
	for want in ([]f32{0.5, 1, 0.5, 0}) {
		update(&timer, 0.5)
		testing.expect(t, close(progress(timer), want))
	}
}

@(test)
test_animation_timer_steps :: proc(t: ^testing.T) {
	timer: yg.Animation_Timer
	progress :: proc(timer: yg.Animation_Timer) -> f32 {
		return yg.animation_progress(timer)
	}
	step :: yg.animation_step_towards
	at :: yg.animation_is_at_target

	yg.animation_start(&timer, 1, .Once)
	testing.expect(t, at(timer, false) && !at(timer, true))
	step(&timer, 0.4, true)
	testing.expect(t, timer.running && close(progress(timer), 0.4))
	testing.expect(t, close(yg.animation_map(timer, 0.2, 1), 0.52))
	step(&timer, math.nan_f32(), true)
	yg.animation_update(&timer, math.nan_f32())
	testing.expect(t, close(progress(timer), 0.4))
	step(&timer, 0.2, false)
	testing.expect(t, timer.running && close(progress(timer), 0.2))
	step(&timer, 0.5, false)
	testing.expect(t, !timer.running && at(timer, false))

	yg.animation_set_duration(&timer, 0.5)
	step(&timer, 0.5, true)
	testing.expect(t, !timer.running && at(timer, true))
	yg.animation_stop(&timer)
	testing.expect(t, !timer.running && progress(timer) == 0)

	yg.animation_start(&timer, 1, .Once)
	timer.running = true
	yg.animation_update(&timer, 0.5)
	yg.animation_set_duration(&timer, 0)
	testing.expect(t, progress(timer) == 0 && at(timer, true))
	yg.animation_set_duration(&timer, math.nan_f32())
	testing.expect(t, progress(timer) == 0)

	yg.animation_start(&timer, 1, .Ping_Pong)
	timer.running = true
	yg.animation_update(&timer, 1.5)
	testing.expect(t, close(progress(timer), 0.5))
	yg.animation_set_duration(&timer, 1)
	testing.expect(t, close(progress(timer), 0.5))
	yg.animation_set_duration(&timer, 0.6)
	testing.expect(t, close(progress(timer), 0))
}

// A fake clock in nanoseconds.
Fake_Clock :: struct {
	now: i64,
}

fake_clock :: proc(c: ^Fake_Clock) -> yg.Clock {
	return {now = proc(data: rawptr) -> i64 {
			return (^Fake_Clock)(data).now
		}, data = c}
}

@(private = "file")
Fired :: struct {
	service: ^yg.Timer_Service,
	entries: [dynamic]yg.Timer_Entry,
	dts:     [dynamic]f32,
	// Run from inside the callback.
	stop:    yg.Timer_Id,
	start:   yg.Timer_Owner,
	started: yg.Timer_Id,
}

@(private = "file")
fire :: proc(f: ^Fired, now: i64) {
	clear(&f.entries)
	clear(&f.dts)
	yg.timer_fire_due(
		f.service,
		now,
		f,
		proc(data: rawptr, entry: yg.Timer_Entry, dt: f32) {
			f := (^Fired)(data)
			append(&f.entries, entry)
			append(&f.dts, dt)
			if entry.id == f.stop {
				yg.timer_stop(f.service, entry.id)
			}
			if f.start != nil {
				f.started = yg.timer_start(f.service, f.start, 10, .One_Shot)
				f.start = nil
			}
		},
	)
}

@(private = "file")
fired_destroy :: proc(f: ^Fired) {
	delete(f.entries)
	delete(f.dts)
}

@(test)
test_timer_service_waits_and_fires :: proc(t: ^testing.T) {
	clock := Fake_Clock{1_000_000_000}
	s: yg.Timer_Service
	yg.timer_service_init(&s)
	defer yg.timer_service_destroy(&s)
	s.clock = fake_clock(&clock)
	f := Fired{service = &s}
	defer fired_destroy(&f)
	a, b: yg.Controller

	testing.expect_value(t, yg.timer_next_wait_ms(&s, clock.now), -1)
	testing.expect(t, !yg.timer_has_due(&s, clock.now))
	repeat := yg.timer_start(&s, &a, yg.TIMER_60_FPS_MS, .Repeat)
	once := yg.timer_start(&s, &b, 500, .One_Shot)
	testing.expect(t, yg.timer_is_active(&s, repeat))
	testing.expect_value(t, yg.timer_next_wait_ms(&s, clock.now), 16)

	// rounded up, so that the loop does not spin
	clock.now += 15_100_000
	testing.expect_value(t, yg.timer_next_wait_ms(&s, clock.now), 1)
	testing.expect(t, !yg.timer_has_due(&s, clock.now))
	clock.now += 900_000
	testing.expect(t, yg.timer_has_due(&s, clock.now))
	testing.expect_value(t, yg.timer_next_wait_ms(&s, clock.now), 0)
	fire(&f, clock.now)
	testing.expect_value(t, len(f.entries), 1)
	testing.expect(t, f.entries[0].id == repeat && close(f.dts[0], 0.016))
	testing.expect_value(t, yg.timer_next_wait_ms(&s, clock.now), 16)

	// an overshoot keeps the next deadline on the grid
	clock.now += 20_000_000
	fire(&f, clock.now)
	testing.expect(t, len(f.entries) == 1 && close(f.dts[0], 0.02))
	testing.expect_value(t, yg.timer_next_wait_ms(&s, clock.now), 12)

	// no catching up after a stall
	clock.now += 500_000_000
	fire(&f, clock.now)
	testing.expect_value(t, len(f.entries), 2)
	testing.expect(t, !yg.timer_is_active(&s, once))
	testing.expect_value(t, yg.timer_next_wait_ms(&s, clock.now), 16)
	yg.timer_stop(&s, repeat)
	testing.expect_value(t, yg.timer_next_wait_ms(&s, clock.now), -1)
}

@(test)
test_timer_service_reentrancy_and_owners :: proc(t: ^testing.T) {
	clock := Fake_Clock{100_000_000}
	s: yg.Timer_Service
	defer yg.timer_service_destroy(&s)
	s.clock = fake_clock(&clock)
	f := Fired{service = &s}
	defer fired_destroy(&f)
	c, other: yg.Controller
	system: yg.Widget_System

	c_id := yg.timer_start(&s, &c, 16, .Repeat)
	s_id := yg.timer_start(&s, &system, 33, .Repeat)
	f.stop = yg.timer_start(&s, &other, 5, .Repeat)
	testing.expect_value(t, yg.timer_next_wait_ms(&s, clock.now), 5)
	clock.now += 5_000_000
	fire(&f, clock.now)
	testing.expect(t, !yg.timer_is_active(&s, f.stop))
	testing.expect_value(t, yg.timer_next_wait_ms(&s, clock.now), 11)

	yg.timer_stop_owner(&s, &c)
	testing.expect(
		t,
		!yg.timer_is_active(&s, c_id) && yg.timer_is_active(&s, s_id),
	)
	yg.timer_stop_owner(&s, &system)
	testing.expect_value(t, yg.timer_active_count(&s), 0)
}

@(test)
test_timer_service_many_and_ids :: proc(t: ^testing.T) {
	clock := Fake_Clock{1_000_000_000}
	s: yg.Timer_Service
	defer yg.timer_service_destroy(&s)
	s.clock = fake_clock(&clock)
	f := Fired{service = &s}
	defer fired_destroy(&f)
	c: yg.Controller

	ids: [40]yg.Timer_Id
	for &id in ids {
		id = yg.timer_start(&s, &c, 10, .One_Shot)
	}
	clock.now += 10_000_000
	fire(&f, clock.now)
	testing.expect_value(t, len(f.entries), len(ids))
	for e, i in f.entries {
		testing.expect_value(t, e.id, ids[i])
	}
	testing.expect_value(t, yg.timer_active_count(&s), 0)

	// interval 0, a start inside a callback and dt limited after a stall
	rep := yg.timer_start(&s, &c, 0, .Repeat)
	one := yg.timer_start(&s, &c, 0, .One_Shot)
	testing.expect_value(t, yg.timer_next_wait_ms(&s, clock.now), 0)
	clock.now += 500_000_000
	f.start = &c
	fire(&f, clock.now)
	testing.expect_value(t, len(f.dts), 2)
	testing.expect(t, close(f.dts[0], 0.1) && close(f.dts[1], 0.1))
	testing.expect(t, yg.timer_is_active(&s, rep))
	testing.expect(t, !yg.timer_is_active(&s, one))
	testing.expect(t, yg.timer_is_active(&s, f.started))

	// wrap around skips 0 and active ids
	s.last_id = max(yg.Timer_Id) - 1
	testing.expect_value(
		t,
		yg.timer_start(&s, &c, 10, .One_Shot),
		max(yg.Timer_Id),
	)
	s.last_id = rep - 1
	next := yg.timer_start(&s, &c, 10, .One_Shot)
	testing.expect(t, next != yg.INVALID_TIMER_ID && next != rep)
}

// Runs a `Frame_Clock` on a fake time.
@(private = "file")
Rig :: struct {
	clock:  yg.Frame_Clock,
	now:    i64,
	called: [dynamic]yg.Timer_Owner,
	last:   yg.Frame_Time,
	// Requested again by the callback, with their rates.
	again:  map[yg.Timer_Owner]int,
	cancel: yg.Timer_Owner,
}

@(private = "file")
rig_destroy :: proc(r: ^Rig) {
	yg.frame_clock_destroy(&r.clock)
	delete(r.called)
	delete(r.again)
}

@(private = "file")
rig_request :: proc(r: ^Rig, o: yg.Timer_Owner, fps := yg.DISPLAY_FPS) {
	yg.frame_clock_request(&r.clock, o, fps, r.now)
}

@(private = "file")
rig_frame :: proc(r: ^Rig, swap_waits: bool) -> bool {
	ran := yg.frame_clock_run(
		&r.clock,
		r.now,
		r,
		proc(data: rawptr, o: yg.Timer_Owner, time: yg.Frame_Time) {
			r := (^Rig)(data)
			append(&r.called, o)
			r.last = time
			if fps, ok := r.again[o]; ok {
				rig_request(r, o, fps)
			}
			if r.cancel != nil {
				yg.frame_clock_cancel(&r.clock, r.cancel)
			}
		},
	)
	if ran {
		yg.frame_clock_end(&r.clock, swap_waits)
	}
	return ran
}

@(private = "file")
rig_wait :: proc(r: ^Rig) -> int {
	return yg.frame_clock_next_wait_ms(&r.clock, r.now)
}

@(test)
test_frame_clock_requests :: proc(t: ^testing.T) {
	r := Rig{now = 1_000_000_000}
	defer rig_destroy(&r)
	a, b: yg.Controller

	testing.expect_value(t, rig_wait(&r), -1)
	testing.expect(t, !rig_frame(&r, false))
	rig_request(&r, &a)
	rig_request(&r, &a)
	rig_request(&r, &b)
	testing.expect_value(t, rig_wait(&r), 0)
	testing.expect(t, rig_frame(&r, false))
	testing.expect_value(t, len(r.called), 2)
	testing.expect(t, r.called[0] == &a && r.called[1] == &b)
	testing.expect_value(t, r.last.now_ns, r.now)
	// the first frame already moves by one display period
	testing.expect(t, close(r.last.dt_sec, 1.0 / 60))
	testing.expect(t, !yg.frame_clock_is_requested(&r.clock, &a))
	testing.expect_value(t, rig_wait(&r), -1)

	rig_request(&r, &a)
	yg.frame_clock_cancel(&r.clock, &a)
	testing.expect_value(t, rig_wait(&r), -1)

	clear(&r.called)
	r.now += 100_000_000
	rig_request(&r, &a)
	rig_request(&r, &b)
	r.cancel = &b
	rig_frame(&r, false)
	testing.expect(t, len(r.called) == 1 && r.called[0] == &a)
}

@(test)
test_frame_clock_without_waiting_swap :: proc(t: ^testing.T) {
	r := Rig{now = 1_000_000_000}
	defer rig_destroy(&r)
	yg.frame_clock_set_refresh_hz(&r.clock, 100)
	a: yg.Controller
	r.again[&a] = yg.DISPLAY_FPS

	rig_request(&r, &a)
	testing.expect(t, rig_frame(&r, false))
	testing.expect_value(t, rig_wait(&r), 10)
	r.now += 9_000_000
	testing.expect(t, rig_wait(&r) == 1 && !rig_frame(&r, false))
	// woken late: the next frame is not shifted by that
	r.now += 3_000_000
	testing.expect(t, rig_frame(&r, false))
	testing.expect(t, close(r.last.dt_sec, 0.012))
	testing.expect_value(t, rig_wait(&r), 8)
	r.now += 5_000_000_000
	testing.expect(t, rig_frame(&r, false))
	testing.expect(t, close(r.last.dt_sec, 0.1))
	testing.expect_value(t, rig_wait(&r), 10)

	for hz in ([]f32{0, math.nan_f32()}) {
		yg.frame_clock_set_refresh_hz(&r.clock, hz)
		testing.expect_value(
			t,
			yg.frame_clock_period_ns(&r.clock),
			16_666_666,
		)
	}
}

@(test)
test_frame_clock_waiting_swap :: proc(t: ^testing.T) {
	r := Rig{now = 1_000_000_000}
	defer rig_destroy(&r)
	a: yg.Controller
	r.again[&a] = yg.DISPLAY_FPS

	rig_request(&r, &a)
	for _ in 0 ..< 20 {
		testing.expect(t, rig_wait(&r) == 0 && rig_frame(&r, true))
		r.now += 16_600_000
	}
	quick := 0
	for rig_wait(&r) == 0 && quick < 10 {
		testing.expect(t, rig_frame(&r, true))
		r.now += 100_000
		quick += 1
	}
	testing.expect(t, quick < 10)
	for _ in 0 ..< 5 {
		wait := rig_wait(&r)
		testing.expect(t, wait >= 16 && wait <= 17)
		r.now += i64(wait) * 1_000_000
		testing.expect(t, rig_frame(&r, true))
	}

	// the next run trusts the swap again
	r.now += 20_000_000
	delete_key(&r.again, &a)
	testing.expect(t, rig_frame(&r, true))
	r.now += 20_000_000
	r.again[&a] = yg.DISPLAY_FPS
	rig_request(&r, &a)
	testing.expect(t, rig_frame(&r, true))
	testing.expect_value(t, rig_wait(&r), 0)
}

@(test)
test_frame_clock_max_fps :: proc(t: ^testing.T) {
	r := Rig{now = 1_000_000_000}
	defer rig_destroy(&r)
	slow, fast: yg.Controller
	r.again[&slow] = 25
	r.again[&fast] = yg.DISPLAY_FPS
	count :: proc(r: ^Rig, o: yg.Timer_Owner) -> (n: int) {
		for c in r.called {
			n += int(c == o)
		}
		return
	}

	rig_request(&r, &slow, 25)
	rig_request(&r, &fast)
	for _ in 0 ..< 120 {
		testing.expect(t, rig_frame(&r, true))
		r.now += 16_666_667
	}
	testing.expect_value(t, count(&r, &fast), 120)
	n := count(&r, &slow)
	testing.expect(t, n >= 49 && n <= 51)

	yg.frame_clock_cancel(&r.clock, &fast)
	clear(&r.called)
	for _ in 0 ..< 25 {
		r.now += i64(rig_wait(&r)) * 1_000_000
		testing.expect(t, rig_frame(&r, true))
	}
	testing.expect_value(t, count(&r, &slow), 25)
	testing.expect(t, rig_wait(&r) >= 39 && rig_wait(&r) <= 40)

	rig_request(&r, &slow, 10)
	testing.expect_value(t, r.clock.entries[0].max_fps, 25)
	rig_request(&r, &slow)
	testing.expect_value(t, r.clock.entries[0].max_fps, yg.DISPLAY_FPS)
}
