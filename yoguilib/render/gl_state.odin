// The GL state the renderer tracks instead of querying it: the current
// program, the framebuffer, viewport and clear color (the scissor is owned
// by the clip stack). New GL code must go through these, or the debug check
// `renderer_check_state` fails.
package render

import gl "vendor:OpenGL"

// Current GL program of one context, so redundant `UseProgram` calls are
// skipped.
Program_Tracker :: struct {
	// Bound by the last `program_tracker_use`; 0 when unknown.
	current:       u32,
	invalidations: u32,
}

program_tracker_use :: proc(t: ^Program_Tracker, program: u32) {
	if program != t.current {
		gl.UseProgram(program)
		t.current = program
	}
}

// Forgets the current program and starts a new epoch, so the next use binds
// again and the cached uniforms are uploaded again (on viewport, target and
// scaling changes, and after any direct `UseProgram`).
program_tracker_invalidate :: proc(t: ^Program_Tracker) {
	t.current = 0
	t.invalidations += 1
}

// Uniform cache epoch; never 0, so zeroed caches are stale.
program_tracker_epoch :: proc(t: ^Program_Tracker) -> u32 {
	return t.invalidations % (max(u32) - 1) + 1
}

// Last value uploaded to one vec2 uniform of one program.
Vec2_Cache :: struct {
	value: [2]f32,
	epoch: u32,
}

// Skips the GL call when the value and the epoch are unchanged. The program
// must be current.
vec2_cache_upload :: proc(
	c: ^Vec2_Cache,
	location: i32,
	value: [2]f32,
	epoch: u32,
) {
	if epoch == c.epoch && value == c.value {
		return
	}
	gl.Uniform2f(location, value.x, value.y)
	c^ = {value, epoch}
}

// Tracked target state.
Target_State :: struct {
	framebuffer: u32,
	viewport:    [4]i32,
	clear_color: Color,
}

// Debug builds: asserts that GL agrees with the tracked state. The queries
// may stall the pipeline, so release builds make none.
renderer_check_state :: proc(r: ^Renderer, loc := #caller_location) {
	when ODIN_DEBUG {
		framebuffer: i32
		viewport, box: [4]i32
		clear_color: Color
		gl.GetIntegerv(gl.FRAMEBUFFER_BINDING, &framebuffer)
		gl.GetIntegerv(gl.VIEWPORT, &viewport[0])
		gl.GetIntegerv(gl.SCISSOR_BOX, &box[0])
		gl.GetFloatv(gl.COLOR_CLEAR_VALUE, &clear_color[0])
		scissor := gl.IsEnabled(gl.SCISSOR_TEST)
		ok :=
			u32(framebuffer) == r.state.framebuffer &&
			viewport == r.state.viewport &&
			clear_color == r.state.clear_color &&
			scissor == (len(r.clips.rects) > 0) &&
			(!scissor || box == r.clips.box)
		assert(ok, "tracked GL target state differs from GL", loc)
	}
}
