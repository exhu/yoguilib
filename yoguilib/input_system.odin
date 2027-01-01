package yoguilib

// Pointer input of every `Ui`: hit tests for every motion event in order,
// enter and leave, press, drag, wheel, pinch and cursor capture. The events
// are not consumed.

import "base:runtime"
import sdl "vendor:sdl3"

import "render"

MAX_MOUSE_BUTTONS :: 8

@(private)
Hover_Entry :: struct {
	widget:   Widget_Handle,
	abs_rect: render.Rect,
}

Input_System :: struct {
	using system:      Widget_System,
	// The widget in captured viewport mode, which gets all pointer input.
	persistent:        Widget_Handle,
	persistent_origin: render.Point,
	hovered:           [dynamic]Hover_Entry,
	hover_scratch:     [dynamic]Hover_Entry,
	pressed:           [MAX_MOUSE_BUTTONS]Widget_Handle,
	// Widgets whose `Press_State` and `Hover_State` are set.
	press_mark:        Widget_Handle,
	hover_mark:        Widget_Handle,
	has_capture:       bool,
	has_lock:          bool,
	lock_origin:       render.Point,
	last_press_pos:    render.Point,
	last_mouse:        render.Point,
	has_last_mouse:    bool,
	// Set by `ui_require_viewport_capture`.
	enter_capture:     proc(ui: ^Ui, w: ^Widget),
	leave_capture:     proc(ui: ^Ui),
}

// The cursor stays hidden at its press point.
ui_is_cursor_locked :: proc(ui: ^Ui) -> bool {
	return ui.input_system.has_lock
}

// Drag and release are tracked outside of the window.
ui_is_cursor_captured :: proc(ui: ^Ui) -> bool {
	return ui.input_system.has_capture
}

@(private)
input_system_init :: proc(s: ^Input_System, allocator: runtime.Allocator) {
	s.procs = &INPUT_PROCS
	s.data = s
	s.phases = {.Event, .Pre_Layout, .Post_Layout}
	s.hovered.allocator = allocator
	s.hover_scratch.allocator = allocator
}

// Gives all pointer input to `w`, the cursor locked.
@(private)
input_set_persistent :: proc(ui: ^Ui, w: ^Widget) {
	s := &ui.input_system
	s.persistent = w.handle
	s.persistent_origin =
		s.last_mouse if s.has_last_mouse else s.last_press_pos
	// the release goes to the captured widget only
	input_end_press(ui, ui_widget(ui, s.pressed[1]), false)
	press_mark_move(ui, &s.press_mark, nil, false)
	input_sync_capture(ui)
}

@(private)
input_clear_persistent :: proc(ui: ^Ui) {
	s := &ui.input_system
	if s.persistent == {} {
		return
	}
	s.persistent = {}
	s.pressed = {}
	input_sync_capture(ui)
}

@(private = "file", rodata)
INPUT_PROCS := Widget_System_Procs {
	handle_event = proc(
		s: ^Widget_System,
		ev: App_Event,
		ctx: ^System_Context,
	) -> (
		result: System_Event_Result,
	) {
		input_handle_event(ctx.ui, ev, ctx.visible)
		return
	},
	pre_layout = proc(s: ^Widget_System, ctx: ^System_Context) {
		input_check_persistent(ctx.ui)
		// the pressed widget can no longer be pressed
		in_ := &ctx.ui.input_system
		if in_.press_mark != {} &&
		   !widget_is_usable(ui_widget(ctx.ui, in_.pressed[1])) {
			press_mark_move(ctx.ui, &in_.press_mark, nil, false)
		}
	},
	post_layout = proc(s: ^Widget_System, ctx: ^System_Context) {
		ui := ctx.ui
		input_check_persistent(ui)
		input_sync_capture(ui)
		// hover targets may have moved under the pointer
		in_ := &ui.input_system
		if !in_.has_lock && in_.has_last_mouse {
			input_update_hover(ui, in_.last_mouse, ctx.visible, false)
		}
	},
	on_window_closed = proc(s: ^Widget_System, window: ^Window) {
		input_clear(s.ui)
	},
	on_unregister = proc(s: ^Widget_System) {
		input_clear(s.ui)
	},
	on_widget_released = proc(s: ^Widget_System, w: ^Widget) {
		ui := s.ui
		in_ := &ui.input_system
		if in_.persistent == w.handle {
			in_.persistent = {}
		}
		input_sync_capture(ui)
		if in_.hover_mark == w.handle {
			in_.hover_mark = {}
		}
		if in_.press_mark == w.handle {
			in_.press_mark = {}
		}
	},
	destroy = proc(s: ^Widget_System) {
		in_ := (^Input_System)(s.data)
		delete(in_.hovered)
		delete(in_.hover_scratch)
		in_.hovered = nil
		in_.hover_scratch = nil
	},
}

