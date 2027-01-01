// Painted video widgets.
package gl_tests

import "core:testing"
import "core:time"
import gl "vendor:OpenGL"

import yg "../../yoguilib"
import "../../yoguilib/render"
import "../../yoguilib/video"

@(private = "file")
Fixture :: struct {
	ui:       yg.Ui,
	root:     ^yg.Widget,
	queue:    video.Frame_Queue,
	clock:    video.System_Clock,
	stream:   yg.Video_Stream,
	releases: int,
	luma:     [16]u8,
	chroma:   [4]u8,
}

// A `Ui` with a test window, a blue root and a paused stream. False without a
// GL context. Release with `fixture_destroy`.
@(private = "file")
fixture_init :: proc(
	f: ^Fixture,
	t: ^testing.T,
	title: string,
	loc := #caller_location,
) -> bool {
	yg.ui_init_headless(&f.ui)
	if !gl_test_window_init(t, &f.ui.window, title, loc) {
		yg.ui_destroy(&f.ui)
		return false
	}
	f.root = yg.widget_make(
		&f.ui,
		nil,
		{background = yg.Background{color = render.Color{0, 0, 1, 1}}},
	)
	yg.ui_set_root(&f.ui, f.root)
	video.frame_queue_init(&f.queue, 4)
	yg.video_stream_init(
		&f.stream,
		&f.queue,
		video.system_clock_media(&f.clock),
	)
	return true
}

@(private = "file")
fixture_destroy :: proc(f: ^Fixture) {
	// while the context is current, for the textures
	yg.video_stream_destroy(&f.stream)
	video.frame_queue_destroy(&f.queue)
	yg.window_destroy(&f.ui.window)
	yg.ui_destroy(&f.ui)
}

@(private = "file")
add_view :: proc(
	f: ^Fixture,
	rect: render.Rect,
	value: yg.Video_Surface,
) -> ^yg.Widget {
	v := value
	v.stream = &f.stream
	w := yg.widget_make(&f.ui, f.root, {rect = rect})
	yg.widget_add_video(w, v)
	return w
}

// A 4x4 I420 frame of the luma in `f.luma`.
@(private = "file")
push_frame :: proc(t: ^testing.T, f: ^Fixture) {
	f.chroma = 128
	frame := video.Frame {
		format = .I420,
		width = 4,
		height = 4,
		release = proc(ctx: rawptr) {
			(^int)(ctx)^ += 1
		},
		release_ctx = &f.releases,
	}
	frame.planes = {
		{raw_data(f.luma[:]), 4},
		{raw_data(f.chroma[:]), 2},
		{raw_data(f.chroma[:]), 2},
	}
	r := video.frame_queue_push(&f.queue, &frame, time.Duration(0))
	testing.expect_value(t, r, video.Push_Result.Accepted)
}

@(private = "file")
paint :: proc(t: ^testing.T, f: ^Fixture, loc := #caller_location) {
	yg.widget_update(f.root, .All)
	testing.expect(t, yg.pipeline_render_frame(&f.ui), loc = loc)
}

@(private = "file")
expect_rgb :: proc(
	t: ^testing.T,
	x, y: int,
	want: [3]int,
	tol := 3,
	loc := #caller_location,
) {
	p := read_at(x, y)
	testing.expectf(
		t,
		near_pixel(p, want.r, want.g, want.b, tol),
		"(%v, %v) is %v, not %v",
		x,
		y,
		p,
		want,
		loc = loc,
	)
}

@(private = "file")
WHITE_RGB :: [3]int{255, 255, 255}
@(private = "file")
RED_RGB :: [3]int{255, 0, 0}
@(private = "file")
GREEN_RGB :: [3]int{0, 255, 0}
@(private = "file")
BLUE_RGB :: [3]int{0, 0, 255}

// A contain view with red letterbox bars and a tinted, stretched second view
// of the same stream share one upload.
@(test)
test_video_widget_paint :: proc(t: ^testing.T) {
	f: Fixture
	if !fixture_init(&f, t, "video widget") {
		return
	}
	defer fixture_destroy(&f)
	w := add_view(
		&f,
		{20, 20, 100, 50},
		{letterbox = render.Color{1, 0, 0, 1}},
	)
	add_view(
		&f,
		{150, 20, 40, 100},
		{fit = .Stretch, tint = render.Color{0, 1, 0, 1}},
	)
	// nothing before the first upload
	paint(t, &f)
	expect_rgb(t, 70, 45, BLUE_RGB)

	f.luma = 235
	push_frame(t, &f)
	// the wake
	yg.ui_run_queued_events(&f.ui)
	paint(t, &f)
	testing.expect_value(t, f.releases, 1)
	testing.expect(t, f.stream.texture.has_frame)
	// a square frame in 100x50: video at x 45..94
	expect_rgb(t, 70, 45, WHITE_RGB)
	expect_rgb(t, 46, 21, WHITE_RGB)
	expect_rgb(t, 93, 68, WHITE_RGB)
	expect_rgb(t, 30, 45, RED_RGB, 0)
	expect_rgb(t, 110, 45, RED_RGB, 0)
	expect_rgb(t, 5, 5, BLUE_RGB, 0)
	expect_rgb(t, 70, 80, BLUE_RGB, 0)
	expect_rgb(t, 170, 70, GREEN_RGB)
	expect_rgb(t, 151, 21, GREEN_RGB)
	expect_rgb(t, 188, 118, GREEN_RGB)
	expect_rgb(t, 145, 70, BLUE_RGB, 0)
	expect_rgb(t, 195, 70, BLUE_RGB, 0)

	// releasing one view keeps the texture and wake for the other
	yg.ui_release_widget(&f.ui, w)
	testing.expect(t, f.stream.texture.has_frame)
	testing.expect(t, video.frame_queue_wake(&f.queue).callback != nil)
	testing.expect_value(t, gl.GetError(), gl.NO_ERROR)
}

// A view's transform crops, turns and mirrors the frame.
@(test)
test_video_widget_transform :: proc(t: ^testing.T) {
	f: Fixture
	if !fixture_init(&f, t, "video transform") {
		return
	}
	defer fixture_destroy(&f)
	w := add_view(
		&f,
		{20, 20, 100, 100},
		{transform = {crop = {0.5, 0, 0.5, 1}, quarter_turns = 1}},
	)
	// the left half white, the top right quarter black, the rest gray
	f.luma = {
		235,
		235,
		16,
		16,
		235,
		235,
		16,
		16,
		235,
		235,
		126,
		126,
		235,
		235,
		126,
		126,
	}
	push_frame(t, &f)
	paint(t, &f)
	// the right half, black over gray, turned cw: gray left, black right; the
	// 2x4 part turned is 4x2, in rows 45..94
	GRAY :: [3]int{128, 128, 128}
	BLACK :: [3]int{0, 0, 0}
	expect_rgb(t, 30, 70, GRAY)
	expect_rgb(t, 110, 70, BLACK)
	w.video.transform.flip_horizontal = true
	yg.widget_update(w, .Visuals)
	paint(t, &f)
	expect_rgb(t, 30, 70, BLACK)
	expect_rgb(t, 110, 70, GRAY)
}
