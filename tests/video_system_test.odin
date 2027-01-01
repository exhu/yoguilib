// The video system without a window: its phases are run by hand, its timer
// and events by the loop.
package tests

import "core:testing"
import "core:time"

import yg "../yoguilib"
import "../yoguilib/video"

@(private = "file")
Rig :: struct {
	ui:             yg.Ui,
	controller:     yg.Controller,
	now_ns:         i64,
	// The media clock.
	media:          video.Clock_State,
	queue:          video.Frame_Queue,
	stream:         yg.Video_Stream,
	w, mirror:      ^yg.Widget,
	visible:        bool,
	mirror_visible: bool,
	releases:       int,
	// View events received, and whether `w` was dirty then.
	events:         [dynamic]Seen,
	system:         ^yg.Widget_System,
}

@(private = "file")
Seen :: struct {
	id:      yg.Event_Id,
	widget:  yg.Widget_Handle,
	frame:   yg.Video_Presented,
	w_dirty: bool,
}

@(private = "file")
PRESENTED :: yg.Event_Id(1000)
@(private = "file")
MIRRORED :: yg.Event_Id(1001)

@(private = "file")
CONTROLLER_PROCS := yg.Controller_Procs {
	handle_event = proc(c: ^yg.Controller, ev: yg.App_Event) -> bool {
		rig := (^Rig)(c.data)
		view, ok := ev.data.(yg.View_Data)
		if !ok {
			return false
		}
		frame, _ := yg.payload_get(view.payload, yg.Video_Presented)
		append(
			&rig.events,
			Seen{view.id, view.widget, frame, rig.w != nil && rig.w.dirty},
		)
		return true
	},
}

// A `Ui` with one video widget `w`, paused media and an empty queue.
@(private = "file")
rig_init :: proc(r: ^Rig, event: yg.Event_Id = 0) {
	yg.ui_init_headless(&r.ui)
	r.now_ns = 1_000_000_000
	yg.ui_set_clock(&r.ui, {
		now = proc(data: rawptr) -> i64 {
			return (^i64)(data)^
		},
		data = &r.now_ns,
	})
	r.media = {0, true, 1}
	video.frame_queue_init(&r.queue, 8)
	yg.video_stream_init(
		&r.stream,
		&r.queue,
		{proc(data: rawptr) -> video.Clock_State {
				return (^video.Clock_State)(data)^
			}, &r.media},
	)
	r.controller = {
		procs = &CONTROLLER_PROCS,
		data  = r,
	}
	yg.ui_push_controller(&r.ui, &r.controller)
	r.visible, r.mirror_visible = true, true
	r.w = yg.widget_make(&r.ui, nil, {rect = {0, 0, 160, 90}})
	yg.widget_add_video(r.w, {stream = &r.stream, presented_event = event})
	for s in r.ui.systems {
		if s.priority == -10 {
			r.system = s
		}
	}
}

@(private = "file")
rig_add_mirror :: proc(r: ^Rig, event: yg.Event_Id = 0) {
	r.mirror = yg.widget_make(&r.ui, nil, {rect = {0, 100, 80, 45}})
	yg.widget_add_video(
		r.mirror,
		{stream = &r.stream, presented_event = event},
	)
}

@(private = "file")
rig_destroy :: proc(r: ^Rig) {
	yg.ui_destroy(&r.ui)
	yg.video_stream_destroy(&r.stream)
	video.frame_queue_destroy(&r.queue)
	delete(r.events)
}

@(private = "file")
rig_context :: proc(r: ^Rig) -> yg.System_Context {
	list := make([dynamic]yg.Visible_Widget, context.temp_allocator)
	if r.w != nil && r.visible {
		append(&list, yg.Visible_Widget{widget = r.w})
	}
	if r.mirror != nil && r.mirror_visible {
		append(&list, yg.Visible_Widget{widget = r.mirror})
	}
	ctx := yg.system_context(&r.ui)
	ctx.visible, ctx.unclipped = list[:], list[:]
	return ctx
}

@(private = "file")
pre_layout :: proc(r: ^Rig) {
	ctx := rig_context(r)
	r.system.procs.pre_layout(r.system, &ctx)
}

@(private = "file")
render_pass :: proc(r: ^Rig) {
	ctx := rig_context(r)
	r.system.procs.render(r.system, &ctx)
}