@(private = "file")
input_clear :: proc(ui: ^Ui) {
	s := &ui.input_system
	s.persistent = {}
	clear(&s.hovered)
	clear(&s.hover_scratch)
	input_end_press(ui, ui_widget(ui, s.pressed[1]), false)
	s.pressed = {}
	s.has_last_mouse = false
	press_mark_move(ui, &s.press_mark, nil, false)
	hover_mark_move(ui, nil)
	input_sync_capture(ui)
}

@(private = "file")
input_handle_event :: proc(ui: ^Ui, ev: App_Event, visible: []Visible_Widget) {
	s := &ui.input_system
	#partial switch v in ev.data {
	case Window_Data:
		if v.kind != .Mouse_Leave {
			return
		}
		s.has_last_mouse = false
		// stops a repeat: the release may never arrive. The widget stays
		// pressed, so returning and releasing over it is still a click
		input_end_press(ui, ui_widget(ui, s.pressed[1]), false)
		press_mark_move(ui, &s.press_mark, nil, false)
		input_update_hover(ui, s.last_mouse, visible, false)
	case Mouse_Motion_Data:
		input_motion(ui, v, visible)
		input_sync_press_mark(ui, {v.x, v.y}, visible)
	case Mouse_Button_Data:
		p := render.Point{v.x, v.y}
		if s.persistent != {} {
			input_persistent_button(ui, v, visible)
		} else if v.down {
			input_down(ui, v, visible)
		} else {
			input_up(ui, v, visible)
		}
		input_sync_press_mark(ui, p, visible)
	case Mouse_Wheel_Data:
		input_gesture(
			ui,
			{false, {v.mouse_x, v.mouse_y}, {v.x, v.y}, 1},
			visible,
		)
	case Pinch_Data:
		// a touchpad pinch happens where the pointer is
		if !v.has_position && !s.has_last_mouse {
			return
		}
		pos := render.Point{v.x, v.y} if v.has_position else s.last_mouse
		input_gesture(ui, {true, pos, {v.dx, v.dy}, v.scale}, visible)
	}
}

// The index of the topmost widget taking input at `p`, or -1.
visible_widgets_hit_test :: proc(
	visible: []Visible_Widget,
	p: render.Point,
) -> int {
	#reverse for v, i in visible {
		if !v.widget.releasing &&
		   v.widget.handle_input &&
		   visible_widget_contains(v, p) {
			return i
		}
	}
	return -1
}

@(private = "file")
is_topmost :: proc(
	visible: []Visible_Widget,
	w: ^Widget,
	p: render.Point,
) -> bool {
	i := visible_widgets_hit_test(visible, p)
	return i >= 0 && visible[i].widget == w
}

// The rect of `w` and whether it is hit at `p`.
@(private = "file")
rect_and_hit :: proc(
	visible: []Visible_Widget,
	w: ^Widget,
	p: render.Point,
) -> (
	rect: render.Rect,
	inside: bool,
) {
	for v in visible {
		if v.widget == w {
			return v.abs_rect, visible_widget_contains(v, p)
		}
	}
	rect = widget_window_rect(w)
	return rect, render.rect_contains(rect, p)
}

@(private = "file")
send_mouse :: proc(
	ui: ^Ui,
	w: ^Widget,
	id: Event_Id,
	rect: render.Rect,
	value: Mouse_Event_Value,
) {
	if id == 0 {
		return
	}
	v := value
	v.local = v.window - {rect.x, rect.y}
	if v.pinch_scale == 0 {
		v.pinch_scale = 1
	}
	ui_pass_view_event(ui, w, id, payload_make(v))
}

