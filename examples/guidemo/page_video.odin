package main

// A synthetic video in two views of one stream, with a progress bar and
// transport buttons.

import "core:fmt"
import sdl "vendor:sdl3"

import yg "../../yoguilib"
import "../../yoguilib/controls"
import "../../yoguilib/render"
import "../../yoguilib/video"

VIDEO_QUEUE_CAPACITY :: 4
VIDEO_SEEK_STEP_US :: 5_000_000

// Registered with the prefix "guidemo.video".
Video_Events :: struct {
	presented:  yg.View_Event(yg.Video_Presented),
	eos:        yg.View_Event(video.Eos),
	seek:       yg.View_Event(controls.Scroll_Pos),
	drag:       yg.View_Event(controls.Drag_State),
	play:       yg.Event_Id,
	back5:      yg.Event_Id,
	frame_back: yg.Event_Id,
	frame_fwd:  yg.Event_Id,
	fwd5:       yg.Event_Id,
}

Video_Page_Model :: struct {
	using model: yg.Model,
	state:       Transport_State,
	// Of the mirror view, cycled with [C].
	mirror_fit:  yg.Video_Fit,
}

Video_Page :: struct {
	using base:     Page_Base,
	events:         Video_Events,
	model:          yg.Model_Handle(Video_Page_Model),
	// In milliseconds.
	progress:       yg.Model_Handle(controls.Scrollbar_Model),
	format:         Synthetic_Format,
	source:         Synthetic_Source,
	queue:          video.Frame_Queue,
	clock:          video.System_Clock,
	stream:         yg.Video_Stream,
	producer:       video.Producer,
	transport:      Video_Transport,
	video:          ^yg.Widget,
	mirror:         ^yg.Widget,
	mirror_label:   ^yg.Widget,
	timecode_label: ^yg.Widget,
	play_button:    ^yg.Widget,
}

video_fit_next :: proc(fit: yg.Video_Fit) -> yg.Video_Fit {
	#partial switch fit {
	case .Contain:
		return .Cover
	case .Cover:
		return .Stretch
	}
	return .Contain
}

mirror_caption :: proc(fit: yg.Video_Fit) -> string {
	names := [yg.Video_Fit]string {
		.Contain = "contain",
		.Cover   = "cover",
		.Stretch = "stretch",
		.Zoom    = "zoom",
	}
	return fmt.tprintf(
		"Mirror view: same VideoStream, tinted.\n" +
		"VideoFit.%s  ([C] cycles the fit)",
		names[fit],
	)
}

// "hh:mm:ss:ff" of a frame count, in the temp allocator.
timecode_from_frames :: proc(frames: i64, fps: int) -> string {
	rate := i64(fps)
	seconds := frames / rate
	return fmt.tprintf(
		"%02d:%02d:%02d:%02d",
		seconds / 3600,
		seconds / 60 % 60,
		seconds % 60,
		frames % rate,
	)
}

format_timecode :: proc(position_us, duration_us: i64, fps: int) -> string {
	frame := video.frame_from_pts(position_us, fps)
	total := video.frame_from_pts(duration_us, fps)
	return fmt.tprintf(
		"%s / %s  frame %d",
		timecode_from_frames(frame, fps),
		timecode_from_frames(total, fps),
		frame,
	)
}

video_page_build :: proc(
	demo: ^Demo,
	index: int,
	root: ^yg.Widget,
) -> rawptr {
	p := page_new(Video_Page, demo, index)
	ui := demo.ui
	yg.event_set_register(ui, &p.events, "guidemo.video")
	p.format = synthetic_format_default()
	synthetic_source_init(&p.source, p.format, demo.allocator)
	video.frame_queue_init(&p.queue, VIDEO_QUEUE_CAPACITY, demo.allocator)
	video.producer_init(
		&p.producer,
		&p.queue,
		synthetic_source_frame_source(&p.source),
		{end_of_stream, p},
		demo.allocator,
	)
	yg.video_stream_init(
		&p.stream,
		&p.queue,
		video.system_clock_media(&p.clock),
		allocator = demo.allocator,
	)
	frame_us := i64(1_000_000 / p.format.fps)
	video_transport_init(
		&p.transport,
		&p.queue,
		&p.clock,
		p.format.duration_us,
		frame_us,
		&p.stream,
	)

	p.model = yg.model_create_shared(&ui.models, Video_Page_Model)
	m := p.model.model
	m.state = p.transport.state
	m.mirror_fit = .Cover
	p.progress = yg.model_create_shared(&ui.models, controls.Scrollbar_Model)
	controls.scrollbar_model_set(
		p.progress.model,
		0,
		(p.format.duration_us - frame_us) / 1000,
		500,
		1000,
		0,
	)

	build_player(p, root)
	build_pipeline(p, root)
	video_sync(p)
	slots := [3]yg.Model_Slot_Id {
		demo.model.model.slot,
		m.slot,
		p.progress.model.slot,
	}
	page_watch(demo, root, video_update, p, m.slot)
	page_push(p, &VIDEO_PAGE_PROCS, ..slots[:])
	sync_activation(p)
	video_status(p)
	return p
}

