package tests

import "core:testing"
import "core:thread"

import yg "../yoguilib"

@(private = "file")
user :: proc(id: int, no_repeat := false) -> yg.App_Event {
	return {
		data = yg.User_Data{id = yg.Event_Id(id)},
		no_repeat = no_repeat,
	}
}

@(private = "file")
motion :: proc(i: int) -> yg.App_Event {
	return {data = yg.Mouse_Motion_Data{x = f32(i), y = f32(i * 2)}}
}

@(private = "file")
take_id :: proc(bus: ^yg.Message_Bus) -> int {
	ev, ok := yg.bus_get(bus)
	return int(ev.data.(yg.User_Data).id) if ok else 0
}

@(private = "file")
drain :: proc(bus: ^yg.Message_Bus) {
	for {
		ev := yg.bus_get(bus) or_break
		yg.event_destroy(&ev)
	}
}

@(test)
test_bus_fifo :: proc(t: ^testing.T) {
	bus: yg.Message_Bus
	yg.bus_init(&bus)
	defer yg.bus_destroy(&bus)

	testing.expect(t, !yg.bus_has_pending(&bus))
	_, ok := yg.bus_get(&bus)
	testing.expect(t, !ok)
	yg.bus_send(&bus, user(1))
	yg.bus_send(&bus, user(2))
	testing.expect_value(t, take_id(&bus), 1)
	testing.expect_value(t, take_id(&bus), 2)
	yg.bus_send(&bus, user(3))
	testing.expect_value(t, take_id(&bus), 3)
	testing.expect(t, !yg.bus_has_pending(&bus))
	// events left behind are destroyed with the bus
	yg.bus_send(&bus, yg.event_text_input(0, "left over"))
}

@(test)
test_bus_no_repeat :: proc(t: ^testing.T) {
	bus: yg.Message_Bus
	yg.bus_init(&bus)
	defer yg.bus_destroy(&bus)
	redraw := proc(window: u32, once: bool) -> yg.App_Event {
		return {
			data = yg.Window_Data{kind = .Redraw, window_id = window},
			no_repeat = once,
		}
	}

	yg.bus_send(&bus, redraw(0, false))
	yg.bus_send(&bus, redraw(0, false))
	testing.expect_value(t, yg.bus_length(&bus), 2)
	drain(&bus)

	// suppressed also behind other events
	quit := yg.App_Event{data = yg.Quit_Data{}}
	yg.bus_send(&bus, motion(1))
	yg.bus_send(&bus, quit)
	yg.bus_send(&bus, motion(2))
	quit.no_repeat = true
	yg.bus_send(&bus, quit)
	yg.bus_send(&bus, quit)
	testing.expect_value(t, yg.bus_length(&bus), 3)
	drain(&bus)

	yg.bus_send(&bus, redraw(1, true))
	yg.bus_send(&bus, redraw(2, true))
	yg.bus_send(&bus, redraw(1, true))
	yg.bus_send(&bus, user(10, true))
	yg.bus_send(&bus, user(10, true))
	yg.bus_send(&bus, user(20, true))
	testing.expect_value(t, yg.bus_length(&bus), 4)
	drain(&bus)

	// a suppressed event is destroyed
	first := yg.event_text_input(1, "same")
	second := yg.event_text_input(1, "same")
	second.no_repeat = true
	yg.bus_send(&bus, first)
	yg.bus_send(&bus, second)
	testing.expect_value(t, yg.bus_length(&bus), 1)
	drain(&bus)
}

// Motion is never merged and steady traffic does not grow the queue; bursts
// are given back once drained.
@(test)
test_bus_capacity :: proc(t: ^testing.T) {
	bus: yg.Message_Bus
	yg.bus_init(&bus)
	defer yg.bus_destroy(&bus)
	capacity := yg.bus_capacity(&bus)

	for i in 0 ..< 4 {
		yg.bus_send(&bus, motion(i))
	}
	in_order := true
	for i in 4 ..< 10_004 {
		ev, _ := yg.bus_get(&bus)
		m := ev.data.(yg.Mouse_Motion_Data)
		in_order &&= m.x == f32(i - 4) && m.y == f32((i - 4) * 2)
		yg.bus_send(&bus, motion(i))
	}
	testing.expect(t, in_order)
	testing.expect_value(t, yg.bus_capacity(&bus), capacity)
	testing.expect_value(t, yg.bus_length(&bus), 4)
	drain(&bus)

	for i in 1 ..= 300 {
		yg.bus_send(&bus, user(i))
	}
	testing.expect(t, yg.bus_capacity(&bus) > 256)
	for i in 1 ..= 300 {
		testing.expect_value(t, take_id(&bus), i)
	}
	testing.expect_value(t, yg.bus_capacity(&bus), capacity)
}