@(private = "file")
input_sync_press_mark :: proc(
	ui: ^Ui,
	pos: render.Point,
	visible: []Visible_Widget,
) {
	s := &ui.input_system
	target: ^Widget
	if s.persistent == {} {
		target = ui_widget(ui, s.pressed[1])
	}
	state := press_state_owner(target)
	if state != nil {
		p := s.lock_origin if s.has_lock else pos
		if !widget_is_usable(target) || !is_topmost(visible, target, p) {
			state = nil
		}
	}
	press_mark_move(ui, &s.press_mark, state, false)
}

@(private = "file")
input_down :: proc(
	ui: ^Ui,
	data: Mouse_Button_Data,
	visible: []Visible_Widget,
) {
	s := &ui.input_system
	if s.has_lock {
		return
	}
	p := render.Point{data.x, data.y}
	// widgets without `handle_input` are transparent; the first hit widget
	// is the target and always blocks, a disabled one swallows the press
	i := visible_widgets_hit_test(visible, p)
	if i < 0 {
		return
	}
	v := visible[i]
	w := v.widget
	if !widget_is_enabled(w) {
		return
	}
	btn := data.button
	if btn == 1 &&
	   w.viewport_capture != nil &&
	   w.viewport_capture.capture_on_click &&
	   s.enter_capture != nil {
		s.last_press_pos = p
		s.enter_capture(ui, w)
		return
	}
	if w.mouse_event == nil && w.press_action == nil {
		return
	}
	if int(btn) < MAX_MOUSE_BUTTONS {
		s.pressed[btn] = w.handle
		s.last_press_pos = p
		input_sync_capture(ui)
	}
	if w.mouse_event != nil {
		send_mouse(
			ui,
			w,
			w.mouse_event.mouse_down,
			v.abs_rect,
			{button = btn, inside = true, clicks = data.clicks, window = p},
		)
	}
	if btn == 1 && ui.press != nil {
		ui.press.begin(ui, w, .Mouse)
	}
}

@(private = "file")
input_end_press :: proc(ui: ^Ui, w: ^Widget, activated: bool) {
	if w != nil && ui.press != nil {
		ui.press.end(ui, w, .Mouse, activated)
	}
}

@(private = "file")
input_up :: proc(ui: ^Ui, data: Mouse_Button_Data, visible: []Visible_Widget) {
	s := &ui.input_system
	btn := data.button
	if int(btn) >= MAX_MOUSE_BUTTONS || s.pressed[btn] == {} {
		return
	}
	// while locked the reported position is meaningless: the cursor is
	// restored to the press point
	p := s.lock_origin if s.has_lock else render.Point{data.x, data.y}
	target := ui_widget(ui, s.pressed[btn])
	s.pressed[btn] = {}
	input_sync_capture(ui)
	if !widget_is_usable(target) {
		if btn == 1 {
			input_end_press(ui, target, false)
		}
		return
	}
	is_click := btn == 1 && is_topmost(visible, target, p)
	if me := target.mouse_event; me != nil {
		rect, inside := rect_and_hit(visible, target, p)
		value := Mouse_Event_Value {
			button = btn,
			inside = inside,
			clicks = data.clicks,
			window = p,
		}
		send_mouse(ui, target, me.mouse_up, rect, value)
		if is_click {
			send_mouse(ui, target, me.click, rect, value)
		}
	}
	if btn == 1 {
		input_end_press(ui, target, is_click)
	}
}

@(private = "file")
Gesture :: struct {
	is_pinch: bool,
	pos, rel: render.Point,
	scale:    f32,
}

@(private = "file")
gesture_event :: proc(w: ^Widget, g: Gesture) -> Event_Id {
	me := w.mouse_event
	if me == nil {
		return 0
	}
	return me.pinch if g.is_pinch else me.mouse_wheel
}

@(private = "file")
send_gesture :: proc(
	ui: ^Ui,
	w: ^Widget,
	p: render.Point,
	inside: bool,
	rect: render.Rect,
	g: Gesture,
) {
	send_mouse(
		ui,
		w,
		gesture_event(w, g),
		rect,
		{inside = inside, rel = g.rel, window = p, pinch_scale = g.scale},
	)
}

