package yoguilib

// Wall clock timers bound to controllers and widget systems.

import "base:runtime"

// The controller or widget system a timer or frame request belongs to.
Timer_Owner :: union {
	^Controller,
	^Widget_System,
}

Timer_Entry :: struct {
	id:           Timer_Id,
	period_ns:    i64,
	next_fire_ns: i64,
	last_fire_ns: i64,
	mode:         Timer_Mode,
	owner:        Timer_Owner,
	active:       bool,
}

Timer_Fire_Proc :: #type proc(data: rawptr, entry: Timer_Entry, dt: f32)

// A zeroed service is usable; it then allocates with the context allocator of
// its first timer.
Timer_Service :: struct {
	entries:      [dynamic]Timer_Entry,
	last_id:      Timer_Id,
	firing_depth: int,
	clock:        Clock,
}

timer_service_init :: proc(
	s: ^Timer_Service,
	allocator := context.allocator,
	loc := #caller_location,
) {
	s^ = {}
	s.entries = make([dynamic]Timer_Entry, 0, 0, allocator, loc)
}

timer_service_destroy :: proc(s: ^Timer_Service) {
	delete(s.entries)
	s^ = {}
}

// A repeating interval of 0 becomes 1 ms.
timer_start :: proc(
	s: ^Timer_Service,
	owner: Timer_Owner,
	interval_ms: int,
	mode: Timer_Mode,
	loc := #caller_location,
) -> Timer_Id {
	assert(owner != nil, "timer owner must not be nil", loc)
	ms := max(interval_ms, 1 if mode == .Repeat else 0)
	now := clock_now_ns(s.clock)
	period := i64(ms) * 1_000_000
	id := s.last_id
	for {
		id += 1
		if id != INVALID_TIMER_ID && timer_index(s, id) < 0 {
			break
		}
	}
	s.last_id = id
	append(
		&s.entries,
		Timer_Entry{id, period, now + period, now, mode, owner, true},
		loc,
	)
	return id
}

// Safe with an id which is no longer active.
timer_stop :: proc(s: ^Timer_Service, id: Timer_Id) {
	if i := timer_index(s, id); i >= 0 {
		s.entries[i].active = false
		s.entries[i].owner = nil
		timer_compact(s)
	}
}

timer_is_active :: proc(s: ^Timer_Service, id: Timer_Id) -> bool {
	return timer_index(s, id) >= 0
}

timer_stop_owner :: proc(s: ^Timer_Service, owner: Timer_Owner) {
	if owner == nil {
		return
	}
	for &e in s.entries {
		if e.active && e.owner == owner {
			e.active = false
			e.owner = nil
		}
	}
	timer_compact(s)
}

// Milliseconds until the next timer, rounded up; -1 without one.
timer_next_wait_ms :: proc(s: ^Timer_Service, now: i64) -> int {
	found := false
	earliest: i64
	for e in s.entries {
		if e.active && (!found || e.next_fire_ns < earliest) {
			earliest = e.next_fire_ns
			found = true
		}
	}
	if !found {
		return -1
	}
	return wait_ms(earliest - now)
}

// Nanoseconds as a wait in milliseconds, rounded up.
wait_ms :: proc(ns: i64) -> int {
	if ns <= 0 {
		return 0
	}
	return int(min(i64(max(i32)), (ns + 999_999) / 1_000_000))
}

timer_has_due :: proc(s: ^Timer_Service, now: i64) -> bool {
	for e in s.entries {
		if e.active && e.next_fire_ns <= now {
			return true
		}
	}
	return false
}

// Calls `on_fire` once for each due timer, which may start and stop timers.
timer_fire_due :: proc(
	s: ^Timer_Service,
	now: i64,
	data: rawptr,
	on_fire: Timer_Fire_Proc,
) {
	runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()
	due := make([dynamic]Timer_Id, context.temp_allocator)
	for e in s.entries {
		if e.active && e.next_fire_ns <= now {
			append(&due, e.id)
		}
	}
	if len(due) == 0 {
		return
	}
	s.firing_depth += 1
	defer {
		s.firing_depth -= 1
		timer_compact(s)
	}
	for id in due {
		i := timer_index(s, id)
		if i < 0 || s.entries[i].next_fire_ns > now {
			continue
		}
		e := &s.entries[i]
		copied := e^
		diff := max(now - e.last_fire_ns, 0)
		max_dt := max(0.1, f32(e.period_ns) / 1e9 * 2)
		dt := min(max_dt, f32(diff) / 1e9)
		e.last_fire_ns = now
		if e.mode == .One_Shot {
			e.active = false
			e.owner = nil
		} else {
			// anchored to the deadline, but without catching up
			next := e.next_fire_ns + e.period_ns
			e.next_fire_ns = next if next > now else now + e.period_ns
		}
		on_fire(data, copied, dt)
	}
}

timer_active_count :: proc(s: ^Timer_Service) -> (count: int) {
	for e in s.entries {
		count += int(e.active)
	}
	return
}

@(private = "file")
timer_index :: proc(s: ^Timer_Service, id: Timer_Id) -> int {
	if id != INVALID_TIMER_ID {
		for e, i in s.entries {
			if e.active && e.id == id {
				return i
			}
		}
	}
	return -1
}

@(private = "file")
timer_compact :: proc(s: ^Timer_Service) {
	if s.firing_depth > 0 {
		return
	}
	n := 0
	for e in s.entries {
		if e.active {
			s.entries[n] = e
			n += 1
		}
	}
	resize(&s.entries, n)
}
