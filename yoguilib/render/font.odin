// TTF fonts (SDL_ttf) with a logical point size and a raster scale.
//
// A `^Font` is freed only by `font_destroy`. Every live font has a unique
// `id`, the key of the text run cache. Main thread only.
package render

import "base:runtime"
import "core:strings"
import "core:sync"
import "core:unicode/utf8"
import sdl "vendor:sdl3"
import "vendor:sdl3/ttf"

DEFAULT_FONT_PT_SIZE :: 11

// A font file and the face in it (0 unless it is a collection, `.ttc`).
Font_File :: struct {
	path:       string,
	face_index: int,
}

// Where fonts for missing characters come from. `find` returns a font that
// has `codepoint`, or false if there is none; the path need only stay valid
// until the next call. It is called while text is measured or drawn. The
// zero value finds nothing.
Font_Finder :: struct {
	find: proc(data: rawptr, codepoint: rune) -> (Font_File, bool),
	data: rawptr,
}

Font :: struct {
	handle:    ^ttf.Font,
	id:        u64,
	// Logical points.
	size:      f32,
	// Raster pixels per logical point: display times units scaling.
	scale:     f32,
	finder:    Font_Finder,
	// Non-ASCII characters `font_ensure_coverage` has seen.
	checked:   map[rune]struct {},
	// Owned; in the order of `Run_Glyph.font_slot`.
	fallbacks: [dynamic]^Font,
	// Paths of fallback fonts which did not open or are not scalable.
	unusable:  [dynamic]string,
	allocator: runtime.Allocator,
}

@(private = "file")
MAX_FALLBACKS :: 32

@(private = "file")
last_font_id: u64

@(private = "file")
font_sanitize_scale :: proc(scale: f32) -> f32 {
	return scale if is_finite(scale) && scale > 0 else 1
}

// Loads a face of TTF data in memory at `size` logical points. The data is
// not copied: it must stay alive until `font_destroy`. Returns nil and logs
// the reason on failure.
font_open_memory :: proc(
	data: []u8,
	size: f32,
	scale: f32 = 1,
	face_index := 0,
	allocator := context.allocator,
	loc := #caller_location,
) -> ^Font {
	assert(len(data) > 0, "font data must not be empty", loc)
	return font_open(data, "", size, scale, face_index, allocator, loc)
}

// `font_open_memory` of a font file.
font_open_file :: proc(
	path: string,
	size: f32,
	scale: f32 = 1,
	face_index := 0,
	allocator := context.allocator,
	loc := #caller_location,
) -> ^Font {
	assert(len(path) > 0, "font path must not be empty", loc)
	return font_open(nil, path, size, scale, face_index, allocator, loc)
}

// Each open font holds one reference to SDL_ttf.
@(private = "file")
font_open :: proc(
	data: []u8,
	path: string,
	size, scale: f32,
	face_index: int,
	allocator: runtime.Allocator,
	loc: runtime.Source_Code_Location,
) -> ^Font {
	assert(is_finite(size) && size > 0, "font size must be positive", loc)
	effective := font_sanitize_scale(scale)
	if face_index < 0 || !ttf.Init() {
		sdl.Log("yoguilib: cannot load font: %s", sdl.GetError())
		return nil
	}
	handle := font_open_handle(data, path, size * effective, face_index)
	if handle == nil {
		sdl.Log("yoguilib: cannot load font: %s", sdl.GetError())
		ttf.Quit()
		return nil
	}
	f := new(Font, allocator, loc)
	f^ = {
		handle    = handle,
		id        = sync.atomic_add(&last_font_id, 1) + 1,
		size      = size,
		scale     = effective,
		checked   = make(map[rune]struct {}, allocator, loc),
		fallbacks = make([dynamic]^Font, allocator, loc),
		unusable  = make([dynamic]string, allocator, loc),
		allocator = allocator,
	}
	return f
}

@(private = "file")
font_open_handle :: proc(
	data: []u8,
	path: string,
	pixel_size: f32,
	face_index: int,
) -> ^ttf.Font {
	props := sdl.CreateProperties()
	if props == 0 {
		return nil
	}
	defer sdl.DestroyProperties(props)
	sdl.SetNumberProperty(
		props,
		ttf.PROP_FONT_CREATE_FACE_NUMBER,
		i64(face_index),
	)
	sdl.SetFloatProperty(props, ttf.PROP_FONT_CREATE_SIZE_FLOAT, pixel_size)
	if data != nil {
		stream := sdl.IOFromConstMem(raw_data(data), len(data))
		if stream == nil {
			return nil
		}
		sdl.SetPointerProperty(
			props,
			ttf.PROP_FONT_CREATE_IOSTREAM_POINTER,
			stream,
		)
		sdl.SetBooleanProperty(
			props,
			ttf.PROP_FONT_CREATE_IOSTREAM_AUTOCLOSE_BOOLEAN,
			true,
		)
	} else {
		runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()
		cpath := strings.clone_to_cstring(path, context.temp_allocator)
		sdl.SetStringProperty(
			props,
			ttf.PROP_FONT_CREATE_FILENAME_STRING,
			cpath,
		)
	}
	return ttf.OpenFontWithProperties(props)
}