// Handles the queued events and the due timers.
@(private = "file")
run :: proc(r: ^Rig) {
	yg.ui_run_queued_events(&r.ui)
}

@(private = "file")
push_frame :: proc(r: ^Rig, pts_us: i64) {
	f := video_test_frame(
		&r.releases,
		pts_us,
		video.frame_queue_generation(&r.queue),
	)
	video.frame_queue_push(&r.queue, &f)
}

// The interval of the stream's timer in ms; -1 without one.
@(private = "file")
timer_ms :: proc(r: ^Rig) -> int {
	for e in r.ui.timers.entries {
		if e.active && e.id == r.stream.timer {
			return int(e.period_ns / 1_000_000)
		}
	}
	return -1
}

@(private = "file")
fire_timer :: proc(r: ^Rig) {
	r.now_ns += i64(max(timer_ms(r), 0)) * 1_000_000
	run(r)
}

@(private = "file")
clock_changed :: proc(r: ^Rig) {
	yg.video_stream_clock_changed(&r.stream)
	pre_layout(r)
}

@(test)
test_video_system_installed_on_demand :: proc(t: ^testing.T) {
	r: Rig
	rig_init(&r)
	defer rig_destroy(&r)
	testing.expect(t, r.system != nil)
	testing.expect_value(
		t,
		r.system.phases,
		yg.System_Phases{.Pre_Layout, .Render},
	)
	s := &r.stream
	testing.expect(t, !s.has_frame && s.shown_pts_us == 0)
	testing.expect(t, s.width == 0 && s.height == 0)
	testing.expect(t, s.timer == yg.INVALID_TIMER_ID && !s.has_pending)
	testing.expect_value(t, s.seen_generation, nil)
	// not yet seen in the tree
	testing.expect(t, video.frame_queue_wake(&r.queue).callback == nil)
}

@(test)
test_video_clock_change_marks_views :: proc(t: ^testing.T) {
	r: Rig
	rig_init(&r)
	defer rig_destroy(&r)
	rig_add_mirror(&r)
	r.w.dirty, r.mirror.dirty = false, false
	yg.video_stream_clock_changed(&r.stream)
	testing.expect(t, r.w.dirty && r.mirror.dirty)
	testing.expect_value(t, r.stream.clock_version, 1)
}

// Paused: the first frame and the first of a new generation are taken
// whatever their pts; no timer runs.
@(test)
test_video_paused :: proc(t: ^testing.T) {
	r: Rig
	rig_init(&r)
	defer rig_destroy(&r)
	pre_layout(&r)
	testing.expect(t, video.frame_queue_wake(&r.queue).callback != nil)
	push_frame(&r, 100)
	run(&r)
	testing.expect(t, r.stream.has_pending)
	testing.expect_value(t, r.stream.pending.pts_us, 100)
	render_pass(&r)
	testing.expect_value(t, r.stream.shown_pts_us, 100)
	testing.expect_value(t, r.stream.seen_generation, u32(0))
	testing.expect(t, r.stream.width == 4 && r.stream.height == 2)
	testing.expect(t, r.stream.has_frame)

	// the same generation: nothing is taken, even when due
	r.media.now_us = 300
	push_frame(&r, 200)
	run(&r)
	clock_changed(&r)
	testing.expect(t, !r.stream.has_pending)

	// a seek takes the far future frame at once
	gen := video.frame_queue_flush(&r.queue)
	push_frame(&r, 5_000_000)
	run(&r)
	testing.expect(t, r.stream.has_pending)
	testing.expect_value(t, r.stream.pending.pts_us, 5_000_000)
	// a reschedule before the render keeps it
	push_frame(&r, 5_040_000)
	clock_changed(&r)
	testing.expect_value(t, r.stream.pending.pts_us, 5_000_000)
	render_pass(&r)
	testing.expect_value(t, r.stream.shown_pts_us, 5_000_000)
	testing.expect_value(t, r.stream.seen_generation, gen)
	testing.expect_value(t, timer_ms(&r), -1)
}

