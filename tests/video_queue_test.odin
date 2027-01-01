package tests

import "core:sync"
import "core:testing"
import "core:thread"
import "core:time"

import "../yoguilib/video"

// A frame without pixels which counts its release in `releases`.
@(private = "package")
video_test_frame :: proc(
	releases: ^int,
	pts_us: i64,
	generation: u32 = 0,
) -> video.Frame {
	return {
		width = 4,
		height = 2,
		pts_us = pts_us,
		generation = generation,
		release = proc(ctx: rawptr) {
			sync.atomic_add((^int)(ctx), 1)
		},
		release_ctx = releases,
	}
}

// Pushes a frame; one which is not accepted stays the caller's, so it is
// released here.
@(private = "file")
push :: proc(
	q: ^video.Frame_Queue,
	releases: ^int,
	pts_us: i64,
	generation: u32 = 0,
) -> video.Push_Result {
	f := video_test_frame(releases, pts_us, generation)
	result := video.frame_queue_push(q, &f)
	video.frame_release(&f)
	return result
}

@(test)
test_frame_queue_fifo :: proc(t: ^testing.T) {
	releases := 0
	q: video.Frame_Queue
	video.frame_queue_init(&q, 4)
	defer video.frame_queue_destroy(&q)
	// more than the capacity, so that the ring wraps
	for round in 0 ..< 3 {
		base := i64(round * 100)
		for i in i64(1) ..= 3 {
			r := push(&q, &releases, base + i * 10)
			testing.expect_value(t, r, video.Push_Result.Accepted)
		}
		testing.expect_value(t, video.frame_queue_len(&q), 3)
		head, ok := video.frame_queue_next_pts(&q)
		testing.expect(t, ok && head == base + 10)
		for i in i64(1) ..= 3 {
			f, got := video.frame_queue_pop_first(&q)
			testing.expect(t, got && f.pts_us == base + i * 10)
			video.frame_release(&f)
		}
	}
	_, got := video.frame_queue_pop_first(&q)
	testing.expect(t, !got)
	_, ok := video.frame_queue_next_pts(&q)
	testing.expect(t, !ok)
	testing.expect_value(t, releases, 9)
}

@(test)
test_frame_queue_flush_and_stale :: proc(t: ^testing.T) {
	releases := 0
	q: video.Frame_Queue
	video.frame_queue_init(&q, 4)
	defer video.frame_queue_destroy(&q)
	f := video_test_frame(&releases, 1)
	testing.expect_value(
		t,
		video.frame_queue_push(&q, &f),
		video.Push_Result.Accepted,
	)
	testing.expect(t, f.release == nil && f.release_ctx == nil)
	push(&q, &releases, 2)
	push(&q, &releases, 3)
	before := video.frame_queue_generation(&q)
	gen := video.frame_queue_flush(&q)
	testing.expect_value(t, gen, before + 1)
	testing.expect_value(t, video.frame_queue_generation(&q), gen)
	testing.expect_value(t, video.frame_queue_len(&q), 0)
	testing.expect_value(t, releases, 3)

	// a stale frame stays the caller's
	stale := video_test_frame(&releases, 5)
	testing.expect_value(
		t,
		video.frame_queue_push(&q, &stale),
		video.Push_Result.Stale,
	)
	testing.expect(t, stale.release != nil)
	video.frame_release(&stale)
	testing.expect_value(
		t,
		push(&q, &releases, 5, gen),
		video.Push_Result.Accepted,
	)
}

@(test)
test_frame_queue_pop_due :: proc(t: ^testing.T) {
	releases := 0
	q: video.Frame_Queue
	video.frame_queue_init(&q, 8)
	for pts in ([]i64{100, 200, 300, 400}) {
		push(&q, &releases, pts)
	}
	f, ok := video.frame_queue_pop_due(&q, 350)
	testing.expect(t, ok && f.pts_us == 300)
	testing.expect_value(t, releases, 2)
	testing.expect_value(t, video.frame_queue_len(&q), 1)
	// a future head stays
	_, due := video.frame_queue_pop_due(&q, 399)
	testing.expect(t, !due)
	testing.expect_value(t, video.frame_queue_len(&q), 1)
	video.frame_release(&f)
	testing.expect_value(t, releases, 3)
	video.frame_queue_destroy(&q)
	testing.expect_value(t, releases, 4)
}

@(test)
test_frame_queue_full_and_closed :: proc(t: ^testing.T) {
	releases := 0
	q: video.Frame_Queue
	video.frame_queue_init(&q, 1)
	defer video.frame_queue_destroy(&q)
	push(&q, &releases, 1)
	f := video_test_frame(&releases, 2)
	testing.expect_value(
		t,
		video.frame_queue_push(&q, &f, time.Millisecond),
		video.Push_Result.Full,
	)
	testing.expect(t, f.release != nil)
	video.frame_queue_close(&q)
	testing.expect(t, video.frame_queue_is_closed(&q))
	video.frame_queue_close(&q)
	testing.expect_value(
		t,
		video.frame_queue_push(&q, &f),
		video.Push_Result.Closed,
	)
	video.frame_release(&f)
}

// close unblocks a push waiting on another thread.
@(test)
test_frame_queue_close_wakes_push :: proc(t: ^testing.T) {
	Waiter :: struct {
		q:        ^video.Frame_Queue,
		releases: int,
		result:   video.Push_Result,
	}
	q: video.Frame_Queue
	video.frame_queue_init(&q, 1)
	defer video.frame_queue_destroy(&q)
	w := Waiter {
		q = &q,
	}
	push(&q, &w.releases, 1)
	pusher := thread.create_and_start_with_poly_data(&w, proc(w: ^Waiter) {
		f := video_test_frame(&w.releases, 2)
		w.result = video.frame_queue_push(w.q, &f, 30 * time.Second)
		video.frame_release(&f)
	})
	time.sleep(20 * time.Millisecond)
	start := time.tick_now()
	video.frame_queue_close(&q)
	thread.join(pusher)
	thread.destroy(pusher)
	testing.expect(t, time.tick_since(start) < 5 * time.Second)
	testing.expect_value(t, w.result, video.Push_Result.Closed)
	testing.expect_value(t, w.releases, 2)
}

// The wake fires once until it is cleared, and only into an empty queue.
@(test)
test_frame_queue_wake :: proc(t: ^testing.T) {
	releases, wakes := 0, 0
	q: video.Frame_Queue
	video.frame_queue_init(&q, 4)
	defer video.frame_queue_destroy(&q)
	video.frame_queue_set_wake(&q, {proc(data: rawptr) {
			(^int)(data)^ += 1
		}, &wakes})
	pop :: proc(q: ^video.Frame_Queue) {
		f, _ := video.frame_queue_pop_first(q)
		video.frame_release(&f)
	}
	push(&q, &releases, 1)
	testing.expect_value(t, wakes, 1)
	push(&q, &releases, 2)
	testing.expect_value(t, wakes, 1)
	pop(&q)
	pop(&q)
	push(&q, &releases, 3)
	testing.expect_value(t, wakes, 1)
	testing.expect(t, video.frame_queue_clear_wake(&q))
	testing.expect(t, !video.frame_queue_clear_wake(&q))
	push(&q, &releases, 4)
	testing.expect_value(t, wakes, 1) // not empty before
	pop(&q)
	pop(&q)
	push(&q, &releases, 5)
	testing.expect_value(t, wakes, 2)
	video.frame_queue_set_wake(&q, {})
	pop(&q)
	push(&q, &releases, 6)
	testing.expect_value(t, wakes, 2)
}
