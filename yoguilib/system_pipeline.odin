package yoguilib

// Registration of widget systems and dispatch to them.

import "core:slice"
import sdl "vendor:sdl3"

import "render"

// Adds `s` in priority order and calls `on_register`.
ui_register_system :: proc(
	ui: ^Ui,
	s: ^Widget_System,
	loc := #caller_location,
) {
	assert(s != nil, "system must not be nil", loc)
	if s.serial != 0 {
		assert(s.ui == ui, "system belongs to another Ui", loc)
		return
	}
	index := len(ui.systems)
	for other, i in ui.systems {
		if s.priority < other.priority {
			index = i
			break
		}
	}
	inject_at(&ui.systems, index, s, loc)
	ui.last_system_serial += 1
	s.serial = ui.last_system_serial
	s.ui = ui
	remove_value(&ui.dead_systems, s)
	if s.procs != nil && s.procs.on_register != nil {
		s.procs.on_register(s)
	}
}

// Removes `s` with its timers, frame request and watches; its `destroy` runs
// once no callback is running.
ui_unregister_system :: proc(ui: ^Ui, s: ^Widget_System) {
	if s.ui != ui || s.serial == 0 {
		return
	}
	ui_dispatch_begin(ui)
	defer ui_dispatch_end(ui)
	remove_value(&ui.systems, s)
	s.serial = 0
	if s.procs != nil && s.procs.on_unregister != nil {
		s.procs.on_unregister(s)
	}
	s.ui = nil
	// after `on_unregister`, which may still have started some
	timer_stop_owner(&ui.timers, s)
	frame_clock_cancel(&ui.frames, s)
	model_store_on_system_unregistered(&ui.models, s)
	append(&ui.dead_systems, s)
}

@(private = "file")
capture_order :: proc(s: ^Widget_System) -> int {
	return s.capture_priority.? or_else s.priority
}

// The systems of `phase` in running order, in the temporary allocator, so
// that callbacks may register and unregister.
pipeline_systems :: proc(ui: ^Ui, phase: System_Phase) -> []^Widget_System {
	list := make([dynamic]^Widget_System, context.temp_allocator)
	for s in ui.systems {
		if phase in s.phases && s.procs != nil {
			append(&list, s)
		}
	}
	if phase == .Capture {
		// a stable insertion sort: `slice.stable_sort_by` adds over 100 KB
		// to the binary, and there are only a few systems
		for i in 1 ..< len(list) {
			for j := i; j > 0; j -= 1 {
				if capture_order(list[j]) >= capture_order(list[j - 1]) {
					break
				}
				list[j], list[j - 1] = list[j - 1], list[j]
			}
		}
	}
	return list[:]
}

system_context :: proc(ui: ^Ui) -> System_Context {
	ctx := System_Context {
		ui        = ui,
		root      = ui_root(ui),
		visible   = ui.visible[:],
		unclipped = ui.unclipped[:],
	}
	if ui.window.handle != nil {
		ctx.window = &ui.window
		ctx.renderer = ui.window.renderer
	}
	return ctx
}

// Capture or bubble pass; stops at the first system which consumes.
pipeline_handle_event :: proc(
	ui: ^Ui,
	ev: App_Event,
	phase: System_Phase,
) -> (
	result: System_Event_Result,
) {
	ctx := system_context(ui)
	for s in pipeline_systems(ui, phase) {
		handle := s.procs.handle_event
		if phase == .Capture {
			handle = s.procs.handle_capture_event
		}
		if handle == nil || s.serial == 0 {
			continue
		}
		r := handle(s, ev, &ctx)
		result.request_pipeline_pass |= r.request_pipeline_pass
		if r.consumed {
			result.consumed = true
			break
		}
	}
	return
}

// Delivers to the target only; drops the event of a target which was
// unregistered since.
pipeline_system_event :: proc(
	ui: ^Ui,
	data: System_Data,
) -> System_Event_Result {
	for s in ui.systems {
		if s == data.target && s.serial == data.serial {
			if s.procs == nil || s.procs.handle_system_event == nil {
				break
			}
			ctx := system_context(ui)
			return s.procs.handle_system_event(s, data, &ctx)
		}
	}
	return {}
}

// Calls `on_models_changed` if `s` is still registered; true requests a
// pipeline pass.
pipeline_models_changed :: proc(ui: ^Ui, s: ^Widget_System) -> bool {
	if !slice.contains(ui.systems[:], s) ||
	   s.procs == nil ||
	   s.procs.on_models_changed == nil {
		return false
	}
	ctx := system_context(ui)
	return s.procs.on_models_changed(s, &ctx)
}

pipeline_run_update :: proc(ui: ^Ui) {
	ctx := system_context(ui)
	pipeline_run_phase(ui, .Update, &ctx)
}

@(private)
layout_system_init :: proc(s: ^Widget_System) {
	s.procs = &LAYOUT_PROCS
	s.phases = {.Layout}
}