// Running: the timer waits for the next pts, at least 1 ms.
@(test)
test_video_running_timer :: proc(t: ^testing.T) {
	r: Rig
	rig_init(&r)
	defer rig_destroy(&r)
	r.media = {1000, false, 1}
	push_frame(&r, 1000)
	push_frame(&r, 21_000)
	push_frame(&r, 41_000)
	pre_layout(&r)
	testing.expect_value(t, r.stream.pending.pts_us, 1000)
	testing.expect_value(t, timer_ms(&r), 20)
	render_pass(&r)

	r.media.now_us = 21_500
	fire_timer(&r)
	testing.expect_value(t, r.stream.pending.pts_us, 21_000)
	testing.expect_value(t, timer_ms(&r), 19)
	render_pass(&r)

	r.media.now_us = 40_500
	fire_timer(&r)
	testing.expect(t, !r.stream.has_pending)
	testing.expect_value(t, timer_ms(&r), 1)

	r.media.paused = true
	clock_changed(&r)
	testing.expect_value(t, r.stream.timer, yg.INVALID_TIMER_ID)
	testing.expect_value(t, yg.timer_active_count(&r.ui.timers), 0)
}

@(test)
test_video_wake_schedules :: proc(t: ^testing.T) {
	r: Rig
	rig_init(&r)
	defer rig_destroy(&r)
	r.media = {0, false, 1}
	push_frame(&r, 0)
	pre_layout(&r)
	render_pass(&r)
	testing.expect_value(t, timer_ms(&r), -1)

	r.media.now_us = 1500
	push_frame(&r, 2000)
	run(&r)
	testing.expect(t, !r.stream.has_pending)
	testing.expect_value(t, timer_ms(&r), 1)
	r.media.now_us = 2000
	fire_timer(&r)
	testing.expect_value(t, r.stream.pending.pts_us, 2000)
}

// Late frames are dropped; a hidden view releases its frame unseen.
@(test)
test_video_dropped_frames :: proc(t: ^testing.T) {
	r: Rig
	rig_init(&r)
	defer rig_destroy(&r)
	r.media = {0, false, 1}
	push_frame(&r, 0)
	pre_layout(&r)
	render_pass(&r)
	before := r.releases
	push_frame(&r, 10)
	push_frame(&r, 20)
	push_frame(&r, 30)
	run(&r)
	r.media.now_us = 35
	fire_timer(&r)
	testing.expect_value(t, r.stream.pending.pts_us, 30)
	testing.expect_value(t, r.releases, before + 2)
	// no renderer: released without upload
	render_pass(&r)
	testing.expect_value(t, r.releases, before + 3)
	testing.expect_value(t, r.stream.shown_pts_us, 30)

	r.media.now_us = 100
	push_frame(&r, 50)
	run(&r)
	r.visible = false
	render_pass(&r)
	testing.expect_value(t, r.releases, before + 4)
	testing.expect(t, !r.stream.has_pending)
	testing.expect_value(t, r.stream.shown_pts_us, 30)
}

@(test)
test_video_presented_event :: proc(t: ^testing.T) {
	r: Rig
	rig_init(&r, PRESENTED)
	defer rig_destroy(&r)
	pre_layout(&r)
	gen := video.frame_queue_flush(&r.queue)
	push_frame(&r, 777_000)
	run(&r)
	// not rendered yet, so not known to be visible: marked at once
	testing.expect_value(t, len(r.events), 0)
	testing.expect(t, r.w.dirty)
	render_pass(&r)
	run(&r)
	testing.expect_value(t, len(r.events), 1)
	e := r.events[0]
	testing.expect(t, e.id == PRESENTED && e.widget == r.w.handle)
	testing.expect_value(t, e.frame, yg.Video_Presented{777_000, gen})
	clear(&r.events)

	// announced when taken; marked only after the event was handled
	r.media = {800_000, false, 1}
	r.w.dirty = false
	push_frame(&r, 800_000)
	run(&r)
	testing.expect_value(t, len(r.events), 1)
	testing.expect_value(t, r.events[0].frame.pts_us, 800_000)
	testing.expect(t, !r.events[0].w_dirty)
	testing.expect(t, r.w.dirty)
	render_pass(&r)
	run(&r)
	testing.expect_value(t, len(r.events), 1)
	testing.expect_value(t, r.stream.shown_pts_us, 800_000)
}