@(private = "file")
input_gesture :: proc(ui: ^Ui, g: Gesture, visible: []Visible_Widget) {
	s := &ui.input_system
	if s.persistent != {} {
		w := input_persistent_widget(ui)
		if w != nil && gesture_event(w, g) != 0 {
			p := s.persistent_origin
			rect, _ := rect_and_hit(visible, w, p)
			send_gesture(ui, w, p, true, rect, g)
		}
		return
	}
	if s.has_lock {
		return
	}
	i := visible_widgets_hit_test(visible, g.pos)
	if i < 0 {
		return
	}
	// the hit widget blocks what is behind it; bubble up to a handler
	for w := visible[i].widget; w != nil; w = w.parent {
		if !w.releasing && widget_is_enabled(w) && gesture_event(w, g) != 0 {
			rect, inside := rect_and_hit(visible, w, g.pos)
			send_gesture(ui, w, g.pos, inside, rect, g)
			return
		}
	}
}

@(private = "file")
input_motion :: proc(
	ui: ^Ui,
	data: Mouse_Motion_Data,
	visible: []Visible_Widget,
) {
	s := &ui.input_system
	rel := render.Point{data.xrel, data.yrel}
	if s.persistent != {} {
		w := input_persistent_widget(ui)
		if w != nil && w.mouse_event != nil {
			p := s.persistent_origin
			rect, _ := rect_and_hit(visible, w, p)
			send_mouse(
				ui,
				w,
				w.mouse_event.mouse_move,
				rect,
				{inside = true, rel = rel, window = p},
			)
		}
		return
	}
	if s.has_lock {
		// the position stays at the press point, only deltas matter
		input_drag(ui, s.lock_origin, rel, visible)
		return
	}
	p := render.Point{data.x, data.y}
	s.last_mouse = p
	s.has_last_mouse = true
	input_update_hover(ui, p, visible, true)
	input_drag(ui, p, rel, visible)
}

@(private = "file")
input_drag :: proc(ui: ^Ui, p, rel: render.Point, visible: []Visible_Widget) {
	s := &ui.input_system
	stale := false
	for &handle, i in s.pressed {
		if handle == {} {
			continue
		}
		w := ui_widget(ui, handle)
		if !widget_is_usable(w) {
			handle = {}
			stale = true
			continue
		}
		if w.mouse_event == nil || w.mouse_event.mouse_drag == 0 {
			continue
		}
		rect, inside := rect_and_hit(visible, w, p)
		send_mouse(
			ui,
			w,
			w.mouse_event.mouse_drag,
			rect,
			{button = u8(i), inside = inside, rel = rel, window = p},
		)
	}
	// drop a lock or capture held by a widget which became inactive
	if stale && s.has_capture {
		input_sync_capture(ui)
	}
}

@(private = "file")
input_persistent_widget :: proc(ui: ^Ui) -> ^Widget {
	w := ui_widget(ui, ui.input_system.persistent)
	return w if widget_is_usable(w) else nil
}

@(private = "file")
input_check_persistent :: proc(ui: ^Ui) {
	s := &ui.input_system
	if s.persistent != {} && input_persistent_widget(ui) == nil {
		if s.leave_capture != nil {
			s.leave_capture(ui)
		} else {
			input_clear_persistent(ui)
		}
	}
}

@(private = "file")
input_persistent_button :: proc(
	ui: ^Ui,
	data: Mouse_Button_Data,
	visible: []Visible_Widget,
) {
	w := input_persistent_widget(ui)
	if w == nil || w.mouse_event == nil {
		return
	}
	me := w.mouse_event
	p := ui.input_system.persistent_origin
	rect, _ := rect_and_hit(visible, w, p)
	send_mouse(
		ui,
		w,
		me.mouse_down if data.down else me.mouse_up,
		rect,
		{
			button = data.button,
			inside = true,
			clicks = data.clicks,
			window = p,
		},
	)
}