@(private = "file", rodata)
LAYOUT_PROCS := Widget_System_Procs {
	layout = proc(s: ^Widget_System, ctx: ^System_Context) {
		layout_run(ctx.unclipped, ctx.renderer)
	},
}

// Renders a frame if anything is dirty (see `pipeline_render_frame`), saves a
// requested screenshot and swaps. True if it did.
pipeline_update_and_render :: proc(ui: ^Ui) -> bool {
	if !pipeline_render_frame(ui) {
		return false
	}
	if ui.screenshot_path != "" {
		pipeline_save_screenshot(ui)
	}
	window_swap(&ui.window)
	return true
}

// Runs pre layout, layout and post layout (if the layout is dirty) and render
// (if anything is dirty) without swapping. True if it rendered; nothing runs
// without a window.
pipeline_render_frame :: proc(ui: ^Ui) -> bool {
	ui_dispatch_begin(ui)
	defer ui_dispatch_end(ui)
	root := ui_root(ui)
	r := ui.window.renderer
	if root == nil || r == nil {
		return false
	}

	// the root fills the window
	size := render.renderer_logic_size(r)
	if full := (render.Rect{0, 0, size.x, size.y}); root.rect != full {
		root.rect = full
		widget_update(root, .All)
	}
	if ui.painted_theme != model_version(&ui.theme) {
		widget_update(root, .Visuals)
		ui.painted_theme = model_version(&ui.theme)
	}
	when ODIN_DEBUG {
		pipeline_check_missed_updates(ui)
	}

	ctx := system_context(ui)
	layout_dirty := widget_is_tree_layout_dirty(root)
	if layout_dirty || len(ui.unclipped) == 0 {
		collect_unclipped(ui, &ctx)
	}
	if layout_dirty || len(ui.visible) == 0 {
		collect_visible(ui, &ctx, size)
	}
	for s in pipeline_systems(ui, .Pre_Layout) {
		if s.procs.pre_layout != nil && s.serial != 0 {
			s.procs.pre_layout(s, &ctx)
		}
		if ctx.unclipped_dirty {
			ctx.unclipped_dirty = false
			collect_unclipped(ui, &ctx)
		}
	}
	if widget_is_tree_layout_dirty(root) || len(ui.visible) == 0 {
		collect_unclipped(ui, &ctx)
		old := layout_snapshot(ctx.unclipped)
		pipeline_run_phase(ui, .Layout, &ctx)
		layout_mark_moved(ctx.unclipped, old)
		widget_clear_layout_dirty(root)
		collect_unclipped(ui, &ctx)
		collect_visible(ui, &ctx, size)
		pipeline_run_phase(ui, .Post_Layout, &ctx)
	}

	rendered := widget_is_tree_dirty(root)
	if rendered {
		kind := ui.theme.kind
		render.renderer_clear_frame(r, theme_palette(kind)[.Window_Bg])
		pipeline_run_phase(ui, .Render, &ctx)
		render.renderer_flush(r)
		widget_clear_dirty(root)
	}
	when ODIN_DEBUG {
		update_checker_snapshot(&ui.checker, root)
	}
	return rendered
}

// Debug builds: logs widgets changed since the last frame without a
// `widget_update`. Also for loop steps which render nothing, since a missed
// update is why nothing is dirty.
pipeline_check_missed_updates :: proc(ui: ^Ui) {
	root := ui_root(ui)
	if root == nil {
		return
	}
	for m in update_checker_take_missed(&ui.checker, root) {
		text := missed_update_describe(m)
		sdl.Log("yoguilib: missed update: %.*s", i32(len(text)), raw_data(text))
	}
}

@(private = "file")
pipeline_save_screenshot :: proc(ui: ^Ui) {
	image, ok := render.renderer_capture_frame(
		ui.window.renderer,
		context.temp_allocator,
	)
	if !ok || !render.image_save_png(image, ui.screenshot_path) {
		sdl.Log("yoguilib: screenshot failed")
	}
	delete(ui.screenshot_path, ui.allocator)
	ui.screenshot_path = ""
}

@(private = "file")
collect_unclipped :: proc(ui: ^Ui, ctx: ^System_Context) {
	widgets_collect_visible(ctx.root, {}, true, &ui.unclipped)
	ctx.unclipped = ui.unclipped[:]
}

@(private = "file")
collect_visible :: proc(
	ui: ^Ui,
	ctx: ^System_Context,
	viewport: render.Point,
) {
	widgets_collect_visible(ctx.root, viewport, false, &ui.visible)
	ctx.visible = ui.visible[:]
}

@(private = "file")
pipeline_run_phase :: proc(
	ui: ^Ui,
	phase: System_Phase,
	ctx: ^System_Context,
) {
	for s in pipeline_systems(ui, phase) {
		run: proc(s: ^Widget_System, ctx: ^System_Context)
		#partial switch phase {
		case .Update:
			run = s.procs.update
		case .Layout:
			run = s.procs.layout
		case .Post_Layout:
			run = s.procs.post_layout
		case .Render:
			run = s.procs.render
		}
		if run != nil && s.serial != 0 {
			run(s, ctx)
		}
	}
}
