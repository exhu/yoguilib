package yoguilib

// Schedules, announces and uploads the frames of the video streams. Installed
// by `widget_add_video`.
//
// A stream is scheduled from the first time one of its views is found in the
// tree until its last view is released. Producer threads reach the system only
// through the queue's wake, which sends it a system event.
//
// A frame is announced when it is taken from the queue, and its views are
// marked for update only by a system event posted after the announcement. The
// controllers have then moved their timecode and the like, and one render shows
// both.

import "render"
import "video"

@(private = "file")
EVENT_WAKE :: 1
// Marks the views of every pending frame.
@(private = "file")
EVENT_SHOW :: 2

// Below this the clock rate is not followed by the timer.
@(private = "file")
MIN_RATE :: 0.01

@(private = "file")
Video_System :: struct {
	using system: Widget_System,
	streams:      [dynamic]^Video_Stream,
	// Number of the last render.
	pass:         u64,
}

@(private)
ui_require_video_system :: proc(ui: ^Ui, loc := #caller_location) {
	if ui_find_system(ui, &VIDEO_PROCS) != nil {
		return
	}
	s := new(Video_System, ui.allocator, loc)
	s.streams.allocator = ui.allocator
	s.allocator = ui.allocator
	s.procs = &VIDEO_PROCS
	s.data = s
	// before the painter
	s.priority = -10
	s.phases = {.Pre_Layout, .Render}
	ui_register_system(ui, s, loc)
}

// Releases what the system holds for `s` and stops scheduling it.
@(private)
video_system_forget :: proc(s: ^Video_Stream) {
	sys := (^Video_System)(s.system.data)
	system_stop_timer(sys, &s.timer)
	// without a window the textures went with its context
	if sys.ui.window.handle != nil {
		render.video_texture_destroy(&s.texture)
	}
	s.texture = {}
	if s.has_pending {
		video.frame_release(&s.pending)
		s.has_pending = false
	}
	video.frame_queue_set_wake(s.queue, {})
	s.system = nil
	remove_value(&sys.streams, s)
}

@(private = "file")
forget_all :: proc(sys: ^Video_System) {
	for len(sys.streams) > 0 {
		video_system_forget(sys.streams[len(sys.streams) - 1])
	}
}

// Starts scheduling the streams of new views.
@(private = "file")
discover :: proc(sys: ^Video_System, widgets: []Visible_Widget) {
	for vw in widgets {
		v := vw.widget.video
		if v == nil || v.stream == nil || v.stream.system == sys {
			continue
		}
		s := v.stream
		assert(s.system == nil, "a video stream is shown by two Uis")
		when ODIN_DEBUG {
			for other in sys.streams {
				assert(
					other.queue != s.queue,
					"two video streams share one frame queue",
				)
			}
		}
		append(&sys.streams, s)
		s.system = sys
		s.wake_ui = sys.ui
		s.wake_event = {
			target = sys,
			serial = sys.serial,
			code   = EVENT_WAKE,
		}
		video.frame_queue_set_wake(s.queue, {proc(data: rawptr) {
				s := (^Video_Stream)(data)
				ui_send_event(s.wake_ui, {data = s.wake_event})
			}, s})
		schedule(sys, s)
	}
}

// Takes the next frame into `pending`: a new generation gives its first frame
// at once, else a running clock the newest due one (older ones are dropped).
@(private = "file")
take_frame :: proc(s: ^Video_Stream) -> bool {
	generation := video.frame_queue_generation(s.queue)
	seek_taken := s.has_pending && s.pending.generation == generation
	f: video.Frame
	ok: bool
	if s.seen_generation != generation && !seek_taken {
		f, ok = video.frame_queue_pop_first(s.queue)
	} else if state := s.clock.sample(s.clock.data); !state.paused {
		f, ok = video.frame_queue_pop_due(s.queue, state.now_us)
	}
	if !ok {
		return false
	}
	if s.has_pending {
		video.frame_release(&s.pending)
	}
	s.pending = f
	s.has_pending = true
	return true
}

// One shot for the head pts while running; none when paused or empty (the
// wake of the queue then reschedules).
@(private = "file")
rearm_timer :: proc(sys: ^Video_System, s: ^Video_Stream) {
	system_stop_timer(sys, &s.timer)
	state := s.clock.sample(s.clock.data)
	if state.paused {
		return
	}
	next, ok := video.frame_queue_next_pts(s.queue)
	if !ok {
		return
	}
	wall_us := f64(next - state.now_us) / f64(max(state.rate, MIN_RATE))
	ms := int(clamp(wall_us / 1000, 1, f64(max(i32))))
	s.timer = system_start_timer(sys, ms, .One_Shot)
}

