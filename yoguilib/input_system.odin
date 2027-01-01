package yoguilib

// Provisional pointer input: a left mouse button press on a widget with a
// `mouse_down` event sends it as a view event.

Input_System :: struct {
	using system: Widget_System,
}

@(private)
input_system_init :: proc(s: ^Input_System) {
	s.procs = &INPUT_PROCS
	s.data = s
	s.phases = {.Event}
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
		data, ok := ev.data.(Mouse_Button_Data)
		if !ok || !data.down || data.button != u8(Mouse_Button.Left) {
			return
		}
		#reverse for v in ctx.visible {
			w := v.widget
			if w.releasing ||
			   w.hidden ||
			   !w.handle_input ||
			   !visible_widget_contains(v, {data.x, data.y}) {
				continue
			}
			result.consumed = true
			if w.mouse_event == nil ||
			   w.mouse_event.mouse_down == 0 ||
			   !widget_is_enabled(w) {
				return
			}
			view: Widget_Handle
			if w.parent_view != nil {
				view = w.parent_view.handle
			}
			ui_send_event(
				ctx.ui,
				{
					data = View_Data {
						id = w.mouse_event.mouse_down,
						widget = w.handle,
						view_widget = view,
					},
				},
			)
			return
		}
		return
	},
}
