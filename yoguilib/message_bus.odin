package yoguilib

// Thread safe FIFO of events for the main thread.

import "core:container/queue"
import "core:sync"
import sdl "vendor:sdl3"

@(private = "file")
BUS_CAPACITY :: 64
// A queue grown beyond this is reallocated when it empties.
@(private = "file")
BUS_MAX_IDLE_CAPACITY :: BUS_CAPACITY * 4

Event_Queue_Stats :: struct {
	posted:          u64,
	// Duplicate `no_repeat` events dropped.
	suppressed:      u64,
	max_per_second:  u64,
	avg_per_second:  f64,
	elapsed_seconds: f64,
}

// Wakes the main thread; false on failure.
Wake_Proc :: #type proc(data: rawptr) -> bool

// Events are never merged, mouse motion included. Sends from other threads
// post one SDL wake event while the main thread may be waiting.
Message_Bus :: struct {
	mutex:             sync.Mutex,
	queue:             queue.Queue(App_Event),
	main_thread:       int,
	has_main_thread:   bool,
	wake_sent:         bool,
	// Nil pushes the SDL wake event.
	wake:              Wake_Proc,
	wake_data:         rawptr,
	stats_enabled:     bool,
	clock:             Clock,
	posted:            u64,
	suppressed:        u64,
	max_per_second:    u64,
	window_count:      u64,
	window_start_ns:   i64,
	total_start_ns:    i64,
	total_elapsed_ns:  i64,
	total_is_running:  bool,
}

@(private = "file")
g_wake_once: sync.Once
@(private = "file")
g_wake_type: u32

bus_init :: proc(
	bus: ^Message_Bus,
	allocator := context.allocator,
	loc := #caller_location,
) {
	bus^ = {}
	queue.init(&bus.queue, BUS_CAPACITY, allocator, loc)
	sync.once_do(&g_wake_once, proc() {
		g_wake_type = sdl.RegisterEvents(1)
	})
	bus_set_stats_enabled(bus, ODIN_DEBUG)
}

// Destroys the events still queued.
bus_destroy :: proc(bus: ^Message_Bus) {
	for queue.len(bus.queue) > 0 {
		ev := queue.pop_front(&bus.queue)
		event_destroy(&ev)
	}
	queue.destroy(&bus.queue)
	bus^ = {}
}

// Marks the calling thread as the main one, whose sends need no wake event.
bus_bind_main_thread :: proc(bus: ^Message_Bus) {
	sync.guard(&bus.mutex)
	bus.main_thread = sync.current_thread_id()
	bus.has_main_thread = true
}

bus_unbind_main_thread :: proc(bus: ^Message_Bus) {
	sync.guard(&bus.mutex)
	bus.has_main_thread = false
}

// Queues `ev` and takes it over; callable from any thread.
bus_send :: proc(bus: ^Message_Bus, ev: App_Event) {
	ev := ev
	wake: Wake_Proc
	wake_data: rawptr
	need_wake, posted: bool
	{
		sync.guard(&bus.mutex)
		posted = !(ev.no_repeat && bus_contains(bus, ev))
		if posted {
			queue.push_back(&bus.queue, ev)
			is_main :=
				bus.has_main_thread &&
				bus.main_thread == sync.current_thread_id()
			if !is_main && !bus.wake_sent {
				bus.wake_sent = true
				need_wake = true
				wake, wake_data = bus.wake, bus.wake_data
			}
		}
		bus_record(bus, posted)
	}
	if !posted {
		event_destroy(&ev)
	}
	if need_wake && !(wake(wake_data) if wake != nil else bus_push_wake()) {
		// the next send tries again
		sync.guard(&bus.mutex)
		bus.wake_sent = false
	}
}

