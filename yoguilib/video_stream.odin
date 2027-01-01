package yoguilib

// Video widgets. A `Video_Stream` is the one consumer of a frame queue; the
// `Video_Surface` component of a widget is a view of it. `video_system.odin`
// pops, times and uploads the frames once per stream; each view draws them.

import "base:runtime"
import "core:math"

import "render"
import "video"

// Payload of the presented event of a view.
Video_Presented :: struct {
	pts_us:     i64,
	generation: u32,
}

// Presents the frames of `queue` when `clock` reaches their pts. Owned by the
// caller, who also owns the queue and the clock: they must outlive it, and it
// must not be moved while widgets show it. One queue has one stream.
//
// The client controls the clock; after pause, resume or seek it calls
// `video_stream_clock_changed`. A new queue generation (`frame_queue_flush`)
// shows its first frame at once, even while paused.
Video_Stream :: struct {
	queue:        ^video.Frame_Queue,
	clock:        video.Media_Clock,
	// Of all views. After a change, call `video_stream_clock_changed`.
	orientation:  Video_Orientation,
	// Of the shown frame; 0 before the first one.
	shown_pts_us: i64,
	width:        int,
	height:       int,
	has_frame:    bool,

	// The widgets with a surface of this stream.
	views:              [dynamic]^Widget,
	// Of the shown frame; empty without a renderer.
	texture:            render.Video_Texture,
	// Taken from the queue and not yet presented.
	pending:            video.Frame,
	has_pending:        bool,
	// One shot, for the next frame.
	timer:              Timer_Id,
	clock_version:      u32,
	seen_clock_version: u32,
	// Of the last presented frame. Nil before the first one, and another one
	// than the queue's after a seek: its first frame is then shown at once.
	seen_generation:    Maybe(u32),
	// Set while the video system of a `Ui` schedules the stream.
	system:             ^Widget_System,
	// What the wake of the queue sends, from the producer's thread.
	wake_ui:            ^Ui,
	wake_event:         System_Data,
	allocator:          runtime.Allocator,
}

// The component of a widget which shows a stream.
Video_Surface :: struct {
	// Nil once the stream is destroyed.
	stream:          ^Video_Stream,
	// Change these with `widget_update(w, .Visuals)`.
	fit:             Video_Fit,
	// See `Video_Placement`.
	zoom:            f32,
	center:          Maybe(render.Point),
	// Part, turn, mirroring and size of the shown frame.
	transform:       Video_Transform,
	// Around the fitted frame; nil is black.
	letterbox:       Theme_Color,
	// Multiplied into the video; nil is white.
	tint:            Theme_Color,
	// View event sent with `Video_Presented` for each frame about to be
	// shown; 0 for none. It is sent when the frame is taken from the queue,
	// and the frame is drawn after the event was handled, so that what the
	// controller changes in response is rendered together with it. The
	// status fields of the stream still describe the previous frame then. An
	// announced frame may be replaced by a newer one before it is drawn. A
	// view which was not visible in the last render gets the event while its
	// first frame is drawn.
	presented_event: Event_Id,

	// State of the video system: told about the pending frame, and the last
	// render pass it was visible in.
	announced:    bool,
	visible_pass: u64,
	// So that the painter and teardown link nothing unused.
	ops:          ^Video_Ops,
}

Video_Ops :: struct {
	paint:   proc(
		w: ^Widget,
		r: ^render.Renderer,
		kind: Theme_Kind,
		content: render.Rect,
	),
	destroy: proc(w: ^Widget),
}

// `s` is freed with `video_stream_destroy`.
video_stream_init :: proc(
	s: ^Video_Stream,
	queue: ^video.Frame_Queue,
	clock: video.Media_Clock,
	orientation := Video_Orientation{},
	allocator := context.allocator,
	loc := #caller_location,
) {
	assert(queue != nil, "queue must not be nil", loc)
	assert(clock.sample != nil, "clock must not be nil", loc)
	s^ = {
		queue       = queue,
		clock       = clock,
		orientation = orientation,
		allocator   = allocator,
	}
	s.views.allocator = allocator
}

// Detaches the stream from its widgets, which then show nothing, and releases
// what it holds. Call it before the queue is destroyed; before or after the
// `Ui` is.
video_stream_destroy :: proc(s: ^Video_Stream) {
	for w in s.views {
		w.video.stream = nil
		widget_update(w, .Visuals)
	}
	if s.system != nil {
		video_system_forget(s)
	}
	delete(s.views)
	s^ = {}
}

// Makes the views of `s` reschedule and redraw.
video_stream_clock_changed :: proc(s: ^Video_Stream) {
	s.clock_version += 1
	for w in s.views {
		widget_update(w, .Visuals)
	}
}

// Only the fields set by the caller are read from `value`.
widget_add_video :: proc(
	w: ^Widget,
	value: Video_Surface,
	loc := #caller_location,
) -> ^Video_Surface {
	assert(value.stream != nil, "video surface needs a stream", loc)
	ui_require_video_system(w.ui, loc)
	if w.video != nil {
		surface_detach(w)
	}
	v := value
	v.announced = false
	v.visible_pass = 0
	v.ops = &VIDEO_OPS
	out := component_set(w, &w.video, v, loc)
	append(&v.stream.views, w, loc)
	widget_update(w, .Visuals)
	return out
}

@(private = "file")
surface_detach :: proc(w: ^Widget) {
	s := w.video.stream
	if s == nil {
		return
	}
	remove_value(&s.views, w)
	if len(s.views) == 0 && s.system != nil {
		video_system_forget(s)
	}
	w.video.stream = nil
}

@(private = "file")
video_paint :: proc(
	w: ^Widget,
	r: ^render.Renderer,
	kind: Theme_Kind,
	content: render.Rect,
) {
	v := w.video
	s := v.stream
	if s == nil || !s.texture.has_frame {
		return
	}
	render.renderer_fill_rect(
		r,
		content,
		theme_color_resolve(v.letterbox, kind, render.BLACK),
	)
	vw, vh := s.texture.width, s.texture.height
	o := s.orientation
	dest := video_rect_from_area(
		content,
		video_transform_display_size(v.transform, o, vw, vh),
		{v.fit, v.zoom, v.center},
	)
	if v.fit == .Zoom {
		// whole physical pixels keep a 1:1 video sharp
		px := render.renderer_scaling(r)
		dest.x = math.round(dest.x * px) / px
		dest.y = math.round(dest.y * px) / px
	}
	render.renderer_push_clip(r, content)
	defer render.renderer_pop_clip(r)
	render.renderer_draw_video(
		r,
		s.texture,
		dest,
		video_transform_source_rect(v.transform, o, vw, vh),
		theme_color_resolve(v.tint, kind, render.WHITE),
		video_transform_quarter_turns(v.transform, o),
	)
}

@(private = "file", rodata)
VIDEO_OPS := Video_Ops {
	paint = video_paint,
	destroy = proc(w: ^Widget) {
		surface_detach(w)
		free(w.video, w.ui.allocator)
	},
}
