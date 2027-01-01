// Glyph quads of a laid out string. SDL_ttf has no public call for them, so
// this reads the private data of its text objects; no other file does.
package render

import sdl "vendor:sdl3"
import "vendor:sdl3/ttf"

// One glyph of a layout: the `src` region of the image of `glyph` of `font`,
// drawn at `dst`, pixels relative to the top left of the text.
Ttf_Quad :: struct {
	font:     ^ttf.Font,
	glyph:    u32,
	src, dst: sdl.Rect,
}

Ttf_Layout :: struct {
	text:          ^ttf.Text,
	// Text area in pixels.
	width, height: int,
	// Number of glyph quads.
	count:         int,
	ascent:        i32,
}

// A text engine which only lays out. SDL_ttf wants to have its data set.
@(private = "file")
engine_sentinel: u8

@(private = "file")
layout_engine := ttf.TextEngine {
	version = size_of(ttf.TextEngine),
	CreateText = proc "c" (userdata: rawptr, text: ^ttf.Text) -> bool {
		text.internal.engine_text = &engine_sentinel
		return true
	},
	DestroyText = proc "c" (userdata: rawptr, text: ^ttf.Text) {},
}

// Lays out a non-empty `str`. Read the quads with `ttf_layout_next`, then
// free with `ttf_layout_destroy`.
ttf_layout_create :: proc(
	font: ^ttf.Font,
	str: string,
) -> (
	layout: Ttf_Layout,
	ok: bool,
) {
	// a zero length would mean a zero terminated string to SDL_ttf
	if font == nil || len(str) == 0 {
		return
	}
	text := ttf.CreateText(&layout_engine, font, raw_data(str), len(str))
	if text == nil {
		return
	}
	w, h: i32
	if text.internal.needs_layout_update && !ttf.GetTextSize(text, &w, &h) {
		ttf.DestroyText(text)
		return
	}
	layout = {
		text   = text,
		width  = int(text.internal.w),
		height = int(text.internal.h),
		ascent = ttf.GetFontAscent(font),
	}
	index := 0
	for _ in ttf_layout_next(layout, &index) {
		layout.count += 1
	}
	return layout, true
}

// The next glyph quad at or after operation `index^`, which starts at 0.
ttf_layout_next :: proc(
	layout: Ttf_Layout,
	index: ^int,
) -> (
	quad: Ttf_Quad,
	ok: bool,
) {
	data := layout.text.internal
	for index^ < int(data.num_ops) {
		op := &data.ops[index^]
		index^ += 1
		if op.cmd != .COPY || op.copy.glyph_font == nil {
			continue
		}
		c := &op.copy
		quad = {c.glyph_font, c.glyph_index, c.src, c.dst}
		// SDL_ttf puts each glyph at the ascent of its own font
		quad.dst.y += layout.ascent - ttf.GetFontAscent(c.glyph_font)
		return quad, true
	}
	return
}

ttf_layout_destroy :: proc(layout: ^Ttf_Layout) {
	if layout.text != nil {
		ttf.DestroyText(layout.text)
		layout^ = {}
	}
}
