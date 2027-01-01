package main

// The synthetic video of the video page: I420 colour bars, a white box moving
// with the pts and a frame number strip, from a fixed pool of buffers.

import "base:runtime"
import "core:sync"
import "core:time"

import "../../yoguilib/video"

VIDEO_POOL_SIZE :: 8
STRIP_HEIGHT :: 32
STRIP_BITS :: 16

Synthetic_Format :: struct {
	width, height: int,
	fps:           int,
	duration_us:   i64,
}

synthetic_format_default :: proc() -> Synthetic_Format {
	return {1280, 720, 25, 60_000_000}
}

Bar_Rect :: struct {
	x, y, w, h: int,
}

Pool_Slot :: struct {
	owner:   ^Synthetic_Source,
	data:    []u8,
	// Guarded by `owner.mutex`.
	free:    bool,
	// The box drawn into `data`.
	box:     Bar_Rect,
	has_box: bool,
}

// Must not be moved, and outlives the frames it fills.
Synthetic_Source :: struct {
	format:      Synthetic_Format,
	mutex:       sync.Mutex,
	cond:        sync.Cond,
	pool:        [VIDEO_POOL_SIZE]Pool_Slot,
	// Of the worker.
	frame_index: i64,
	allocator:   runtime.Allocator,
}

@(private = "file")
Yuv :: [3]u8

@(private = "file", rodata)
BARS := [7]Yuv {
	{180, 128, 128},
	{168, 44, 136},
	{145, 147, 44},
	{133, 63, 52},
	{63, 193, 204},
	{51, 109, 212},
	{28, 212, 120},
}

@(private = "file")
WHITE :: Yuv{235, 128, 128}
@(private = "file")
BLACK :: Yuv{16, 128, 128}

synthetic_source_init :: proc(
	s: ^Synthetic_Source,
	format: Synthetic_Format,
	allocator := context.allocator,
	loc := #caller_location,
) {
	s^ = {
		format    = format,
		allocator = allocator,
	}
	for &slot in s.pool {
		slot.owner = s
		slot.data = make([]u8, frame_bytes(format), allocator, loc)
		slot.free = true
		fill_bars(s, slot.data, {0, 0, format.width, format.height})
	}
}

// After the producer stopped and every frame was released.
synthetic_source_destroy :: proc(s: ^Synthetic_Source) {
	for slot in s.pool {
		delete(slot.data, s.allocator)
	}
	s^ = {}
}

synthetic_source_frame_source :: proc(
	s: ^Synthetic_Source,
) -> video.Frame_Source {
	return {
		data = s,
		seek = proc(data: rawptr, pts_us: i64) {
			s := (^Synthetic_Source)(data)
			s.frame_index = video.frame_from_pts(pts_us, s.format.fps)
		},
		next = proc(data: rawptr, f: ^video.Frame) -> video.Decode_Status {
			s := (^Synthetic_Source)(data)
			pts := video.pts_from_frame(s.frame_index, s.format.fps)
			if pts >= s.format.duration_us {
				return .End_Of_Stream
			}
			index, ok := synthetic_acquire(s, 20 * time.Millisecond)
			if !ok {
				return .Again
			}
			f^ = synthetic_fill_frame(s, index, s.frame_index)
			s.frame_index += 1
			return .Frame
		},
	}
}

synthetic_free_count :: proc(s: ^Synthetic_Source) -> (n: int) {
	sync.guard(&s.mutex)
	for slot in s.pool {
		n += int(slot.free)
	}
	return
}

// Takes a free pool buffer, waiting up to `timeout`.
synthetic_acquire :: proc(
	s: ^Synthetic_Source,
	timeout: time.Duration,
) -> (
	index: int,
	ok: bool,
) {
	sync.guard(&s.mutex)
	for attempt in 0 ..< 2 {
		for &slot, i in s.pool {
			if slot.free {
				slot.free = false
				return i, true
			}
		}
		if attempt == 0 {
			sync.cond_wait_with_timeout(&s.cond, &s.mutex, timeout)
		}
	}
	return
}