video_page_destroy :: proc(demo: ^Demo, state: rawptr) {
	p := (^Video_Page)(state)
	video.frame_queue_destroy(&p.queue)
	synthetic_source_destroy(&p.source)
	free(p, demo.allocator)
}

// On the producer's thread.
@(private = "file")
end_of_stream :: proc(data: rawptr, generation: u32, failed: bool) {
	p := (^Video_Page)(data)
	yg.ui_send_event(
		p.demo.ui,
		yg.view_event_make(p.events.eos, {}, video.Eos{generation}),
	)
}

@(private = "file")
build_player :: proc(p: ^Video_Page, root: ^yg.Widget) {
	card := section_card(
		root,
		"videoPlayerCard",
		"videoPlayerCardTitle",
		{20, 68, 800, 572},
		"1. VideoSurface Playback (synthetic 1280x720 I420, 25 fps)",
	)
	p.video = yg.widget_make(
		card.ui,
		card,
		{
			name = "videoSurface",
			rect = {16, 36, 768, 432},
			background = flat_bg(render.BLACK),
		},
	)
	yg.widget_add_video(
		p.video,
		{stream = &p.stream, presented_event = p.events.presented.id},
	)
	controls.scrollbar(
		card.ui,
		card,
		{
			name = "videoProgressBar",
			rect = {16, 474, 768, 22},
			model = p.progress.model,
			direction = .Row,
			event = p.events.seek.id,
			drag_event = p.events.drag.id,
		},
	)
	p.timecode_label = label(
		card,
		"videoTimecodeLabel",
		{16, 500, 768, 20},
		"00:00:00:00 / 00:00:00:00  frame 0",
		HIGHLIGHT_TEXT,
		13,
	)

	row := control_row(card, "videoTransportRow", {16, 526, 768, 34}, 8)
	button :: proc(
		row: ^yg.Widget,
		name, caption: string,
		action: yg.Event_Id,
	) -> ^yg.Widget {
		return controls.button(
			row.ui,
			row,
			{
				name = name,
				text = caption,
				rect = {0, 0, 100, 34},
				size = yg.size_fixed(100, 34),
				action = action,
			},
		)
	}
	e := p.events
	button(row, "videoBack5Btn", "-5 s", e.back5)
	button(row, "videoFrameBackBtn", "-1 frame", e.frame_back)
	p.play_button = button(row, "videoPlayBtn", "Play", e.play)
	button(row, "videoFrameFwdBtn", "+1 frame", e.frame_fwd)
	button(row, "videoFwd5Btn", "+5 s", e.fwd5)
}

@(private = "file")
build_pipeline :: proc(p: ^Video_Page, root: ^yg.Widget) {
	card := section_card(
		root,
		"videoInfoCard",
		"videoInfoCardTitle",
		{840, 68, 420, 572},
		"2. Presentation Pipeline",
	)
	label(
		card,
		"videoInfoBody",
		{16, 40, 388, 278},
		"- A producer thread fills I420 frames from an\n" +
		"  8-buffer pool into a 4-frame Frame_Queue.\n" +
		"- Video_System pops the frame due at System_Clock\n" +
		"  time, uploads its planes and draws it\n" +
		"  letterboxed (VideoFit.contain).\n" +
		"- Each presented frame sends [pts, generation];\n" +
		"  frames older than the last seek are ignored.\n" +
		"- Seek: queue flush, clock seek, producer seek;\n" +
		"  the first frame of the new generation shows\n" +
		"  at once, even when paused.\n" +
		"- Dragging the progress thumb pauses playback;\n" +
		"  it resumes when the drag ends.\n" +
		"- Frames: 75% colour bars, a white box moving\n" +
		"  with pts and frame % 50, and a 16-bit\n" +
		"  frame-number strip at the bottom.",
		HINT_TEXT,
		12,
		multiline = true,
	)
	fit := p.model.model.mirror_fit
	p.mirror_label = label(
		card,
		"videoMirrorLabel",
		{16, 322, 388, 36},
		mirror_caption(fit),
		HINT_TEXT,
		12,
		multiline = true,
	)
	p.mirror = yg.widget_make(
		card.ui,
		card,
		{
			name = "videoMirror",
			rect = {16, 362, 388, 194},
			background = flat_bg(render.BLACK),
		},
	)
	yg.widget_add_video(
		p.mirror,
		{
			stream = &p.stream,
			fit = fit,
			tint = render.Color{0.55, 0.85, 1, 1},
		},
	)
}