@(private = "file")
mark_views :: proc(s: ^Video_Stream) {
	for w in s.views {
		widget_update(w, .Visuals)
	}
}

// Sends the presented event of the pending frame to every view visible in the
// last render which was not told yet. True if it sent one.
@(private = "file")
announce :: proc(sys: ^Video_System, s: ^Video_Stream) -> (sent: bool) {
	for w in s.views {
		v := w.video
		if v.announced ||
		   v.presented_event == 0 ||
		   sys.pass == 0 ||
		   v.visible_pass != sys.pass {
			continue
		}
		ui_pass_view_event(
			sys.ui,
			w,
			v.presented_event,
			payload_make(
				Video_Presented{s.pending.pts_us, s.pending.generation},
			),
		)
		v.announced = true
		sent = true
	}
	return
}

// Takes and announces a due frame and rearms the timer. The views are marked
// after the announcement was handled, or at once when nobody listens.
@(private = "file")
schedule :: proc(sys: ^Video_System, s: ^Video_Stream) {
	if take_frame(s) {
		for w in s.views {
			w.video.announced = false
		}
		if announce(sys, s) {
			system_post_event(sys, {}, EVENT_SHOW)
		} else {
			mark_views(s)
		}
	}
	rearm_timer(sys, s)
}

// Uploads the pending frame once, or only releases it without a renderer.
@(private = "file")
present :: proc(sys: ^Video_System, s: ^Video_Stream, r: ^render.Renderer) {
	announce(sys, s)
	s.has_pending = false
	s.seen_generation = s.pending.generation
	s.shown_pts_us = s.pending.pts_us
	s.width = s.pending.width
	s.height = s.pending.height
	s.has_frame = true
	if r != nil {
		render.video_texture_present(&s.texture, &s.pending)
	}
	video.frame_release(&s.pending)
}

@(private = "file", rodata)
VIDEO_PROCS := Widget_System_Procs {
	on_unregister = proc(s: ^Widget_System) {
		forget_all((^Video_System)(s.data))
	},
	on_window_closed = proc(s: ^Widget_System, window: ^Window) {
		forget_all((^Video_System)(s.data))
	},
	handle_system_event = proc(
		s: ^Widget_System,
		data: System_Data,
		ctx: ^System_Context,
	) -> System_Event_Result {
		sys := (^Video_System)(s.data)
		for stream in sys.streams {
			switch data.code {
			case EVENT_SHOW:
				if stream.has_pending {
					mark_views(stream)
				}
			case EVENT_WAKE:
				// before the queue is read, so that no push is lost
				if video.frame_queue_clear_wake(stream.queue) {
					schedule(sys, stream)
				}
			}
		}
		return {consumed = true}
	},
	on_timer = proc(
		s: ^Widget_System,
		ctx: ^System_Context,
		id: Timer_Id,
		dt: f32,
	) {
		sys := (^Video_System)(s.data)
		for stream in sys.streams {
			if stream.timer == id {
				// one shot: gone already
				stream.timer = INVALID_TIMER_ID
				schedule(sys, stream)
				return
			}
		}
	},
	// discovers new views and reschedules on clock changes
	pre_layout = proc(s: ^Widget_System, ctx: ^System_Context) {
		sys := (^Video_System)(s.data)
		discover(sys, ctx.unclipped)
		for stream in sys.streams {
			if stream.clock_version != stream.seen_clock_version {
				stream.seen_clock_version = stream.clock_version
				schedule(sys, stream)
			}
		}
	},
	// presents the pending frames of streams with a visible view and drops
	// those of the others without uploading
	render = proc(s: ^Widget_System, ctx: ^System_Context) {
		sys := (^Video_System)(s.data)
		discover(sys, ctx.visible)
		sys.pass += 1
		for vw in ctx.visible {
			if v := vw.widget.video; v != nil {
				v.visible_pass = sys.pass
			}
		}
		for stream in sys.streams {
			if !stream.has_pending {
				continue
			}
			visible := false
			for w in stream.views {
				visible ||= w.video.visible_pass == sys.pass
			}
			if visible {
				present(sys, stream, ctx.renderer)
			} else {
				stream.seen_generation = stream.pending.generation
				video.frame_release(&stream.pending)
				stream.has_pending = false
			}
		}
	},
	destroy = proc(s: ^Widget_System) {
		delete((^Video_System)(s.data).streams)
		system_free(s)
	},
}
