// Bounded, thread safe queue of decoded frames.
//
// A producer thread pushes frames; the main thread pops the frame which is due
// at the current media time. A full queue blocks or fails the push, which gives
// back pressure while playback is paused.
package video

import "base:runtime"
import "core:sync"
import "core:time"

Push_Result :: enum {
	// The queue owns the frame now.
	Accepted,
	// Still full after the wait; the caller keeps the frame.
	Full,
	// Generation older than the queue's; the caller keeps the frame.
	Stale,
	// The queue is closed; the caller keeps the frame.
	Closed,
}

// Tells the consumer that the queue has frames again. `callback` runs on the
// pushing thread with the queue locked, so that none runs any more once
// `frame_queue_set_wake` returned: it must only do thread safe work and must
// not call into the queue.
Wake :: struct {
	callback: proc(data: rawptr),
	data:     rawptr,
}

// A FIFO which owns every frame it holds. Must not be moved once initialized.
//
// `frame_queue_push`, `frame_queue_generation` and `frame_queue_is_closed` may
// be called from any thread, everything else only from the main thread. Pts
// must not decrease within one generation. Pops are destructive, so a queue has
// one consumer.
Frame_Queue :: struct {
	mutex:        sync.Mutex,
	cond:         sync.Cond,
	// A ring of fixed size.
	frames:       []Frame,
	head:         int,
	count:        int,
	generation:   u32,
	closed:       bool,
	// A wake was sent and not yet handled.
	wake_pending: bool,
	wake:         Wake,
	// Debug builds check the pts order.
	has_last:     bool,
	last_gen:     u32,
	last_pts:     i64,
	allocator:    runtime.Allocator,
}

// Holds at most `capacity` (>= 1) frames.
frame_queue_init :: proc(
	q: ^Frame_Queue,
	capacity: int,
	allocator := context.allocator,
	loc := #caller_location,
) {
	assert(capacity >= 1, "capacity must be >= 1", loc)
	q^ = {
		allocator = allocator,
	}
	q.frames = make([]Frame, capacity, allocator, loc)
}

// Closes the queue and frees it. No other thread may use it any more: stop the
// producer first.
frame_queue_destroy :: proc(q: ^Frame_Queue) {
	frame_queue_close(q)
	delete(q.frames, q.allocator)
	q^ = {}
}

// Offers `f`, waiting up to `wait` while the queue is full. On `.Accepted` the
// queue owns the frame and clears the release and plane pointers of `f`, else
// the caller still owns it. Wakes the consumer when the push makes an empty
// queue non empty.
frame_queue_push :: proc(
	q: ^Frame_Queue,
	f: ^Frame,
	wait := time.Duration(0),
) -> Push_Result {
	sync.guard(&q.mutex)
	start: time.Tick
	for {
		if frame_queue_is_closed(q) {
			return .Closed
		}
		if f.generation < frame_queue_generation(q) {
			return .Stale
		}
		if q.count < len(q.frames) {
			break
		}
		if wait <= 0 {
			return .Full
		}
		if start == {} {
			start = time.tick_now()
		}
		left := wait - time.tick_since(start)
		if left <= 0 {
			return .Full
		}
		sync.cond_wait_with_timeout(&q.cond, &q.mutex, left)
	}
	when ODIN_DEBUG {
		assert(
			!q.has_last ||
			f.generation != q.last_gen ||
			f.pts_us >= q.last_pts,
			"frame queue: pts decreased within one generation",
		)
		q.has_last = true
		q.last_gen = f.generation
		q.last_pts = f.pts_us
	}
	was_empty := q.count == 0
	q.frames[(q.head + q.count) % len(q.frames)] = f^
	q.count += 1
	f.release = nil
	f.release_ctx = nil
	for &p in f.planes {
		p.data = nil
	}
	if was_empty &&
	   q.wake.callback != nil &&
	   !sync.atomic_exchange(&q.wake_pending, true) {
		q.wake.callback(q.wake.data)
	}
	return .Accepted
}

frame_queue_generation :: proc(q: ^Frame_Queue) -> u32 {
	return sync.atomic_load(&q.generation)
}

frame_queue_is_closed :: proc(q: ^Frame_Queue) -> bool {
	return sync.atomic_load(&q.closed)
}

// Starts a new generation, as for a seek: releases every queued frame and wakes
// blocked producers. Returns the new generation.
frame_queue_flush :: proc(q: ^Frame_Queue) -> u32 {
	sync.guard(&q.mutex)
	generation := sync.atomic_add(&q.generation, 1) + 1
	release_all(q)
	q.has_last = false
	sync.cond_broadcast(&q.cond)
	return generation
}

// Of the frames with a pts <= `now_us`, releases all but the newest and returns
// that one, which the caller then owns. False when there is none.
frame_queue_pop_due :: proc(
	q: ^Frame_Queue,
	now_us: i64,
) -> (
	due: Frame,
	ok: bool,
) {
	sync.guard(&q.mutex)
	if q.count == 0 || q.frames[q.head].pts_us > now_us {
		return
	}
	due = take_head(q)
	for q.count > 0 && q.frames[q.head].pts_us <= now_us {
		frame_release(&due)
		due = take_head(q)
	}
	sync.cond_broadcast(&q.cond)
	return due, true
}

// The head regardless of its pts; the caller owns it.
frame_queue_pop_first :: proc(q: ^Frame_Queue) -> (f: Frame, ok: bool) {
	sync.guard(&q.mutex)
	if q.count == 0 {
		return
	}
	f = take_head(q)
	sync.cond_broadcast(&q.cond)
	return f, true
}

// The pts of the head; false when empty.
frame_queue_next_pts :: proc(q: ^Frame_Queue) -> (pts_us: i64, ok: bool) {
	sync.guard(&q.mutex)
	if q.count == 0 {
		return
	}
	return q.frames[q.head].pts_us, true
}

frame_queue_len :: proc(q: ^Frame_Queue) -> int {
	sync.guard(&q.mutex)
	return q.count
}

// Later pushes return `.Closed`, queued frames are released and blocked
// producers wake up. Idempotent.
frame_queue_close :: proc(q: ^Frame_Queue) {
	sync.guard(&q.mutex)
	sync.atomic_store(&q.closed, true)
	release_all(q)
	sync.cond_broadcast(&q.cond)
}

// Replaces the wake of the one consumer; the zero value removes it. Set it
// before or after the producer starts.
frame_queue_set_wake :: proc(q: ^Frame_Queue, wake: Wake) {
	sync.guard(&q.mutex)
	q.wake = wake
	sync.atomic_store(&q.wake_pending, false)
}

// The wake set, or the zero value.
frame_queue_wake :: proc(q: ^Frame_Queue) -> Wake {
	sync.guard(&q.mutex)
	return q.wake
}

// Call it when handling a wake, before looking at the queue: the next push into
// an empty queue wakes again. True if a wake was pending.
frame_queue_clear_wake :: proc(q: ^Frame_Queue) -> bool {
	return sync.atomic_exchange(&q.wake_pending, false)
}

// Locked and not empty.
@(private = "file")
take_head :: proc(q: ^Frame_Queue) -> Frame {
	f := q.frames[q.head]
	q.frames[q.head] = {}
	q.head = (q.head + 1) % len(q.frames)
	q.count -= 1
	return f
}

// Locked.
@(private = "file")
release_all :: proc(q: ^Frame_Queue) {
	for q.count > 0 {
		f := take_head(q)
		frame_release(&f)
	}
}
