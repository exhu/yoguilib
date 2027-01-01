package yoguilib

// The window's reaction to events, and the model of its metrics.

import sdl "vendor:sdl3"

Window_Metrics :: struct {
	// Logic units.
	width, height:   int,
	// Framebuffer pixels.
	pixel_width:     int,
	pixel_height:    int,
	// Framebuffer pixels per logic unit.
	pixel_scaling:   f32,
	display_scaling: f32,
	units_scaling:   f32,
	fullscreen:      bool,
}

// A system model of the `Ui` (`ui.window_metrics`).
Window_Metrics_Model :: struct {
	using model: Model,
	metrics:     Window_Metrics,
}

// Commits only when a field changes.
window_metrics_sync :: proc(
	m: ^Window_Metrics_Model,
	metrics: Window_Metrics,
) {
	if m.metrics == metrics {
		return
	}
	model_edit(m)
	m.metrics = metrics
	model_commit(m)
}

window_metrics :: proc(window: ^Window, fullscreen: bool) -> Window_Metrics {
	return {
		window.width,
		window.height,
		window.pixel_width,
		window.pixel_height,
		window_scaling(window),
		window.display_scaling,
		window.units_scaling,
		fullscreen,
	}
}

// Takes over new sizes and scaling from a window event.
window_handle_event :: proc(window: ^Window, data: Window_Data) {
	sized := data.width > 0 && data.height > 0
	changed :=
		sized &&
		(data.width != window.pixel_width ||
				data.height != window.pixel_height)
	#partial switch data.kind {
	case .Resized:
		if data.scale != window.display_scaling {
			window_set_display_scaling(window, data.scale)
		}
		window_set_pixel_size(window, data.width, data.height)
	case .Display_Scale_Changed:
		window_set_display_scaling(window, data.scale)
		if sized {
			window_set_pixel_size(window, data.width, data.height)
		}
	case .Exposed, .Enter_Fullscreen, .Leave_Fullscreen:
		if changed {
			window_set_pixel_size(window, data.width, data.height)
		}
	}
}

// Window coordinates, in which SDL reports pointer positions, per logic unit.
window_points_per_unit :: proc(window: ^Window) -> f32 {
	if window.renderer == nil || window.handle == nil {
		return 1
	}
	density := sdl.GetWindowPixelDensity(window.handle)
	return window_scaling(window) / (density if density > 0 else 1)
}

// False when the user cannot see the window (hidden, minimized or fully
// covered).
window_is_shown :: proc(window: ^Window) -> bool {
	flags := sdl.GetWindowFlags(window.handle)
	return flags & {.HIDDEN, .MINIMIZED, .OCCLUDED} == {}
}