// The oldest event, which the caller must destroy.
bus_get :: proc(bus: ^Message_Bus) -> (ev: App_Event, ok: bool) {
	sync.guard(&bus.mutex)
	ev = queue.pop_front_safe(&bus.queue) or_return
	if queue.len(bus.queue) == 0 &&
	   queue.cap(bus.queue) > BUS_MAX_IDLE_CAPACITY {
		allocator := bus.queue.data.allocator
		queue.destroy(&bus.queue)
		bus.queue = {}
		queue.init(&bus.queue, BUS_CAPACITY, allocator)
	}
	return ev, true
}

bus_has_pending :: proc(bus: ^Message_Bus) -> bool {
	return bus_length(bus) > 0
}

// True if the queue is empty, so that it is safe to wait: the next send from
// another thread then wakes.
bus_prepare_to_wait :: proc(bus: ^Message_Bus) -> bool {
	sync.guard(&bus.mutex)
	if queue.len(bus.queue) != 0 {
		return false
	}
	bus.wake_sent = false
	return true
}

bus_length :: proc(bus: ^Message_Bus) -> int {
	sync.guard(&bus.mutex)
	return queue.len(bus.queue)
}

bus_capacity :: proc(bus: ^Message_Bus) -> int {
	sync.guard(&bus.mutex)
	return queue.cap(bus.queue)
}

// Replaces the clock of the statistics and restarts them.
bus_set_clock :: proc(bus: ^Message_Bus, clock: Clock) {
	sync.guard(&bus.mutex)
	bus.clock = clock
	now := clock_now_ns(bus.clock)
	bus.total_start_ns = now
	bus.total_elapsed_ns = 0
	bus.window_start_ns = now
	bus.window_count = 0
	bus.max_per_second = 0
	bus.posted = 0
	bus.suppressed = 0
}

// Statistics are on by default in debug builds.
bus_set_stats_enabled :: proc(bus: ^Message_Bus, enabled: bool) {
	sync.guard(&bus.mutex)
	if enabled == bus.stats_enabled {
		return
	}
	bus.stats_enabled = enabled
	now := clock_now_ns(bus.clock)
	if enabled {
		bus.total_start_ns = now
		bus.total_is_running = true
		bus.window_start_ns = now
		bus.window_count = 0
	} else {
		if bus.total_is_running {
			bus.total_elapsed_ns += now - bus.total_start_ns
			bus.total_is_running = false
		}
		bus.max_per_second = max(bus.max_per_second, bus.window_count)
		bus.window_count = 0
	}
}

bus_stats :: proc(bus: ^Message_Bus) -> Event_Queue_Stats {
	sync.guard(&bus.mutex)
	total := bus.total_elapsed_ns
	if bus.total_is_running {
		total += clock_now_ns(bus.clock) - bus.total_start_ns
	}
	seconds := f64(total) / 1e9
	return {
		posted = bus.posted,
		suppressed = bus.suppressed,
		max_per_second = max(bus.max_per_second, bus.window_count),
		avg_per_second = f64(bus.posted) / seconds if seconds > 0 else 0,
		elapsed_seconds = seconds,
	}
}

@(private = "file")
bus_contains :: proc(bus: ^Message_Bus, ev: App_Event) -> bool {
	for i in 0 ..< queue.len(bus.queue) {
		if event_equals(queue.get_ptr(&bus.queue, i)^, ev) {
			return true
		}
	}
	return false
}

@(private = "file")
bus_record :: proc(bus: ^Message_Bus, posted: bool) {
	if !bus.stats_enabled {
		return
	}
	now := clock_now_ns(bus.clock)
	if now - bus.window_start_ns >= 1e9 {
		bus.max_per_second = max(bus.max_per_second, bus.window_count)
		bus.window_count = 0
		bus.window_start_ns = now
	}
	if posted {
		bus.posted += 1
		bus.window_count += 1
	} else {
		bus.suppressed += 1
	}
}

@(private = "file")
bus_push_wake :: proc() -> bool {
	if g_wake_type == 0 {
		return false
	}
	ev: sdl.Event
	ev.type = sdl.EventType(g_wake_type)
	return sdl.PushEvent(&ev)
}
