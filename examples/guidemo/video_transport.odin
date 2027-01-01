package main

// Play, pause, seek and drag of the video page: drives the clock, the queue,
// the producer and the stream.

import yg "../../yoguilib"
import "../../yoguilib/video"

Transport_State :: struct {
	playing:            bool,
	// Pts of the shown frame, or the seek target.
	position_us:        i64,
	// Queue generation of the last seek; older reports are stale.
	pending_generation: u32,
	// End reported for `pending_generation`.
	end_of_stream:      bool,
	dragging:           bool,
	resume_after_drag:  bool,
}

Video_Transport :: struct {
	using state: Transport_State,
	queue:       ^video.Frame_Queue,
	clock:       ^video.System_Clock,
	// Nil without one.
	producer:    ^video.Producer,
	// Told about clock changes; nil without one.
	stream:      ^yg.Video_Stream,
	duration_us: i64,
	frame_us:    i64,
}

video_transport_init :: proc(
	t: ^Video_Transport,
	queue: ^video.Frame_Queue,
	clock: ^video.System_Clock,
	duration_us, frame_us: i64,
	stream: ^yg.Video_Stream = nil,
) {
	assert(duration_us > frame_us, "duration must exceed a frame")
	t^ = {
		queue       = queue,
		clock       = clock,
		stream      = stream,
		duration_us = duration_us,
		frame_us    = frame_us,
	}
	t.playing = clock.running
	t.pending_generation = video.frame_queue_generation(queue)
}

video_transport_last_pts :: proc(t: Video_Transport) -> i64 {
	return t.duration_us - t.frame_us
}

video_transport_play :: proc(t: ^Video_Transport) {
	video.system_clock_resume(t.clock)
	set_playing(t, true)
}

video_transport_pause :: proc(t: ^Video_Transport) {
	video.system_clock_pause(t.clock)
	set_playing(t, false)
}

video_transport_toggle_play :: proc(t: ^Video_Transport) {
	if t.playing {
		video_transport_pause(t)
		return
	}
	if t.position_us >= video_transport_last_pts(t^) {
		video_transport_seek_to(t, 0)
	}
	video_transport_play(t)
}

video_transport_seek_to :: proc(t: ^Video_Transport, us: i64) {
	target := clamp(us, 0, video_transport_last_pts(t^))
	generation := video.frame_queue_flush(t.queue)
	video.system_clock_seek(t.clock, target)
	if t.producer != nil {
		video.producer_seek(t.producer, target, generation)
	}
	t.pending_generation = generation
	t.position_us = target
	t.end_of_stream = false
	clock_changed(t)
}

video_transport_seek_by :: proc(t: ^Video_Transport, delta_us: i64) {
	video_transport_seek_to(t, t.position_us + delta_us)
}

// Pauses and moves by `n` frames.
video_transport_step :: proc(t: ^Video_Transport, n: i64) {
	video_transport_pause(t)
	video_transport_seek_by(t, n * t.frame_us)
}

video_transport_begin_drag :: proc(t: ^Video_Transport) {
	t.dragging = true
	t.resume_after_drag = t.playing
	if t.resume_after_drag {
		video_transport_pause(t)
	}
}

video_transport_end_drag :: proc(t: ^Video_Transport) {
	resume := t.resume_after_drag
	t.dragging = false
	t.resume_after_drag = false
	if resume {
		video_transport_play(t)
	}
}

// False for a frame from before the last seek.
video_transport_on_presented :: proc(
	t: ^Video_Transport,
	pts_us: i64,
	generation: u32,
) -> bool {
	if generation < t.pending_generation {
		return false
	}
	t.position_us = pts_us
	pause_if_at_end(t)
	return true
}

video_transport_on_end :: proc(
	t: ^Video_Transport,
	generation: u32,
) -> bool {
	if generation < t.pending_generation {
		return false
	}
	t.end_of_stream = true
	pause_if_at_end(t)
	return true
}

// Stops the producer and closes the queue. Idempotent.
video_transport_close :: proc(t: ^Video_Transport) {
	if t.producer != nil {
		video.producer_stop(t.producer)
	}
	video.frame_queue_close(t.queue)
}

@(private = "file")
set_playing :: proc(t: ^Video_Transport, playing: bool) {
	t.playing = playing
	clock_changed(t)
}

@(private = "file")
clock_changed :: proc(t: ^Video_Transport) {
	if t.stream != nil {
		yg.video_stream_clock_changed(t.stream)
	}
}

// The queued frames are still shown after the end was reported.
@(private = "file")
pause_if_at_end :: proc(t: ^Video_Transport) {
	if t.end_of_stream &&
	   t.playing &&
	   t.position_us >= video_transport_last_pts(t^) {
		video_transport_pause(t)
	}
}