// Draws frame `index` into buffer `slot_index` and wraps it. The producer
// sets the generation.
synthetic_fill_frame :: proc(
	s: ^Synthetic_Source,
	slot_index: int,
	index: i64,
) -> video.Frame {
	slot := &s.pool[slot_index]
	fmt := s.format
	pts := video.pts_from_frame(index, fmt.fps)
	if slot.has_box {
		fill_bars(s, slot.data, slot.box)
	}
	slot.box = box_rect(fmt, pts, index)
	slot.has_box = true
	fill_rect(fmt, slot.data, slot.box, WHITE)
	draw_frame_strip(fmt, slot.data, index)

	luma := luma_bytes(fmt)
	base := raw_data(slot.data)
	f := video.Frame {
		storage     = .Cpu,
		format      = .I420,
		width       = fmt.width,
		height      = fmt.height,
		yuv_matrix  = .Bt709,
		range       = .Limited,
		pts_us      = pts,
		release     = release_slot,
		release_ctx = slot,
	}
	f.planes[0] = {base, fmt.width}
	f.planes[1] = {base[luma:], fmt.width / 2}
	f.planes[2] = {base[luma + chroma_bytes(fmt):], fmt.width / 2}
	return f
}

// The `release` of the frames: returns the buffer to the pool.
@(private = "file")
release_slot :: proc(ctx: rawptr) {
	slot := (^Pool_Slot)(ctx)
	s := slot.owner
	sync.guard(&s.mutex)
	slot.free = true
	sync.cond_broadcast(&s.cond)
}

@(private = "file")
luma_bytes :: proc(f: Synthetic_Format) -> int {
	return f.width * f.height
}

@(private = "file")
chroma_bytes :: proc(f: Synthetic_Format) -> int {
	return (f.width / 2) * (f.height / 2)
}

@(private = "file")
frame_bytes :: proc(f: Synthetic_Format) -> int {
	return luma_bytes(f) + 2 * chroma_bytes(f)
}

// x follows the pts over the duration, y bounces with `index % 50`.
@(private = "file")
box_rect :: proc(f: Synthetic_Format, pts, index: i64) -> Bar_Rect {
	box := (f.height / 6) &~ 1
	travel_x := i64(f.width - box)
	travel_y := i64(f.height - STRIP_HEIGHT - box)
	x := int(min(pts, f.duration_us) * travel_x / f.duration_us)
	y := int((index % 50) * travel_y / 49)
	return {x &~ 1, y &~ 1, box, box}
}

// 16 blocks across the bottom, most significant first: white is 1.
@(private = "file")
draw_frame_strip :: proc(f: Synthetic_Format, data: []u8, index: i64) {
	block := (f.width / STRIP_BITS) &~ 1
	for bit in 0 ..< STRIP_BITS {
		on := (index >> uint(STRIP_BITS - 1 - bit)) & 1 != 0
		r := Bar_Rect {
			bit * block,
			f.height - STRIP_HEIGHT,
			block,
			STRIP_HEIGHT,
		}
		fill_rect(f, data, r, WHITE if on else BLACK)
	}
}

// Repaints the colour bars inside `r`.
@(private = "file")
fill_bars :: proc(s: ^Synthetic_Source, data: []u8, r: Bar_Rect) {
	f := s.format
	bar_at :: proc(x, width: int) -> Yuv {
		return BARS[min(x * len(BARS) / width, len(BARS) - 1)]
	}
	for x in r.x ..< r.x + r.w {
		c := bar_at(x, f.width)
		for y in r.y ..< r.y + r.h {
			data[y * f.width + x] = c.x
		}
	}
	cw := f.width / 2
	luma, chroma := luma_bytes(f), chroma_bytes(f)
	for cx in r.x / 2 ..< (r.x + r.w) / 2 {
		c := bar_at(cx * 2, f.width)
		for cy in r.y / 2 ..< (r.y + r.h) / 2 {
			at := cy * cw + cx
			data[luma + at] = c.y
			data[luma + chroma + at] = c.z
		}
	}
}

// Fills `r`, of even coordinates, with a solid colour.
@(private = "file")
fill_rect :: proc(f: Synthetic_Format, data: []u8, r: Bar_Rect, c: Yuv) {
	fill :: proc(bytes: []u8, value: u8) {
		for &b in bytes {
			b = value
		}
	}
	for y in r.y ..< r.y + r.h {
		row := y * f.width
		fill(data[row + r.x:row + r.x + r.w], c.x)
	}
	cw := f.width / 2
	luma, chroma := luma_bytes(f), chroma_bytes(f)
	for cy in r.y / 2 ..< (r.y + r.h) / 2 {
		u := luma + cy * cw + r.x / 2
		fill(data[u:u + r.w / 2], c.y)
		fill(data[u + chroma:u + chroma + r.w / 2], c.z)
	}
}
