// Draw counters and GPU memory peaks, recorded only in debug builds
// (`when ODIN_DEBUG`); elsewhere the recording procs are empty. Main thread
// only.
package render

@(require) import "base:runtime"

// Counters of one frame.
Frame_Stats :: struct {
	// All GL draw calls, those for text included.
	draw_calls:      int,
	text_draw_calls: int,
	glyph_quads:     int,
	// Times the scissor box was changed or turned off.
	clip_changes:    int,
}

Gpu_Image :: struct {
	width, height: int,
	bytes:         int,
}

// Live GL images (textures or renderbuffers) by id, with the peak memory and
// count and the largest and smallest images by bytes.
Gpu_Image_Stats :: struct {
	live:          map[u32]Gpu_Image,
	current_bytes: int,
	peak_bytes:    int,
	peak_count:    int,
	largest:       Gpu_Image,
	// Zero sized images do not count.
	smallest:      Gpu_Image,
}

// Records creation of image `id` or a new specification of its storage.
// `bytes_per_pixel` includes the samples of multisampled storage.
gpu_image_stats_alloc :: proc(
	s: ^Gpu_Image_Stats,
	id: u32,
	width, height, bytes_per_pixel: int,
) {
	assert(width >= 0 && height >= 0 && bytes_per_pixel > 0)
	gpu_image_stats_free(s, id)
	image := Gpu_Image{width, height, width * height * bytes_per_pixel}
	s.live[id] = image
	s.current_bytes += image.bytes
	s.peak_bytes = max(s.peak_bytes, s.current_bytes)
	s.peak_count = max(s.peak_count, len(s.live))
	if image.bytes > s.largest.bytes {
		s.largest = image
	}
	if image.bytes > 0 &&
	   (s.smallest.bytes == 0 || image.bytes < s.smallest.bytes) {
		s.smallest = image
	}
}

// Records deletion of image `id`; unknown ids are ignored.
gpu_image_stats_free :: proc(s: ^Gpu_Image_Stats, id: u32) {
	if image, ok := s.live[id]; ok {
		s.current_bytes -= image.bytes
		delete_key(&s.live, id)
	}
}

when ODIN_DEBUG {
	// Since the last `telemetry_end_frame`.
	frame_stats: Frame_Stats
	texture_stats: Gpu_Image_Stats
	renderbuffer_stats: Gpu_Image_Stats

	// The global maps live outside the program's allocator and are released
	// when empty, so that they never show up as leaks.
	@(private = "file")
	record_alloc :: proc(s: ^Gpu_Image_Stats, id: u32, w, h, bpp: int) {
		context.allocator = runtime.default_allocator()
		gpu_image_stats_alloc(s, id, w, h, bpp)
	}

	@(private = "file")
	record_free :: proc(s: ^Gpu_Image_Stats, id: u32) {
		gpu_image_stats_free(s, id)
		if len(s.live) == 0 {
			delete(s.live)
			s.live = nil
		}
	}
}

telemetry_draw :: proc() {
	when ODIN_DEBUG {
		frame_stats.draw_calls += 1
	}
}

// One draw call of `glyph_quads` glyphs.
telemetry_text_draw :: proc(glyph_quads: int) {
	when ODIN_DEBUG {
		frame_stats.draw_calls += 1
		frame_stats.text_draw_calls += 1
		frame_stats.glyph_quads += glyph_quads
	}
}

telemetry_clip_change :: proc() {
	when ODIN_DEBUG {
		frame_stats.clip_changes += 1
	}
}

// Returns the counters of the frame and resets them.
telemetry_end_frame :: proc() -> (stats: Frame_Stats) {
	when ODIN_DEBUG {
		stats = frame_stats
		frame_stats = {}
	}
	return
}

telemetry_texture_alloc :: proc(id: u32, width, height, bpp: int) {
	when ODIN_DEBUG {
		record_alloc(&texture_stats, id, width, height, bpp)
	}
}

telemetry_texture_free :: proc(id: u32) {
	when ODIN_DEBUG {
		record_free(&texture_stats, id)
	}
}

telemetry_renderbuffer_alloc :: proc(id: u32, width, height, bpp: int) {
	when ODIN_DEBUG {
		record_alloc(&renderbuffer_stats, id, width, height, bpp)
	}
}

telemetry_renderbuffer_free :: proc(id: u32) {
	when ODIN_DEBUG {
		record_free(&renderbuffer_stats, id)
	}
}