// Applies the strongest capture mode wanted by a pressed widget or captured
// mode. SDL failures are ignored (there may be no pointer).
@(private = "file")
input_sync_capture :: proc(ui: ^Ui) {
	s := &ui.input_system
	wanted: Cursor_Capture = .Lock if s.persistent != {} else .None
	for &handle in s.pressed {
		if handle == {} {
			continue
		}
		w := ui_widget(ui, handle)
		if !widget_is_usable(w) {
			handle = {}
			continue
		}
		if w.mouse_event != nil && w.mouse_event.cursor_capture > wanted {
			wanted = w.mouse_event.cursor_capture
		}
	}
	window := ui.window.handle
	capture := wanted >= .Capture
	lock := wanted >= .Lock
	if capture != s.has_capture {
		s.has_capture = capture
		if window != nil {
			_ = sdl.CaptureMouse(capture)
		}
	}
	if lock && !s.has_lock {
		s.has_lock = true
		s.lock_origin =
			s.persistent_origin if s.persistent != {} else s.last_press_pos
		if window != nil {
			_ = sdl.SetWindowRelativeMouseMode(window, true)
		}
	} else if !lock && s.has_lock {
		s.has_lock = false
		if window != nil {
			_ = sdl.SetWindowRelativeMouseMode(window, false)
			k := window_points_per_unit(&ui.window)
			sdl.WarpMouseInWindow(
				window,
				s.lock_origin.x * k,
				s.lock_origin.y * k,
			)
		}
		s.last_mouse = s.lock_origin
	}
}

@(private = "file")
hover_entry_index :: proc(list: []Hover_Entry, w: Widget_Handle) -> int {
	for e, i in list {
		if e.widget == w {
			return i
		}
	}
	return -1
}

// Sends leave, enter and move for the pointer at `p`. A widget disabled while
// hovered gets no leave.
@(private = "file")
input_update_hover :: proc(
	ui: ^Ui,
	p: render.Point,
	visible: []Visible_Widget,
	send_move: bool,
) {
	s := &ui.input_system
	clear(&s.hover_scratch)
	top := visible_widgets_hit_test(visible, p) if s.has_last_mouse else -1
	if top >= 0 {
		// the hit widget and its ancestors, which come before it
		want := visible[top].widget
		#reverse for v in visible[:top + 1] {
			if v.widget != want {
				continue
			}
			if want.handle_input &&
			   visible_widget_contains(v, p) &&
			   want.mouse_event != nil &&
			   widget_is_enabled(want) {
				append(&s.hover_scratch, Hover_Entry{want.handle, v.abs_rect})
			}
			want = want.parent
			if want == nil {
				break
			}
		}
	}
	for e in s.hovered {
		if hover_entry_index(s.hover_scratch[:], e.widget) >= 0 {
			continue
		}
		w := ui_widget(ui, e.widget)
		if w != nil && w.mouse_event != nil && widget_is_enabled(w) {
			send_mouse(
				ui,
				w,
				w.mouse_event.mouse_leave,
				e.abs_rect,
				{window = p},
			)
		}
	}
	for e in s.hover_scratch {
		w := ui_widget(ui, e.widget)
		if w == nil || w.mouse_event == nil {
			continue
		}
		value := Mouse_Event_Value {
			inside = true,
			window = p,
		}
		if hover_entry_index(s.hovered[:], e.widget) < 0 {
			send_mouse(ui, w, w.mouse_event.mouse_enter, e.abs_rect, value)
		}
		if send_move {
			send_mouse(ui, w, w.mouse_event.mouse_move, e.abs_rect, value)
		}
	}
	s.hovered, s.hover_scratch = s.hover_scratch, s.hovered

	// the `Hover_State` of the topmost input widget
	target: ^Widget
	if top >= 0 && widget_is_enabled(visible[top].widget) {
		target = visible[top].widget
	}
	for target != nil && target.hover_state == nil {
		target = target.parent
	}
	hover_mark_move(ui, target)
}

@(private = "file")
hover_mark_move :: proc(ui: ^Ui, next: ^Widget) {
	s := &ui.input_system
	handle := next.handle if next != nil else Widget_Handle{}
	if handle == s.hover_mark {
		return
	}
	if old := ui_widget(ui, s.hover_mark);
	   old != nil && old.hover_state != nil {
		old.hover_state.is_hovered = false
	}
	s.hover_mark = handle
	if next != nil {
		next.hover_state.is_hovered = true
		next.hover_state.was_entered = true
	}
	ui_request_system_update(ui)
}
