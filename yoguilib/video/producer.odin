// A decoder agnostic worker thread which feeds a frame queue.
//
// The client implements a `Frame_Source` (seek and decode one frame); the
// producer owns the thread, the stop and seek mailbox, the generations, push
// retries and the end of stream report.
//
// The main thread starts, seeks and stops; the source and the end callback run
// on the worker. The worker holds no lock of its own while it calls them or the
// queue, because the queue calls `release` of frames under its lock and a
// source may lock its own pool there.
package video

import "base:runtime"
import "core:sync"
import "core:thread"
import "core:time"

Decode_Status :: enum {
	// The frame was filled.
	Frame,
	// Nothing yet (time budget used up): call `next` again.
	Again,
	// No more frames after the current position.
	End_Of_Stream,
	// Unrecoverable decode error for this position.
	Failed,
}

// A frame decoder. Both procs run on the worker only, with a default context;
// its temp allocator is freed after each call.
Frame_Source :: struct {
	data: rawptr,
	// The next frame is the one at (or nearest) `pts_us`. Precise seeking,
	// decoding forward to the target, is the source's job.
	seek: proc(data: rawptr, pts_us: i64),
	// Decodes the next frame: on `.Frame`, `f` is filled (pts, pixels,
	// `release`); the producer sets its generation. Must not block longer
	// than about 20 ms: return `.Again`, so that stop and seek are seen.
	next: proc(data: rawptr, f: ^Frame) -> Decode_Status,
}

// Runs on the worker once per generation, at the end of the stream or, with
// `failed`, after a decode error. It must only do thread safe work, for example
// send an event to the UI.
End_Callback :: struct {
	callback: proc(data: rawptr, generation: u32, failed: bool),
	data:     rawptr,
}

// Must not be moved while it runs.
Producer :: struct {
	queue:      ^Frame_Queue,
	source:     Frame_Source,
	on_end:     End_Callback,
	mutex:      sync.Mutex,
	cond:       sync.Cond,
	// Commands of the main thread, guarded by `mutex`.
	mail:       Producer_Mail,
	// Nil when stopped.
	thread:     ^thread.Thread,
	// Of the thread.
	allocator:  runtime.Allocator,
	// Worker state.
	generation: u32,
	end_sent:   bool,
}

Producer_Mail :: struct {
	stop:       bool,
	seek:       bool,
	pts_us:     i64,
	generation: u32,
}

// A stopped producer. Stop it before its queue is destroyed.
producer_init :: proc(
	p: ^Producer,
	queue: ^Frame_Queue,
	source: Frame_Source,
	on_end := End_Callback{},
	allocator := context.allocator,
	loc := #caller_location,
) {
	assert(queue != nil, "queue must not be nil", loc)
	assert(source.seek != nil && source.next != nil, "incomplete source", loc)
	p^ = {
		queue     = queue,
		source    = source,
		on_end    = on_end,
		allocator = allocator,
	}
}

// Starts the worker at `pts_us` with the queue's current generation.
producer_start :: proc(p: ^Producer, pts_us: i64, loc := #caller_location) {
	assert(p.thread == nil, "producer already started", loc)
	p.mail = {
		seek       = true,
		pts_us     = pts_us,
		generation = frame_queue_generation(p.queue),
	}
	context.allocator = p.allocator
	p.thread = thread.create_and_start_with_poly_data(p, producer_run)
	assert(p.thread != nil, "cannot start the producer thread", loc)
}

// The worker continues at `pts_us` with frames of `generation`, the value
// `frame_queue_flush` returned.
producer_seek :: proc(p: ^Producer, pts_us: i64, generation: u32) {
	sync.guard(&p.mutex)
	p.mail.seek = true
	p.mail.pts_us = pts_us
	p.mail.generation = generation
	sync.cond_broadcast(&p.cond)
}

// Stops the worker and joins it. Idempotent.
producer_stop :: proc(p: ^Producer) {
	if p.thread == nil {
		return
	}
	send_stop(p)
	thread.join(p.thread)
	thread.destroy(p.thread)
	p.thread = nil
}

// True from start to stop, even if the worker exited on a closed queue.
producer_is_running :: proc(p: ^Producer) -> bool {
	return p.thread != nil
}

@(private = "file")
producer_run :: proc(p: ^Producer) {
	p.end_sent = false
	for {
		defer free_all(context.temp_allocator)
		mail := take_mail(p)
		if mail.stop {
			return
		}
		if mail.seek {
			p.generation = mail.generation
			p.end_sent = false
			p.source.seek(p.source.data, mail.pts_us)
		}
		f: Frame
		switch p.source.next(p.source.data, &f) {
		case .Frame:
			f.generation = p.generation
			if !push_frame(p, &f) {
				return
			}
		case .Again:
		case .End_Of_Stream:
			report_end(p, false)
		case .Failed:
			report_end(p, true)
		}
	}
}

@(private = "file")
send_stop :: proc(p: ^Producer) {
	sync.guard(&p.mutex)
	p.mail.stop = true
	sync.cond_broadcast(&p.cond)
}

// The pending commands; waits for one after the end of the stream.
@(private = "file")
take_mail :: proc(p: ^Producer) -> Producer_Mail {
	sync.guard(&p.mutex)
	for p.end_sent && !p.mail.stop && !p.mail.seek {
		sync.cond_wait(&p.cond, &p.mutex)
	}
	mail := p.mail
	p.mail.seek = false
	return mail
}

@(private = "file")
report_end :: proc(p: ^Producer, failed: bool) {
	p.end_sent = true
	if p.on_end.callback != nil {
		p.on_end.callback(p.on_end.data, p.generation, failed)
	}
}

@(private = "file")
has_mail :: proc(p: ^Producer) -> bool {
	sync.guard(&p.mutex)
	return p.mail.stop || p.mail.seek
}

// Pushes `f`, retrying while the queue is full and no command waits. False when
// the queue is closed.
@(private = "file")
push_frame :: proc(p: ^Producer, f: ^Frame) -> bool {
	for {
		switch frame_queue_push(p.queue, f, 10 * time.Millisecond) {
		case .Accepted:
			return true
		case .Stale:
			frame_release(f)
			// the seek command follows the flush: wait for it
			sync.guard(&p.mutex)
			if !p.mail.stop && !p.mail.seek {
				sync.cond_wait_with_timeout(
					&p.cond,
					&p.mutex,
					10 * time.Millisecond,
				)
			}
			return true
		case .Closed:
			frame_release(f)
			return false
		case .Full:
			if has_mail(p) {
				frame_release(f)
				return true
			}
		}
	}
}