@(private = "file")
Wake_Record :: struct {
	calls:   int,
	succeed: bool,
}

@(test)
test_bus_wake :: proc(t: ^testing.T) {
	bus: yg.Message_Bus
	yg.bus_init(&bus)
	defer yg.bus_destroy(&bus)
	record := Wake_Record{succeed = true}
	bus.wake = proc(data: rawptr) -> bool {
		r := (^Wake_Record)(data)
		r.calls += 1
		return r.succeed
	}
	bus.wake_data = &record

	// the main thread needs no wake
	yg.bus_bind_main_thread(&bus)
	yg.bus_send(&bus, user(1))
	testing.expect_value(t, record.calls, 0)
	testing.expect(t, !yg.bus_prepare_to_wait(&bus))
	drain(&bus)
	testing.expect(t, yg.bus_prepare_to_wait(&bus))

	// any other one wakes once until the next wait
	yg.bus_unbind_main_thread(&bus)
	yg.bus_send(&bus, user(2))
	yg.bus_send(&bus, user(3))
	testing.expect_value(t, record.calls, 1)
	testing.expect(t, !yg.bus_prepare_to_wait(&bus))
	drain(&bus)
	testing.expect(t, yg.bus_prepare_to_wait(&bus))

	// a failed wake is tried again
	record = {}
	yg.bus_send(&bus, user(4))
	yg.bus_send(&bus, user(5))
	testing.expect_value(t, record.calls, 2)
}

@(test)
test_bus_stats :: proc(t: ^testing.T) {
	bus: yg.Message_Bus
	yg.bus_init(&bus)
	defer yg.bus_destroy(&bus)
	now: i64 = 1_000_000_000
	clock := yg.Clock {
		now = proc(data: rawptr) -> i64 {return (^i64)(data)^},
		data = &now,
	}
	yg.bus_set_stats_enabled(&bus, true)
	yg.bus_set_clock(&bus, clock)

	yg.bus_send(&bus, user(1, true))
	yg.bus_send(&bus, user(1, true))
	yg.bus_send(&bus, user(2))
	yg.bus_send(&bus, user(3))
	now += 1_050_000_000
	yg.bus_send(&bus, user(4))
	s := yg.bus_stats(&bus)
	testing.expect_value(t, s.posted, 4)
	testing.expect_value(t, s.suppressed, 1)
	testing.expect_value(t, s.max_per_second, 3)
	testing.expect(t, s.elapsed_seconds >= 1)
	testing.expect(t, s.avg_per_second > 0 && s.avg_per_second <= 4)

	yg.bus_set_stats_enabled(&bus, false)
	yg.bus_send(&bus, user(5))
	testing.expect_value(t, yg.bus_stats(&bus).posted, 4)
	yg.bus_set_stats_enabled(&bus, true)
	yg.bus_send(&bus, user(6))
	testing.expect_value(t, yg.bus_stats(&bus).posted, 5)
}

// Many senders, one receiver; each sender's events stay in order.
@(test)
test_bus_threads :: proc(t: ^testing.T) {
	SENDERS :: 4
	EACH :: 500
	bus: yg.Message_Bus
	yg.bus_init(&bus)
	defer yg.bus_destroy(&bus)
	bus.wake = proc(data: rawptr) -> bool {return true}
	yg.bus_bind_main_thread(&bus)

	threads: [SENDERS]^thread.Thread
	for &th, s in threads {
		th = thread.create_and_start_with_poly_data2(
			&bus,
			s,
			proc(bus: ^yg.Message_Bus, sender: int) {
				for i in 0 ..< EACH {
					yg.bus_send(bus, yg.event_text_input(u32(sender), "x"))
					yg.bus_send(bus, user(sender * EACH + i + 1))
				}
			},
		)
	}
	next: [SENDERS]int
	received := 0
	in_order := true
	for received < SENDERS * EACH * 2 {
		ev, ok := yg.bus_get(&bus)
		if !ok {
			thread.yield()
			continue
		}
		received += 1
		if u, is_user := ev.data.(yg.User_Data); is_user {
			sender := (int(u.id) - 1) / EACH
			in_order &&= (int(u.id) - 1) % EACH == next[sender]
			next[sender] += 1
		}
		yg.event_destroy(&ev)
	}
	for th in threads {
		thread.destroy(th)
	}
	testing.expect(t, in_order)
	testing.expect(t, !yg.bus_has_pending(&bus))
}