// Closes the font and its fallbacks. Safe on nil.
font_destroy :: proc(f: ^Font) {
	if f == nil {
		return
	}
	// the font first: it refers to its fallbacks
	ttf.CloseFont(f.handle)
	for fallback in f.fallbacks {
		font_destroy(fallback)
	}
	for path in f.unusable {
		delete(path, f.allocator)
	}
	delete(f.unusable)
	delete(f.fallbacks)
	delete(f.checked)
	free(f, f.allocator)
	ttf.Quit()
}

// The size the font is rasterized at.
font_scaled_size :: proc(f: ^Font) -> f32 {
	return f.size * f.scale
}

// Total height in raster pixels.
font_height :: proc(f: ^Font) -> int {
	return int(ttf.GetFontHeight(f.handle))
}

// Height above the baseline in raster pixels.
font_ascent :: proc(f: ^Font) -> int {
	return int(ttf.GetFontAscent(f.handle))
}

// Depth below the baseline in raster pixels (not positive).
font_descent :: proc(f: ^Font) -> int {
	return int(ttf.GetFontDescent(f.handle))
}

// Recommended line spacing in raster pixels.
font_line_skip :: proc(f: ^Font) -> int {
	return int(ttf.GetFontLineSkip(f.handle))
}

// Size of `text` in raster pixels. May add fallback fonts for characters
// that the font lacks.
font_measure :: proc(f: ^Font, text: string) -> Point {
	if len(text) == 0 {
		return {}
	}
	font_ensure_coverage(f, text)
	w, h: i32
	if !ttf.GetStringSize(f.handle, raw_data(text), len(text), &w, &h) {
		return {}
	}
	return {f32(w), f32(h)}
}

// Sets where fonts for missing characters come from. Set it before any text
// is measured or drawn: characters already found missing can stay missing.
font_set_finder :: proc(f: ^Font, finder: Font_Finder) {
	f.finder = finder
	clear(&f.checked)
}

// Adds fallback fonts for the characters of `text` that the font lacks. Must
// run before `text` is measured or laid out with the font, since SDL_ttf
// remembers a missing glyph.
font_ensure_coverage :: proc(f: ^Font, text: string) {
	if f.finder.find == nil {
		return
	}
	for i := 0; i < len(text); {
		if text[i] < utf8.RUNE_SELF {
			i += 1
			continue
		}
		c, width := utf8.decode_rune_in_string(text[i:])
		i += width
		if c not_in f.checked {
			f.checked[c] = {}
			if font_needs_glyph(c) && !ttf.FontHasGlyph(f.handle, u32(c)) {
				font_add_fallback(f, c)
			}
		}
	}
}

// False for characters that are invisible or have no standard glyph.
@(private = "file")
font_needs_glyph :: proc(c: rune) -> bool {
	switch c {
	case 0 ..< 0xA0,
	     0x200B ..= 0x200F, // zero width, joiners, marks
	     0x2028 ..= 0x202E, // separators, embeddings
	     0x2060 ..= 0x206F, // invisible operators, isolates
	     0xE000 ..= 0xF8FF, // private use
	     0xFE00 ..= 0xFE0F, // variation selectors
	     0xFEFF:
		return false
	}
	// tags, more selectors, private use planes
	return c < 0xE0000
}

// Opens the font the finder names for `c` and adds it as a fallback.
@(private = "file")
font_add_fallback :: proc(f: ^Font, c: rune) {
	if len(f.fallbacks) >= MAX_FALLBACKS {
		return
	}
	file, found := f.finder.find(f.finder.data, c)
	if !found || len(file.path) == 0 {
		return
	}
	for path in f.unusable {
		if path == file.path {
			return
		}
	}
	fallback := font_open_file(
		file.path,
		f.size,
		f.scale,
		file.face_index,
		f.allocator,
	)
	if fallback == nil || !ttf.FontIsScalable(fallback.handle) {
		sdl.Log("yoguilib: fallback font not used")
		font_destroy(fallback)
		append(&f.unusable, strings.clone(file.path, f.allocator))
		return
	}
	if !ttf.FontHasGlyph(fallback.handle, u32(c)) ||
	   !ttf.AddFallbackFont(f.handle, fallback.handle) {
		font_destroy(fallback)
		return
	}
	append(&f.fallbacks, fallback)
}

// Sets the outline width in pixels, on the fallbacks too.
font_set_outline :: proc(f: ^Font, outline: int) -> bool {
	// fallbacks first: changing the font drops its remembered glyphs
	for fallback in f.fallbacks {
		if !ttf.SetFontOutline(fallback.handle, i32(outline)) {
			return false
		}
	}
	return ttf.SetFontOutline(f.handle, i32(outline))
}

// Rasterizes at a new scale (1 if not finite and positive). On failure logs
// the reason and keeps the previous one.
font_set_scale :: proc(f: ^Font, scale: f32) {
	effective := font_sanitize_scale(scale)
	// fallbacks first: changing the font drops its remembered glyphs
	for fallback in f.fallbacks {
		font_set_scale(fallback, effective)
	}
	if !ttf.SetFontSize(f.handle, f.size * effective) {
		sdl.Log("yoguilib: cannot resize font: %s", sdl.GetError())
		for fallback in f.fallbacks {
			font_set_scale(fallback, f.scale)
		}
		return
	}
	f.scale = effective
}
