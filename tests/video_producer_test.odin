package tests

import "core:sync"
import "core:testing"
import "core:thread"
import "core:time"

import "../yoguilib/video"

// 2x2 RGBA frames at a fixed rate, counting what it hands out and gets back.
@(private = "file")
Source :: struct {
	fps:         int,
	duration_us: i64,
	// Negative never fails.
	fail_at:     i64,
	index:       i64,
	pixels:      [16]u8,
	produced:    int,
	released:    int,
	// `onEnd` calls.
	ends:        int,
	end_gen:     u32,
	end_failed:  bool,
}

@(private = "file")
frame_source :: proc(s: ^Source) -> video.Frame_Source {
	return {data = s, seek = proc(data: rawptr, pts_us: i64) {
			s := (^Source)(data)
			s.index = video.frame_from_pts(pts_us, s.fps)
		}, next = proc(data: rawptr, f: ^video.Frame) -> video.Decode_Status {
			s := (^Source)(data)
			if s.index == s.fail_at {
				return .Failed
			}
			pts := video.pts_from_frame(s.index, s.fps)
			if pts >= s.duration_us {
				return .End_Of_Stream
			}
			f.width, f.height = 2, 2
			f.pts_us = pts
			f.planes[0] = {raw_data(s.pixels[:]), 8}
			f.release = proc(ctx: rawptr) {
				sync.atomic_add(&(^Source)(ctx).released, 1)
			}
			f.release_ctx = s
			sync.atomic_add(&s.produced, 1)
			s.index += 1
			return .Frame
		}}
}

@(private = "file")
end_callback :: proc(s: ^Source) -> video.End_Callback {
	return {proc(data: rawptr, generation: u32, failed: bool) {
			s := (^Source)(data)
			s.end_gen = generation
			s.end_failed = failed
			sync.atomic_add(&s.ends, 1)
		}, s}
}

// Polls for up to 5 s until `value()` is `want`.
@(private = "file")
wait_for :: proc(
	t: ^testing.T,
	data: rawptr,
	value: proc(data: rawptr) -> int,
	want: int,
	loc := #caller_location,
) {
	start := time.tick_now()
	for value(data) != want && time.tick_since(start) < 5 * time.Second {
		time.sleep(time.Millisecond)
	}
	testing.expect_value(t, value(data), want, loc = loc)
}

@(private = "file")
queue_len :: proc(data: rawptr) -> int {
	return video.frame_queue_len((^video.Frame_Queue)(data))
}

@(private = "file")
ends :: proc(data: rawptr) -> int {
	return sync.atomic_load(&(^Source)(data).ends)
}

@(private = "file")
expect_prompt_stop :: proc(
	t: ^testing.T,
	p: ^video.Producer,
	loc := #caller_location,
) {
	start := time.tick_now()
	video.producer_stop(p)
	testing.expect(t, time.tick_since(start) < time.Second, loc = loc)
	testing.expect(t, !video.producer_is_running(p), loc = loc)
}

@(test)
test_producer_fill_and_stop :: proc(t: ^testing.T) {
	q: video.Frame_Queue
	video.frame_queue_init(&q, 4)
	src := Source {
		fps         = 25,
		duration_us = 10_000_000,
		fail_at     = -1,
	}
	p: video.Producer
	video.producer_init(&p, &q, frame_source(&src))
	testing.expect(t, !video.producer_is_running(&p))
	video.producer_start(&p, 0)
	testing.expect(t, video.producer_is_running(&p))
	wait_for(t, &q, queue_len, 4)
	expect_prompt_stop(t, &p)
	video.producer_stop(&p)
	video.frame_queue_destroy(&q)
	testing.expect(t, src.produced >= 4)
	testing.expect_value(t, src.released, src.produced)
}

@(test)
test_producer_seek :: proc(t: ^testing.T) {
	q: video.Frame_Queue
	video.frame_queue_init(&q, 4)
	src := Source {
		fps         = 25,
		duration_us = 10_000_000,
		fail_at     = -1,
	}
	p: video.Producer
	video.producer_init(&p, &q, frame_source(&src))
	video.producer_start(&p, 0)
	wait_for(t, &q, queue_len, 4)
	g := video.frame_queue_flush(&q)
	video.producer_seek(&p, 500_000, g)
	wait_for(t, &q, queue_len, 4)
	head, ok := video.frame_queue_pop_first(&q)
	testing.expect(t, ok)
	testing.expect_value(t, head.generation, g)
	// frame 13 is the nearest to 500 ms
	testing.expect_value(t, head.pts_us, 520_000)
	video.frame_release(&head)
	video.producer_stop(&p)
	video.frame_queue_destroy(&q)
	testing.expect_value(t, src.released, src.produced)
}