// Releasing the widget releases the pending frame, stops the timer and
// removes the wake.
@(test)
test_video_release_widget :: proc(t: ^testing.T) {
	r: Rig
	rig_init(&r)
	defer rig_destroy(&r)
	r.media = {0, false, 1}
	push_frame(&r, 0)
	push_frame(&r, 40_000)
	pre_layout(&r)
	testing.expect(t, r.stream.has_pending)
	testing.expect(t, r.stream.timer != yg.INVALID_TIMER_ID)
	before := r.releases
	// a wake of a forgotten stream is ignored
	yg.system_post_event(r.system, {}, 1)
	yg.ui_release_widget(&r.ui, r.w)
	r.w = nil
	testing.expect_value(t, r.releases, before + 1)
	testing.expect(t, !r.stream.has_pending && r.stream.system == nil)
	testing.expect_value(t, yg.timer_active_count(&r.ui.timers), 0)
	testing.expect_value(t, r.stream.timer, yg.INVALID_TIMER_ID)
	testing.expect(t, video.frame_queue_wake(&r.queue).callback == nil)
	run(&r)
	testing.expect(t, !r.stream.has_pending)
}

// Two views of one stream: one pop, one timer, one release, both marked.
@(test)
test_video_two_views :: proc(t: ^testing.T) {
	r: Rig
	rig_init(&r)
	defer rig_destroy(&r)
	rig_add_mirror(&r)
	r.media = {1000, false, 1}
	pre_layout(&r)
	testing.expect_value(t, len(r.stream.views), 2)
	before := r.releases
	push_frame(&r, 1000)
	push_frame(&r, 41_000)
	testing.expect_value(t, yg.bus_length(&r.ui.bus), 1)
	run(&r)
	testing.expect_value(t, r.stream.pending.pts_us, 1000)
	testing.expect_value(t, video.frame_queue_len(&r.queue), 1)
	testing.expect_value(t, yg.timer_active_count(&r.ui.timers), 1)
	testing.expect_value(t, timer_ms(&r), 40)
	render_pass(&r)
	testing.expect_value(t, r.releases, before + 1)
	testing.expect_value(t, r.stream.shown_pts_us, 1000)

	r.media = {41_000, true, 1}
	gen := video.frame_queue_flush(&r.queue)
	push_frame(&r, 5_000_000)
	r.w.dirty, r.mirror.dirty = false, false
	run(&r)
	testing.expect(t, r.w.dirty && r.mirror.dirty)
	// one view hidden: still presented
	r.visible = false
	render_pass(&r)
	testing.expect_value(t, r.stream.shown_pts_us, 5_000_000)
	testing.expect_value(t, r.stream.seen_generation, gen)
}

// Releasing one view keeps the stream, its frame, timer and wake.
@(test)
test_video_release_one_view :: proc(t: ^testing.T) {
	r: Rig
	rig_init(&r)
	defer rig_destroy(&r)
	rig_add_mirror(&r)
	r.media = {0, false, 1}
	push_frame(&r, 0)
	push_frame(&r, 40_000)
	pre_layout(&r)
	before := r.releases
	yg.ui_release_widget(&r.ui, r.w)
	r.w = nil
	testing.expect_value(t, len(r.stream.views), 1)
	testing.expect_value(t, r.releases, before)
	testing.expect(t, r.stream.has_pending)
	testing.expect(t, r.stream.timer != yg.INVALID_TIMER_ID)
	testing.expect(t, video.frame_queue_wake(&r.queue).callback != nil)

	yg.ui_release_widget(&r.ui, r.mirror)
	r.mirror = nil
	testing.expect_value(t, r.releases, before + 1)
	testing.expect(t, r.stream.system == nil && !r.stream.has_pending)
	testing.expect_value(t, yg.timer_active_count(&r.ui.timers), 0)
	testing.expect(t, video.frame_queue_wake(&r.queue).callback == nil)
}

// One event per visible view with an event id.
@(test)
test_video_events_per_view :: proc(t: ^testing.T) {
	r: Rig
	rig_init(&r, PRESENTED)
	defer rig_destroy(&r)
	rig_add_mirror(&r, MIRRORED)
	pre_layout(&r)
	push_frame(&r, 100)
	run(&r)
	render_pass(&r)
	run(&r)
	testing.expect_value(t, len(r.events), 2)
	testing.expect(t, r.events[0].id == PRESENTED)
	testing.expect(t, r.events[1].id == MIRRORED)
	testing.expect(t, r.events[1].widget == r.mirror.handle)
	testing.expect_value(t, r.events[1].frame.pts_us, 100)
	clear(&r.events)

	// a hidden view gets none
	r.visible = false
	render_pass(&r)
	video.frame_queue_flush(&r.queue)
	push_frame(&r, 300)
	run(&r)
	render_pass(&r)
	run(&r)
	testing.expect_value(t, len(r.events), 1)
	testing.expect(t, r.events[0].widget == r.mirror.handle)
	clear(&r.events)

	// no id, no event
	r.visible = true
	r.mirror.video.presented_event = 0
	render_pass(&r)
	video.frame_queue_flush(&r.queue)
	push_frame(&r, 400)
	run(&r)
	render_pass(&r)
	run(&r)
	testing.expect_value(t, len(r.events), 1)
	testing.expect(t, r.events[0].widget == r.w.handle)
}

