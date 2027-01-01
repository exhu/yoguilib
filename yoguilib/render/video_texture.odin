// GPU plane textures of the latest presented video frame, drawn with
// `renderer_draw_video`, converting YUV to RGB in the fragment shader.
package render

import gl "vendor:OpenGL"

import "../video"

// One texture per plane (RGBA: one RGBA8; I420: three R8; NV12: R8 and RG8).
// Software frames are copied and released right after the upload. The zero
// value is empty; free with `video_texture_destroy` while the GL context is
// current.
Video_Texture :: struct {
	ids:        [3]u32,
	// Luma size of the presented frame.
	width:      int,
	height:     int,
	format:     video.Pixel_Format,
	yuv_matrix: video.Yuv_Matrix,
	range:      video.Yuv_Range,
	pts_us:     i64,
	has_frame:  bool,
}

// Conversion `rgb = mat * (yuv - offset)` of components in [0, 1]; `mat` is
// column-major.
Yuv_Coefficients :: struct {
	mat:    [9]f32,
	offset: [3]f32,
}

// The color uniforms last uploaded.
Yuv_Cache :: struct {
	epoch:        u32,
	yuv_matrix:   video.Yuv_Matrix,
	range:        video.Yuv_Range,
	chroma_scale: [2]f32,
}

// Uploads `f` and takes over its release. `f` must be a CPU frame with
// pixels and a positive size. The textures are reallocated only when the
// format or the size changes.
video_texture_present :: proc(vt: ^Video_Texture, f: ^video.Frame) {
	assert(f.storage == .Cpu, "only cpu frames")
	assert(video.frame_has_pixels(f^), "frame has no pixels")
	assert(f.width > 0 && f.height > 0, "frame size must be positive")
	realloc :=
		!vt.has_frame ||
		f.format != vt.format ||
		f.width != vt.width ||
		f.height != vt.height
	if realloc {
		video_texture_destroy(vt)
	}
	// the planes are packed to bytes, not to words
	gl.PixelStorei(gl.UNPACK_ALIGNMENT, 1)
	for i in 0 ..< video.pixel_format_plane_count(f.format) {
		w, h := video.pixel_format_plane_size(f.format, i, f.width, f.height)
		bpp := video.pixel_format_bytes_per_pixel(f.format, i)
		plane := f.planes[i]
		assert(plane.data != nil, "plane data must not be nil")
		assert(plane.pitch >= w * bpp && plane.pitch % bpp == 0)
		if realloc {
			gl.GenTextures(1, &vt.ids[i])
			texture_specify(vt.ids[i], w, h, bpp, nil)
		}
		_, format := texel_format(bpp)
		gl.BindTexture(gl.TEXTURE_2D, vt.ids[i])
		row_length := plane.pitch / bpp if plane.pitch != w * bpp else 0
		gl.PixelStorei(gl.UNPACK_ROW_LENGTH, i32(row_length))
		gl.TexSubImage2D(
			gl.TEXTURE_2D,
			0,
			0,
			0,
			i32(w),
			i32(h),
			format,
			gl.UNSIGNED_BYTE,
			plane.data,
		)
	}
	gl.BindTexture(gl.TEXTURE_2D, 0)
	gl.PixelStorei(gl.UNPACK_ROW_LENGTH, 0)
	gl.PixelStorei(gl.UNPACK_ALIGNMENT, 4)
	vt.format = f.format
	vt.width = f.width
	vt.height = f.height
	vt.pts_us = f.pts_us
	vt.yuv_matrix = f.yuv_matrix
	vt.range = f.range
	vt.has_frame = true
	video.frame_release(f)
}

// Safe on a zeroed video texture and to call more than once.
video_texture_destroy :: proc(vt: ^Video_Texture) {
	for &id in vt.ids {
		texture_delete(&id)
	}
	vt^ = {}
}

