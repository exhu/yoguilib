// Low-level GL ES helpers: blend state, shaders, streamed buffers, textures.
package render

import gl "vendor:OpenGL"
import sdl "vendor:sdl3"

// Smallest VBO allocation in bytes.
MIN_VBO_CAPACITY :: 256

// Straight-alpha "over" blending, depth test and culling off. Alpha uses
// `ONE, ONE_MINUS_SRC_ALPHA`, so drawing onto a target cleared to
// transparent leaves a correct premultiplied result (alpha `a`, not
// `a * a`).
blend_straight :: proc() {
	gl.Disable(gl.DEPTH_TEST)
	gl.Disable(gl.CULL_FACE)
	gl.Enable(gl.BLEND)
	gl.BlendFuncSeparate(
		gl.SRC_ALPHA,
		gl.ONE_MINUS_SRC_ALPHA,
		gl.ONE,
		gl.ONE_MINUS_SRC_ALPHA,
	)
}

// `blend_straight` for premultiplied sources, e.g. render target textures.
blend_premultiplied :: proc() {
	gl.Disable(gl.DEPTH_TEST)
	gl.Disable(gl.CULL_FACE)
	gl.Enable(gl.BLEND)
	gl.BlendFunc(gl.ONE, gl.ONE_MINUS_SRC_ALPHA)
}

// Returns 0 and logs the reason on failure.
@(private)
shader_compile :: proc(kind: u32, source: string) -> u32 {
	shader := gl.CreateShader(kind)
	data := cstring(raw_data(source))
	length := i32(len(source))
	gl.ShaderSource(shader, 1, &data, &length)
	gl.CompileShader(shader)
	compiled: i32
	gl.GetShaderiv(shader, gl.COMPILE_STATUS, &compiled)
	if compiled == 0 {
		log: [1024]u8
		gl.GetShaderInfoLog(shader, len(log), nil, &log[0])
		sdl.Log("yoguilib: shader compile failed: %s", cstring(&log[0]))
		gl.DeleteShader(shader)
		return 0
	}
	return shader
}

// Compiles and links a program; returns 0 and logs the reason on failure.
program_build :: proc(vertex_source, fragment_source: string) -> u32 {
	vertex := shader_compile(gl.VERTEX_SHADER, vertex_source)
	fragment := shader_compile(gl.FRAGMENT_SHADER, fragment_source)
	defer gl.DeleteShader(vertex)
	defer gl.DeleteShader(fragment)
	if vertex == 0 || fragment == 0 {
		return 0
	}
	program := gl.CreateProgram()
	gl.AttachShader(program, vertex)
	gl.AttachShader(program, fragment)
	gl.LinkProgram(program)
	linked: i32
	gl.GetProgramiv(program, gl.LINK_STATUS, &linked)
	if linked == 0 {
		log: [1024]u8
		gl.GetProgramInfoLog(program, len(log), nil, &log[0])
		sdl.Log("yoguilib: program link failed: %s", cstring(&log[0]))
		gl.DeleteProgram(program)
		return 0
	}
	return program
}

// VBO size for `bytes` of data: the next power of two, at least
// `MIN_VBO_CAPACITY`.
vbo_capacity_for :: proc(bytes: int) -> int {
	capacity := MIN_VBO_CAPACITY
	for capacity < bytes {
		capacity *= 2
	}
	return capacity
}

// Uploads to the bound `ARRAY_BUFFER`, growing it to `vbo_capacity_for` the
// data. The buffer is orphaned first, so that draws still in flight do not
// stall the upload.
buffer_upload_dynamic :: proc(capacity: ^int, data: rawptr, size: int) {
	if size > capacity^ {
		capacity^ = vbo_capacity_for(size)
	}
	gl.BufferData(gl.ARRAY_BUFFER, capacity^, nil, gl.DYNAMIC_DRAW)
	gl.BufferSubData(gl.ARRAY_BUFFER, 0, size, data)
}

// Linear filtering and clamp-to-edge wrapping of the bound 2D texture.
@(private)
texture_apply_params :: proc() {
	gl.TexParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR)
	gl.TexParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR)
	gl.TexParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE)
	gl.TexParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE)
}

// (Re)specifies texture `id` as `width` x `height` of `bytes_per_pixel` 1
// (R8), 2 (RG8) or 4 (RGBA8). `pixels` are tight rows, or nil for undefined
// content. Leaves no texture bound.
@(private)
texture_specify :: proc(
	id: u32,
	width, height, bytes_per_pixel: int,
	pixels: rawptr,
) {
	internal_format, format := texel_format(bytes_per_pixel)
	gl.BindTexture(gl.TEXTURE_2D, id)
	texture_apply_params()
	// the pixel store default of 4 holds outside the plane uploads
	gl.TexImage2D(
		gl.TEXTURE_2D,
		0,
		internal_format,
		i32(width),
		i32(height),
		0,
		format,
		gl.UNSIGNED_BYTE,
		pixels,
	)
	gl.BindTexture(gl.TEXTURE_2D, 0)
	telemetry_texture_alloc(id, width, height, bytes_per_pixel)
}

// GL internal format and pixel format for 1, 2 or 4 bytes per texel.
texel_format :: proc(
	bytes_per_pixel: int,
) -> (
	internal_format: i32,
	format: u32,
) {
	switch bytes_per_pixel {
	case 1:
		return gl.R8, gl.RED
	case 2:
		return gl.RG8, gl.RG
	case 4:
		return gl.RGBA8, gl.RGBA
	}
	panic("bytes per pixel must be 1, 2 or 4")
}

// All owned textures are deleted here, for the telemetry.
@(private)
texture_delete :: proc(id: ^u32) {
	if id^ != 0 {
		telemetry_texture_free(id^)
		gl.DeleteTextures(1, id)
		id^ = 0
	}
}