// Shows the model.
@(private = "file")
video_sync :: proc(p: ^Video_Page) {
	m := yg.handle_get(p.model)
	yg.widget_update_caption(
		p.timecode_label,
		format_timecode(
			m.state.position_us,
			p.format.duration_us,
			p.format.fps,
		),
	)
	yg.widget_update_caption(
		p.play_button,
		"Pause" if m.state.playing else "Play",
	)
	if yg.assign_if_changed(&p.mirror.video.fit, m.mirror_fit) {
		yg.widget_update(p.mirror, .Visuals)
	}
	yg.widget_update_caption(p.mirror_label, mirror_caption(m.mirror_fit))
}

@(private = "file")
video_update :: proc(data: rawptr) {
	video_sync((^Video_Page)(data))
}

@(private = "file")
video_status :: proc(p: ^Video_Page) {
	state := yg.handle_get(p.model).state
	demo_page_status(
		p.demo,
		p.index,
		fmt.tprintf(
			"%s | %s",
			"Playing" if state.playing else "Paused",
			format_timecode(
				state.position_us,
				p.format.duration_us,
				p.format.fps,
			),
		),
	)
}

// Commits the transport state and moves the progress bar.
@(private = "file")
sync_model :: proc(p: ^Video_Page) {
	if yg.handle_get(p.model).state != p.transport.state {
		yg.handle_edit(p.model).state = p.transport.state
		yg.handle_commit(p.model)
	}
	if p.transport.dragging {
		return
	}
	bar := yg.handle_get(p.progress)
	ms := controls.scrollbar_model_clamp(bar, p.transport.position_us / 1000)
	if bar.value != ms {
		yg.handle_edit(p.progress).value = ms
		yg.handle_commit(p.progress)
	}
}

// Starts the producer the first time the page shows; leaving it pauses.
@(private = "file")
sync_activation :: proc(p: ^Video_Page) {
	if page_is_active(p) {
		if !video.producer_is_running(&p.producer) {
			video.producer_start(&p.producer, p.transport.position_us)
			p.transport.producer = &p.producer
		}
	} else if p.transport.playing {
		video_transport_pause(&p.transport)
		sync_model(p)
	}
}

@(private = "file")
view_event :: proc(p: ^Video_Page, ev: yg.App_Event) -> bool {
	data := ev.data.(yg.View_Data)
	e := &p.events
	t := &p.transport
	switch data.id {
	case e.play:
		video_transport_toggle_play(t)
	case e.back5:
		video_transport_seek_by(t, -VIDEO_SEEK_STEP_US)
	case e.fwd5:
		video_transport_seek_by(t, VIDEO_SEEK_STEP_US)
	case e.frame_back:
		video_transport_step(t, -1)
	case e.frame_fwd:
		video_transport_step(t, 1)
	case e.seek.id:
		pos := yg.view_event_payload(e.seek, ev)
		video_transport_seek_to(t, pos.offset * 1000)
	case e.drag.id:
		if yg.view_event_payload(e.drag, ev).active {
			video_transport_begin_drag(t)
		} else {
			video_transport_end_drag(t)
		}
	case e.presented.id:
		shown := yg.view_event_payload(e.presented, ev)
		video_transport_on_presented(t, shown.pts_us, shown.generation)
	case e.eos.id:
		video_transport_on_end(
			t,
			yg.view_event_payload(e.eos, ev).generation,
		)
	case:
		return false
	}
	sync_model(p)
	return true
}

@(private = "file", rodata)
VIDEO_PAGE_PROCS := yg.Controller_Procs {
	// stops the producer and releases the textures while the window exists
	on_pop = proc(c: ^yg.Controller) {
		p := (^Video_Page)(c.data)
		video_transport_close(&p.transport)
		yg.video_stream_destroy(&p.stream)
	},
	on_models_changed = proc(c: ^yg.Controller) {
		p := (^Video_Page)(c.data)
		sync_activation(p)
		video_status(p)
	},
	handle_event = proc(c: ^yg.Controller, ev: yg.App_Event) -> bool {
		p := (^Video_Page)(c.data)
		#partial switch k in ev.data {
		case yg.Key_Data:
			if page_is_active(p) && is_key(ev, sdl.K_C, .C) {
				m := yg.handle_edit(p.model)
				m.mirror_fit = video_fit_next(m.mirror_fit)
				yg.handle_commit(p.model)
				return true
			}
		case yg.View_Data:
			return view_event(p, ev)
		}
		return false
	},
}
