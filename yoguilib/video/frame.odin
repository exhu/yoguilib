// Decoder-agnostic video frame descriptor.
//
// No GL and no decoder types, so a producer thread can fill it. Ownership:
// whoever holds a `Frame` calls `frame_release` on it exactly once (a frame
// queue or a video texture takes over that duty when it accepts the frame).
// The `release` callback must be thread-safe: it can run on the main thread
// while the producer thread keeps decoding.
//
// A frame queue and a producer are used from two threads, so the allocator
// given to them must be safe for that: the default heap allocator and the
// tracking allocator are, arenas are not.
package video

// Pixel layout of a frame.
Pixel_Format :: enum {
	// One interleaved RGBA plane, 4 bytes per pixel.
	Rgba8,
	// Y, U and V planes; chroma subsampled 2x2.
	I420,
	// Y plane plus interleaved UV plane; chroma subsampled 2x2.
	Nv12,
}

// YUV to RGB conversion matrix.
Yuv_Matrix :: enum {
	Bt709,
	Bt601,
	Bt2020,
}

// YUV value range.
Yuv_Range :: enum {
	Limited, // Y in [16, 235], chroma in [16, 240]
	Full, // all components in [0, 255]
}

// Where the frame's pixels live.
Storage :: enum {
	Cpu, // `Frame.planes` point at CPU memory
	Dma_Buf, // `Frame.dma_planes` describe a Linux DMA-BUF (future)
}

// One CPU plane: first byte of the plane and the row pitch in bytes.
Plane :: struct {
	data:  [^]u8,
	pitch: int,
}

// One DMA-BUF plane, declared for future VAAPI/DMA-BUF import (unused).
Dma_Buf_Plane :: struct {
	fd:       i32,
	offset:   u32,
	pitch:    u32,
	modifier: u64,
}

// One decoded frame.
//
// `release` (nil when the frame owns nothing) returns the buffer to the
// producer, for example to its pool; it receives `release_ctx` (may be
// nil). It must be thread-safe and must not call back into the queue that
// holds the frame. Use `frame_release` instead of calling it directly.
Frame :: struct {
	storage:     Storage,
	format:      Pixel_Format,
	// Luma size in pixels.
	width:       int,
	height:      int,
	yuv_matrix:  Yuv_Matrix,
	range:       Yuv_Range,
	// Presentation time in microseconds.
	pts_us:      i64,
	// Queue generation at decode; a queue flush bumps it.
	generation:  u32,
	// Valid when `storage == .Cpu`.
	planes:      [3]Plane,
	// Valid when `storage == .Dma_Buf`, as is `drm_fourcc`.
	dma_planes:  [3]Dma_Buf_Plane,
	drm_fourcc:  u32,
	release:     proc(ctx: rawptr),
	release_ctx: rawptr,
}

// Payload sent when a video stream reaches end of stream.
Eos :: struct {
	generation: u32,
}

// Calls `f.release` if set, then clears `release`, `release_ctx` and the
// plane pointers. Idempotent: a second call does nothing.
frame_release :: proc(f: ^Frame) {
	release := f.release
	ctx := f.release_ctx
	f.release = nil
	f.release_ctx = nil
	for &p in f.planes {
		p.data = nil
	}
	if release != nil {
		release(ctx)
	}
}

// True when the frame still owns or references pixels.
frame_has_pixels :: proc(f: Frame) -> bool {
	return f.release != nil || f.planes[0].data != nil
}

// Number of CPU planes of `format`.
pixel_format_plane_count :: proc(format: Pixel_Format) -> int {
	switch format {
	case .Rgba8:
		return 1
	case .I420:
		return 3
	case .Nv12:
		return 2
	}
	return 0
}

// Size in texels of plane `plane` of a `width` x `height` frame. Chroma
// planes of I420 and NV12 are `(width + 1) / 2` x `(height + 1) / 2`.
pixel_format_plane_size :: proc(
	format: Pixel_Format,
	plane, width, height: int,
) -> (
	plane_width, plane_height: int,
) {
	assert(plane >= 0 && plane < pixel_format_plane_count(format))
	if plane == 0 || format == .Rgba8 {
		return width, height
	}
	return (width + 1) / 2, (height + 1) / 2
}

// Bytes per texel of plane `plane`.
pixel_format_bytes_per_pixel :: proc(format: Pixel_Format, plane: int) -> int {
	assert(plane >= 0 && plane < pixel_format_plane_count(format))
	switch format {
	case .Rgba8:
		return 4
	case .I420:
		return 1
	case .Nv12:
		return 2 if plane == 1 else 1
	}
	return 0
}