// Limited range maps Y from [16, 235] and chroma from [16, 240]; full range
// only centers chroma at 128.
yuv_coefficients :: proc(
	m: video.Yuv_Matrix,
	range: video.Yuv_Range,
) -> Yuv_Coefficients {
	kr, kb: f32
	switch m {
	case .Bt601:
		kr, kb = 0.299, 0.114
	case .Bt709:
		kr, kb = 0.2126, 0.0722
	case .Bt2020:
		kr, kb = 0.2627, 0.0593
	}
	limited := range == .Limited
	ys: f32 = 255.0 / 219.0 if limited else 1
	cs: f32 = 255.0 / 224.0 if limited else 1
	kg := 1 - kr - kb
	return {
		mat    = {
			// column of Y
			ys,
			ys,
			ys,
			// column of U (Cb)
			0,
			-2 * kb * (1 - kb) / kg * cs,
			2 * (1 - kb) * cs,
			// column of V (Cr)
			2 * (1 - kr) * cs,
			-2 * kr * (1 - kr) / kg * cs,
			0,
		},
		offset = {
			16.0 / 255.0 if limited else 0,
			128.0 / 255.0,
			128.0 / 255.0,
		},
	}
}

// Draws the `src` region (luma pixels, top-left origin) of the presented
// frame stretched to `dest`, multiplied by `tint`. Without a frame it draws
// nothing. `quarter_turns` turns the region clockwise before the stretch; a
// negative width or height of `src` mirrors that source axis, before the
// turn.
renderer_draw_video :: proc(
	r: ^Renderer,
	vt: Video_Texture,
	dest, src: Rect,
	tint := WHITE,
	quarter_turns := 0,
) {
	if !vt.has_frame {
		return
	}
	renderer_flush(r)
	tw, th := f32(vt.width), f32(vt.height)
	uv := Rect{src.x / tw, src.y / th, src.width / tw, src.height / th}

	blend_straight()
	p := renderer_use(r, .Yuv, tint)
	// `uLayout` of the shader follows the order of `Pixel_Format`
	gl.Uniform1i(p.locations[.Layout], i32(vt.format))
	renderer_upload_yuv(r, p, vt)

	planes := video.pixel_format_plane_count(vt.format)
	for i in 0 ..< planes {
		gl.ActiveTexture(gl.TEXTURE0 + u32(i))
		gl.BindTexture(gl.TEXTURE_2D, vt.ids[i])
	}
	vertices := turned_quad_vertices(dest, uv, quarter_turns)
	pipeline_draw(p, gl.TRIANGLES, vertices[:])
	// last unit first, leaving unit 0 active
	for i := planes - 1; i >= 0; i -= 1 {
		gl.ActiveTexture(gl.TEXTURE0 + u32(i))
		gl.BindTexture(gl.TEXTURE_2D, 0)
	}
}

// Uploads matrix, offset and chroma scale unless cached this epoch.
@(private = "file")
renderer_upload_yuv :: proc(r: ^Renderer, p: ^Pipeline, vt: Video_Texture) {
	scale := [2]f32{1, 1}
	if vt.format != .Rgba8 {
		cw, ch := video.pixel_format_plane_size(
			vt.format,
			1,
			vt.width,
			vt.height,
		)
		scale = {f32(vt.width) * 0.5 / f32(cw), f32(vt.height) * 0.5 / f32(ch)}
	}
	key := Yuv_Cache {
		program_tracker_epoch(&r.programs),
		vt.yuv_matrix,
		vt.range,
		scale,
	}
	if key == r.yuv_cache {
		return
	}
	c := yuv_coefficients(vt.yuv_matrix, vt.range)
	gl.UniformMatrix3fv(p.locations[.Yuv_To_Rgb], 1, false, &c.mat[0])
	gl.Uniform3f(p.locations[.Offset], c.offset.x, c.offset.y, c.offset.z)
	gl.Uniform2f(p.locations[.Chroma_Scale], scale.x, scale.y)
	r.yuv_cache = key
}
