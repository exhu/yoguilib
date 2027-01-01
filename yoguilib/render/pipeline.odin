// Shader programs with their streamed vertex arrays: one untyped struct for
// all of them, with the uniform locations found by name.
package render

import gl "vendor:OpenGL"

Uniform :: enum {
	Resolution,
	Color,
	Texture,
	Mode,
	Half_Size,
	Radius,
	Line_Width,
	Dash_Len,
	Gap_Len,
	Pixel_Size,
	Inset,
	Relief,
	Axis,
	Span,
	Gradient,
	Shades,
	Line_Shade,
	Layout,
	Yuv_To_Rgb,
	Offset,
	Chroma_Scale,
	Y,
	U,
	V,
	Kind,
	Inv_Xf,
	P0,
	P1,
	R0,
	R1,
	Stop_Colors,
	Stop_Offsets,
	Stop_Count,
	Mask,
	Tint,
	Repeat,
	Bottom_Up,
	Direction,
	Sigma,
	Uv_Min,
	Uv_Max,
}

@(private = "file", rodata)
UNIFORM_NAMES := [Uniform]cstring {
	.Resolution   = "uResolution",
	.Color        = "uColor",
	.Texture      = "uTexture",
	.Mode         = "uMode",
	.Half_Size    = "uHalfSize",
	.Radius       = "uRadius",
	.Line_Width   = "uLineWidth",
	.Dash_Len     = "uDashLen",
	.Gap_Len      = "uGapLen",
	.Pixel_Size   = "uPixelSize",
	.Inset        = "uInset",
	.Relief       = "uRelief",
	.Axis         = "uAxis",
	.Span         = "uSpan",
	.Gradient     = "uGradient",
	.Shades       = "uShades",
	.Line_Shade   = "uLineShade",
	.Layout       = "uLayout",
	.Yuv_To_Rgb   = "uYuvToRgb",
	.Offset       = "uOffset",
	.Chroma_Scale = "uChromaScale",
	.Y            = "uY",
	.U            = "uU",
	.V            = "uV",
	.Kind         = "uKind",
	.Inv_Xf       = "uInvXf",
	.P0           = "uP0",
	.P1           = "uP1",
	.R0           = "uR0",
	.R1           = "uR1",
	.Stop_Colors  = "uStopColors",
	.Stop_Offsets = "uStopOffsets",
	.Stop_Count   = "uStopCount",
	.Mask         = "uMask",
	.Tint         = "uTint",
	.Repeat       = "uRepeat",
	.Bottom_Up    = "uBottomUp",
	.Direction    = "uDirection",
	.Sigma        = "uSigma",
	.Uv_Min       = "uUvMin",
	.Uv_Max       = "uUvMax",
}

Pipeline :: struct {
	program:    u32,
	vao:        u32,
	vbo:        u32,
	// Allocated VBO size in bytes.
	capacity:   int,
	// Floats per vertex: position, plus texture or local coordinates if 4.
	stride:     int,
	// -1 for uniforms the program does not have; GL ignores those.
	locations:  [Uniform]i32,
	resolution: Vec2_Cache,
}

// `components` is 2 (vec2 position at location 0) or 4 (also a vec2 at
// location 1). Returns false if the program cannot be built.
pipeline_init :: proc(
	p: ^Pipeline,
	vertex_source, fragment_source: string,
	components: int,
) -> bool {
	p.program = program_build(vertex_source, fragment_source)
	if p.program == 0 {
		return false
	}
	for name, uniform in UNIFORM_NAMES {
		p.locations[uniform] = gl.GetUniformLocation(p.program, name)
	}
	p.stride = components
	gl.GenVertexArrays(1, &p.vao)
	gl.BindVertexArray(p.vao)
	gl.GenBuffers(1, &p.vbo)
	gl.BindBuffer(gl.ARRAY_BUFFER, p.vbo)
	stride := i32(components * size_of(f32))
	gl.EnableVertexAttribArray(0)
	gl.VertexAttribPointer(0, 2, gl.FLOAT, false, stride, 0)
	if components == 4 {
		gl.EnableVertexAttribArray(1)
		gl.VertexAttribPointer(1, 2, gl.FLOAT, false, stride, 2 * size_of(f32))
	}
	gl.BindVertexArray(0)
	gl.BindBuffer(gl.ARRAY_BUFFER, 0)
	return true
}

// Safe on a zeroed pipeline.
pipeline_destroy :: proc(p: ^Pipeline) {
	gl.DeleteBuffers(1, &p.vbo)
	gl.DeleteVertexArrays(1, &p.vao)
	gl.DeleteProgram(p.program)
	p^ = {}
}

// Streams `vertices` and draws them. The program and uniforms must be set.
// The VAO and VBO stay bound: every draw binds its own.
pipeline_draw :: proc(p: ^Pipeline, mode: u32, vertices: []f32) {
	if len(vertices) == 0 {
		return
	}
	gl.BindVertexArray(p.vao)
	gl.BindBuffer(gl.ARRAY_BUFFER, p.vbo)
	buffer_upload_dynamic(
		&p.capacity,
		raw_data(vertices),
		len(vertices) * size_of(f32),
	)
	gl.DrawArrays(mode, 0, i32(len(vertices) / p.stride))
	telemetry_draw()
}
