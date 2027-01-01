// Draws of the gradient, pattern and blur programs.
package render

import gl "vendor:OpenGL"

// Uniform values of `paint.frag.glsl`.
Gradient_Uniforms :: struct {
	// 0 linear (`p0` to `p1`), 1 radial (`p0`, `r0` to `p1`, `r1`).
	kind:         i32,
	// Logic to gradient space, column-major.
	inverse:      [9]f32,
	p0, p1:       Point,
	r0, r1:       f32,
	// Straight alpha, sorted by offset.
	stop_colors:  [MAX_GRADIENT_STOPS]Color,
	stop_offsets: [MAX_GRADIENT_STOPS]f32,
	stop_count:   i32,
}

// Uniform values of `pattern.frag.glsl`.
Pattern_Uniforms :: struct {
	texture:   u32,
	// Logic to normalized tile coordinates, column-major.
	inverse:   [9]f32,
	tint:      Color,
	// Bit 0 repeats in x, bit 1 in y; also the index of the sampler.
	repeat:    i32,
	mode:      Texture_Mode,
	bottom_up: bool,
}

// A transform as a column-major mat3.
transform_mat3 :: proc(t: Transform2d) -> [9]f32 {
	return {t.a, t.b, 0, t.c, t.d, 0, t.e, t.f, 1}
}

// Samplers of the four repeat modes.
@(private)
pattern_samplers_init :: proc(samplers: ^[4]u32) {
	gl.GenSamplers(4, &samplers[0])
	for s, i in samplers {
		wrap_s: i32 = gl.REPEAT if i & 1 != 0 else gl.CLAMP_TO_EDGE
		wrap_t: i32 = gl.REPEAT if i & 2 != 0 else gl.CLAMP_TO_EDGE
		gl.SamplerParameteri(s, gl.TEXTURE_MIN_FILTER, gl.LINEAR)
		gl.SamplerParameteri(s, gl.TEXTURE_MAG_FILTER, gl.LINEAR)
		gl.SamplerParameteri(s, gl.TEXTURE_WRAP_S, wrap_s)
		gl.SamplerParameteri(s, gl.TEXTURE_WRAP_T, wrap_t)
	}
}

// Draws gradient triangles of (x, y), or of (x, y, u, v) with the alpha
// multiplied by that of `mask`. The blend state is left as it is.
@(private)
renderer_draw_gradient :: proc(
	r: ^Renderer,
	vertices: []f32,
	u: ^Gradient_Uniforms,
	resolution: Point,
	mask: u32 = 0,
) {
	kind: Pipeline_Kind = .Gradient_Mask if mask != 0 else .Gradient
	p := renderer_use_at(r, kind, {}, resolution)
	l := &p.locations
	gl.Uniform1i(l[.Kind], u.kind)
	gl.UniformMatrix3fv(l[.Inv_Xf], 1, false, &u.inverse[0])
	gl.Uniform2f(l[.P0], u.p0.x, u.p0.y)
	gl.Uniform2f(l[.P1], u.p1.x, u.p1.y)
	gl.Uniform1f(l[.R0], u.r0)
	gl.Uniform1f(l[.R1], u.r1)
	n: i32 = MAX_GRADIENT_STOPS
	gl.Uniform4fv(l[.Stop_Colors], n, &u.stop_colors[0][0])
	gl.Uniform1fv(l[.Stop_Offsets], n, &u.stop_offsets[0])
	gl.Uniform1i(l[.Stop_Count], u.stop_count)
	if mask != 0 {
		gl.ActiveTexture(gl.TEXTURE0)
		gl.BindTexture(gl.TEXTURE_2D, mask)
	}
	pipeline_draw(p, gl.TRIANGLES, vertices)
	if mask != 0 {
		gl.BindTexture(gl.TEXTURE_2D, 0)
	}
}

// `renderer_draw_gradient` for a pattern; the mask is on texture unit 1.
@(private)
renderer_draw_pattern :: proc(
	r: ^Renderer,
	vertices: []f32,
	u: ^Pattern_Uniforms,
	resolution: Point,
	mask: u32 = 0,
) {
	kind: Pipeline_Kind = .Pattern_Mask if mask != 0 else .Pattern
	p := renderer_use_at(r, kind, {}, resolution)
	l := &p.locations
	gl.UniformMatrix3fv(l[.Inv_Xf], 1, false, &u.inverse[0])
	gl.Uniform4f(l[.Tint], u.tint.r, u.tint.g, u.tint.b, u.tint.a)
	gl.Uniform1i(l[.Repeat], u.repeat)
	gl.Uniform1i(l[.Mode], i32(u.mode))
	gl.Uniform1i(l[.Bottom_Up], i32(u.bottom_up))
	if mask != 0 {
		gl.ActiveTexture(gl.TEXTURE1)
		gl.BindTexture(gl.TEXTURE_2D, mask)
	}
	gl.ActiveTexture(gl.TEXTURE0)
	gl.BindTexture(gl.TEXTURE_2D, u.texture)
	gl.BindSampler(0, r.samplers[u.repeat & 3])
	pipeline_draw(p, gl.TRIANGLES, vertices)
	gl.BindSampler(0, 0)
	gl.BindTexture(gl.TEXTURE_2D, 0)
	if mask != 0 {
		gl.ActiveTexture(gl.TEXTURE1)
		gl.BindTexture(gl.TEXTURE_2D, 0)
		gl.ActiveTexture(gl.TEXTURE0)
	}
}

// One pass of the separable Gaussian blur of the alpha of the `(0, 0, width,
// height)` region of `source`, into the bound region of the same size.
@(private)
renderer_blur_pass :: proc(
	r: ^Renderer,
	source: ^Offscreen_Target,
	width, height: int,
	sigma: f32,
	vertical: bool,
) {
	w, h := f32(width), f32(height)
	tw, th := f32(source.width), f32(source.height)
	gl.Disable(gl.DEPTH_TEST)
	gl.Disable(gl.CULL_FACE)
	gl.Disable(gl.BLEND)
	p := renderer_use_at(r, .Blur, {}, {w, h})
	l := &p.locations
	if vertical {
		gl.Uniform2f(l[.Direction], 0, 1 / th)
	} else {
		gl.Uniform2f(l[.Direction], 1 / tw, 0)
	}
	gl.Uniform1f(l[.Sigma], sigma)
	gl.Uniform2f(l[.Uv_Min], 0.5 / tw, 0.5 / th)
	gl.Uniform2f(l[.Uv_Max], (w - 0.5) / tw, (h - 0.5) / th)
	gl.ActiveTexture(gl.TEXTURE0)
	gl.BindTexture(gl.TEXTURE_2D, source.texture)
	// GL rows grow upward while logic y grows downward: flip v
	vertices := quad_vertices({0, 0, w, h}, {0, h / th, w / tw, -h / th})
	pipeline_draw(p, gl.TRIANGLES, vertices[:])
	gl.BindTexture(gl.TEXTURE_2D, 0)
}