// A view shown after the announcement gets its event from the render; one
// released before the frame is shown does not hold the others up.
@(test)
test_video_late_view :: proc(t: ^testing.T) {
	r: Rig
	rig_init(&r, PRESENTED)
	defer rig_destroy(&r)
	rig_add_mirror(&r, MIRRORED)
	pre_layout(&r)
	r.mirror_visible = false
	render_pass(&r)
	push_frame(&r, 100)
	run(&r)
	testing.expect_value(t, len(r.events), 1)
	r.mirror_visible = true
	render_pass(&r)
	run(&r)
	testing.expect_value(t, len(r.events), 2)
	testing.expect(t, r.events[1].widget == r.mirror.handle)

	video.frame_queue_flush(&r.queue)
	push_frame(&r, 200)
	// the wake by hand, so that the events it posts stay queued
	ctx := rig_context(&r)
	r.system.procs.handle_system_event(r.system, {code = 1}, &ctx)
	testing.expect(t, r.stream.has_pending)
	r.mirror.dirty = false
	yg.ui_release_widget(&r.ui, r.w)
	r.w = nil
	run(&r)
	testing.expect(t, r.mirror.dirty)
	render_pass(&r)
	testing.expect_value(t, r.stream.shown_pts_us, 200)
}

// Destroying the stream first leaves its widgets empty; another stream on
// the widget leaves the old one.
@(test)
test_video_stream_detach :: proc(t: ^testing.T) {
	r: Rig
	rig_init(&r)
	defer rig_destroy(&r)
	rig_add_mirror(&r)
	push_frame(&r, 0)
	pre_layout(&r)
	queue: video.Frame_Queue
	video.frame_queue_init(&queue, 1)
	defer video.frame_queue_destroy(&queue)
	other: yg.Video_Stream
	yg.video_stream_init(&other, &queue, r.stream.clock)
	yg.widget_add_video(r.mirror, {stream = &other})
	testing.expect_value(t, len(r.stream.views), 1)
	testing.expect_value(t, len(other.views), 1)

	yg.video_stream_destroy(&r.stream)
	testing.expect(t, r.w.video.stream == nil)
	testing.expect_value(t, r.releases, 1)
	testing.expect(t, video.frame_queue_wake(&r.queue).callback == nil)
	pre_layout(&r)
	render_pass(&r)
	testing.expect(t, other.system == r.system)
	yg.video_stream_destroy(&other)
}

// A producer thread wakes the UI through the queue, while views come and go.
@(test)
test_video_producer_wakes_ui :: proc(t: ^testing.T) {
	r: Rig
	rig_init(&r)
	defer rig_destroy(&r)
	r.media = {0, false, 1}
	pre_layout(&r)
	source := video.Frame_Source {
		data = &r.releases,
		seek = proc(data: rawptr, pts_us: i64) {},
		next = proc(data: rawptr, f: ^video.Frame) -> video.Decode_Status {
			f^ = video_test_frame((^int)(data), 0)
			return .Frame
		},
	}
	p: video.Producer
	video.producer_init(&p, &r.queue, source)
	defer video.producer_stop(&p)
	video.producer_start(&p, 0)
	start := time.tick_now()
	for !r.stream.has_pending && time.tick_since(start) < 5 * time.Second {
		run(&r)
		time.sleep(time.Millisecond)
	}
	testing.expect(t, r.stream.has_pending)
	for i in 0 ..< 50 {
		if i % 2 == 0 {
			yg.ui_release_widget(&r.ui, r.w)
			r.w = yg.widget_make(&r.ui, nil, {})
			yg.widget_add_video(r.w, {stream = &r.stream})
		}
		pre_layout(&r)
		render_pass(&r)
		run(&r)
	}
	testing.expect(t, r.stream.has_frame)
}