@(test)
test_producer_end_once_per_generation :: proc(t: ^testing.T) {
	q: video.Frame_Queue
	video.frame_queue_init(&q, 8)
	// frames 0 to 4
	src := Source {
		fps         = 25,
		duration_us = 200_000,
		fail_at     = -1,
	}
	p: video.Producer
	video.producer_init(&p, &q, frame_source(&src), end_callback(&src))
	g0 := video.frame_queue_generation(&q)
	video.producer_start(&p, 0)
	wait_for(t, &src, ends, 1)
	testing.expect_value(t, src.end_gen, g0)
	testing.expect(t, !src.end_failed)
	testing.expect_value(t, video.frame_queue_len(&q), 5)
	time.sleep(100 * time.Millisecond)
	testing.expect_value(t, ends(&src), 1)

	g1 := video.frame_queue_flush(&q)
	video.producer_seek(&p, 160_000, g1)
	wait_for(t, &src, ends, 2)
	testing.expect_value(t, src.end_gen, g1)
	testing.expect(t, !src.end_failed)
	testing.expect_value(t, video.frame_queue_len(&q), 1)
	pts, _ := video.frame_queue_next_pts(&q)
	testing.expect_value(t, pts, 160_000)
	time.sleep(100 * time.Millisecond)
	testing.expect_value(t, ends(&src), 2)
	expect_prompt_stop(t, &p)
	video.frame_queue_destroy(&q)
	testing.expect_value(t, src.released, src.produced)
}

@(test)
test_producer_failure :: proc(t: ^testing.T) {
	q: video.Frame_Queue
	video.frame_queue_init(&q, 8)
	src := Source {
		fps         = 25,
		duration_us = 10_000_000,
		fail_at     = 2,
	}
	p: video.Producer
	video.producer_init(&p, &q, frame_source(&src), end_callback(&src))
	video.producer_start(&p, 0)
	wait_for(t, &src, ends, 1)
	testing.expect(t, src.end_failed)
	testing.expect_value(t, video.frame_queue_len(&q), 2)
	time.sleep(100 * time.Millisecond)
	testing.expect_value(t, ends(&src), 1)
	video.producer_stop(&p)
	video.frame_queue_destroy(&q)
	testing.expect_value(t, src.released, src.produced)
}

@(test)
test_producer_closed_queue :: proc(t: ^testing.T) {
	q: video.Frame_Queue
	video.frame_queue_init(&q, 2)
	src := Source {
		fps         = 25,
		duration_us = 10_000_000,
		fail_at     = -1,
	}
	p: video.Producer
	video.producer_init(&p, &q, frame_source(&src))
	video.producer_start(&p, 0)
	wait_for(t, &q, queue_len, 2)
	video.frame_queue_close(&q)
	// the worker exits: nothing is decoded any more
	time.sleep(50 * time.Millisecond)
	produced := sync.atomic_load(&src.produced)
	time.sleep(50 * time.Millisecond)
	testing.expect_value(t, sync.atomic_load(&src.produced), produced)
	testing.expect(t, video.producer_is_running(&p))
	expect_prompt_stop(t, &p)
	video.frame_queue_destroy(&q)
	testing.expect_value(t, src.released, src.produced)
}

// Start, seek, flush and stop in a loop against a consumer which pops on
// another thread than the producer's.
@(test)
test_producer_stress :: proc(t: ^testing.T) {
	src := Source {
		fps         = 100,
		duration_us = 400_000,
		fail_at     = -1,
	}
	for round in 0 ..< 200 {
		q: video.Frame_Queue
		video.frame_queue_init(&q, 1 + round % 4)
		p: video.Producer
		video.producer_init(&p, &q, frame_source(&src), end_callback(&src))
		video.producer_start(&p, 0)
		for i in 0 ..< 20 {
			switch (round + i) % 5 {
			case 0:
				g := video.frame_queue_flush(&q)
				video.producer_seek(&p, i64(i) * 20_000, g)
			case 1:
				f, _ := video.frame_queue_pop_first(&q)
				video.frame_release(&f)
			case 2:
				f, _ := video.frame_queue_pop_due(&q, i64(i) * 30_000)
				video.frame_release(&f)
			case 3:
				thread.yield()
			case 4:
				if i % 2 == 0 {
					time.sleep(100 * time.Microsecond)
				}
			}
		}
		if round % 7 == 0 {
			video.producer_stop(&p)
			video.producer_start(&p, 0)
		}
		if round % 3 == 0 {
			video.frame_queue_close(&q)
		}
		video.producer_stop(&p)
		video.frame_queue_destroy(&q)
	}
	testing.expect(t, src.produced > 0)
	testing.expect_value(t, src.released, src.produced)
}
