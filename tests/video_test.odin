package tests

import "core:testing"

import "../yoguilib/render"
import "../yoguilib/video"

@(test)
test_frame_release_once :: proc(t: ^testing.T) {
	calls := 0
	pixels := [4]u8{1, 2, 3, 4}
	f: video.Frame
	f.planes[0] = {raw_data(pixels[:]), 4}
	f.release = proc(ctx: rawptr) {
		(^int)(ctx)^ += 1
	}
	f.release_ctx = &calls
	testing.expect(t, video.frame_has_pixels(f))
	video.frame_release(&f)
	video.frame_release(&f)
	testing.expect_value(t, calls, 1)
	testing.expect(t, f.release == nil)
	testing.expect(t, f.release_ctx == nil)
	testing.expect(t, f.planes[0].data == nil)
	testing.expect(t, !video.frame_has_pixels(f))
	// the zero value means BT.709 limited range
	testing.expect_value(t, f.yuv_matrix, video.Yuv_Matrix.Bt709)
	testing.expect_value(t, f.range, video.Yuv_Range.Limited)
}

@(test)
test_plane_sizes :: proc(t: ^testing.T) {
	size :: proc(f: video.Pixel_Format, plane, w, h: int) -> [2]int {
		pw, ph := video.pixel_format_plane_size(f, plane, w, h)
		return {pw, ph}
	}
	// chroma rounds up for odd sizes
	testing.expect_value(t, size(.I420, 0, 5, 3), [2]int{5, 3})
	testing.expect_value(t, size(.I420, 1, 5, 3), [2]int{3, 2})
	testing.expect_value(t, size(.I420, 2, 5, 3), [2]int{3, 2})
	testing.expect_value(t, size(.Nv12, 1, 7, 1), [2]int{4, 1})
	testing.expect_value(t, size(.Rgba8, 0, 7, 9), [2]int{7, 9})
	count :: video.pixel_format_plane_count
	testing.expect_value(t, count(.Rgba8), 1)
	testing.expect_value(t, count(.I420), 3)
	testing.expect_value(t, count(.Nv12), 2)
	bpp :: video.pixel_format_bytes_per_pixel
	testing.expect_value(t, bpp(.Rgba8, 0), 4)
	testing.expect_value(t, bpp(.Nv12, 0), 1)
	testing.expect_value(t, bpp(.Nv12, 1), 2)
	testing.expect_value(t, bpp(.I420, 2), 1)
}

// `c` applied to 8-bit y, u, v, as 0..255 floats (unclamped).
@(private = "file")
apply_yuv :: proc(c: render.Yuv_Coefficients, y, u, v: f32) -> [3]f32 {
	d := [3]f32{y, u, v} / 255 - c.offset
	rgb: [3]f32
	for row in 0 ..< 3 {
		m := [3]f32{c.mat[row], c.mat[3 + row], c.mat[6 + row]} * d
		rgb[row] = 255 * (m.x + m.y + m.z)
	}
	return rgb
}

@(private = "file")
near_rgb :: proc(rgb, want: [3]f32, tol: f32) -> bool {
	d := rgb - want
	return abs(d.x) <= tol && abs(d.y) <= tol && abs(d.z) <= tol
}

@(test)
test_yuv_coefficients :: proc(t: ^testing.T) {
	coefficients :: render.yuv_coefficients
	lim709 := coefficients(.Bt709, .Limited)
	testing.expect(t, near_rgb(apply_yuv(lim709, 235, 128, 128), 255, 0.5))
	testing.expect(t, near_rgb(apply_yuv(lim709, 16, 128, 128), 0, 0.5))
	// 100% and 75% red
	red := apply_yuv(lim709, 63, 102, 240)
	testing.expect(t, near_rgb(red, {255, 0, 0}, 2))
	red = apply_yuv(lim709, 51, 109, 212)
	testing.expect(t, near_rgb(red, {191, 0, 0}, 2))

	full601 := coefficients(.Bt601, .Full)
	testing.expect(t, near_rgb(apply_yuv(full601, 255, 128, 128), 255, 0.5))
	testing.expect(t, near_rgb(apply_yuv(full601, 0, 128, 128), 0, 0.5))
	red = apply_yuv(full601, 76, 85, 255)
	testing.expect(t, near_rgb(red, {255, 0, 0}, 2))
	green := apply_yuv(full601, 150, 44, 21)
	testing.expect(t, near_rgb(green, {0, 255, 0}, 2))
	testing.expect_value(t, full601.offset[0], 0)

	lim2020 := coefficients(.Bt2020, .Limited)
	testing.expect(t, near_rgb(apply_yuv(lim2020, 235, 128, 128), 255, 0.5))
	// column-major: the Y column is uniform, U has no red, V no blue
	m := lim2020.mat
	testing.expect(t, m[0] == m[1] && m[1] == m[2])
	testing.expect_value(t, m[3], 0)
	testing.expect_value(t, m[8], 0)
}
