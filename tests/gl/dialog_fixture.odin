package gl_tests

// Fixture of the dialog tests: a `Ui` with layers, real input through the
// loop and a controller which records the view events.

import "core:strings"
import "core:testing"
import sdl "vendor:sdl3"

import yg "../../yoguilib"
import "../../yoguilib/controls"

Dlg_Seen :: struct {
	id:      yg.Event_Id,
	widget:  yg.Widget_Handle,
	payload: yg.Payload,
	// Of a file dialog result, cloned.
	path:    string,
}

Dlg_Fx :: struct {
	using controller: yg.Controller,
	host:             yg.Ui,
	layers:           controls.Ui_Layers,
	seen:             [dynamic]Dlg_Seen,
	// Key downs which reached the controller.
	keys:             int,
	now:              i64,
	// Result event of file dialogs.
	file_result:      yg.Event_Id,
}

@(private = "file", rodata)
DLG_PROCS := yg.Controller_Procs {
	handle_event = proc(c: ^yg.Controller, ev: yg.App_Event) -> bool {
		f := (^Dlg_Fx)(c.data)
		#partial switch v in ev.data {
		case yg.View_Data:
			s := Dlg_Seen{v.id, v.widget, v.payload, ""}
			if v.id == f.file_result {
				r, _ := yg.payload_get(
					v.payload,
					controls.File_Dialog_Result,
				)
				s.path = strings.clone(r.path)
			}
			// not of interest here
			name := yg.event_name(&f.host.events, v.id)
			if name == "yoguilib.text_input.selection" {
				return true
			}
			append(&f.seen, s)
			return true
		case yg.Key_Data:
			f.keys += int(v.down)
		}
		return false
	},
}

dlg_init :: proc(
	f: ^Dlg_Fx,
	t: ^testing.T,
	width := TEST_WIDTH,
	height := TEST_HEIGHT,
) -> bool {
	yg.ui_init_headless(&f.host)
	gl_test_use_offscreen()
	if !yg.window_init(&f.host.window, "dialogs", width, height) {
		testing.expectf(t, false, "no GL context: %s", sdl.GetError())
		yg.ui_destroy(&f.host)
		return false
	}
	yg.window_set_display_scaling(&f.host.window, 1)
	yg.window_set_pixel_size(&f.host.window, width, height)
	f.now = 1_000_000_000
	yg.ui_set_clock(&f.host, {proc(data: rawptr) -> i64 {
			return (^i64)(data)^
		}, &f.now})
	f.procs = &DLG_PROCS
	f.data = f
	yg.ui_push_controller(&f.host, f)
	f.layers = controls.ui_layers(
		&f.host,
		{width = f32(width), height = f32(height)},
	)
	yg.ui_set_root(&f.host, f.layers.root)
	return true
}

dlg_destroy :: proc(f: ^Dlg_Fx) {
	yg.window_destroy(&f.host.window)
	yg.ui_destroy(&f.host)
	dlg_take(f)
	delete(f.seen)
}

dlg_frame :: proc(f: ^Dlg_Fx) {
	f.now += 16_000_000
	yg.ui_request_system_update(&f.host)
	yg.ui_run_queued_events(&f.host)
	yg.pipeline_render_frame(&f.host)
	yg.ui_run_queued_events(&f.host)
}

dlg_settle :: proc(f: ^Dlg_Fx) {
	for _ in 0 ..< 4 {
		dlg_frame(f)
	}
}

dlg_send :: proc(f: ^Dlg_Fx, data: yg.Event_Data) {
	yg.ui_send_event(&f.host, {data = data})
	yg.ui_run_queued_events(&f.host)
	yg.ui_run_queued_events(&f.host)
}

dlg_mouse :: proc(
	f: ^Dlg_Fx,
	x, y: f32,
	down: bool,
	clicks: u8 = 1,
) {
	dlg_send(
		f,
		yg.Mouse_Button_Data {
			x = x,
			y = y,
			button = 1,
			down = down,
			clicks = clicks,
		},
	)
}

dlg_center :: proc(w: ^yg.Widget) -> (x, y: f32) {
	r := yg.widget_window_rect(w)
	return r.x + r.width / 2, r.y + r.height / 2
}

// Moves to `w`, presses and releases.
dlg_click :: proc(f: ^Dlg_Fx, w: ^yg.Widget, clicks: u8 = 1) {
	x, y := dlg_center(w)
	dlg_send(f, yg.Mouse_Motion_Data{x = x, y = y})
	dlg_mouse(f, x, y, true, clicks)
	dlg_settle(f)
	dlg_mouse(f, x, y, false, clicks)
	dlg_settle(f)
}

dlg_tap :: proc(
	f: ^Dlg_Fx,
	code: sdl.Keycode,
	scancode: sdl.Scancode,
	mod: sdl.Keymod = {},
) {
	for down in ([2]bool{true, false}) {
		dlg_send(
			f,
			yg.Key_Data {
				key = code,
				scancode = scancode,
				down = down,
				mod = mod,
			},
		)
	}
	dlg_settle(f)
}

dlg_type :: proc(f: ^Dlg_Fx, text: string) {
	yg.ui_send_event(
		&f.host,
		yg.event_text_input(0, text, context.temp_allocator),
	)
	yg.ui_run_queued_events(&f.host)
	dlg_settle(f)
}

dlg_take :: proc(f: ^Dlg_Fx) -> []Dlg_Seen {
	out := make([]Dlg_Seen, len(f.seen), context.temp_allocator)
	copy(out, f.seen[:])
	for &s in out {
		if s.path != "" {
			kept := strings.clone(s.path, context.temp_allocator)
			delete(s.path)
			s.path = kept
		}
	}
	clear(&f.seen)
	return out
}
