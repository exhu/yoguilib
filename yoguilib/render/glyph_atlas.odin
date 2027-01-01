// Glyph images rasterized on demand into one growing RGBA8 texture, packed
// with a shelf packer.
//
// A slot holds the whole glyph image (white, coverage in alpha), so a layout
// quad samples `(slot.x + src.x, slot.y + src.y, src.w, src.h)`. Slots are
// valid only for the generation they were returned in: when the atlas grows
// or is cleared every slot is dropped and `generation` is bumped.
package render

import "base:runtime"
import gl "vendor:OpenGL"
import sdl "vendor:sdl3"
import "vendor:sdl3/ttf"

// Identifies one rasterized glyph image.
Glyph_Key :: struct {
	font_id: u64,
	size:    f32,
	outline: i32,
	glyph:   u32,
	// No padding: the key is hashed as bytes.
	unused:  u32,
}

// Pixel rect of a glyph image in the atlas; `w == 0` means empty.
Glyph_Slot :: struct {
	x, y, w, h: i16,
}

// Shelf packer; every rect keeps a 1 px gutter on all sides.
Shelf_Packer :: struct {
	size:     int,
	cursor_x: int,
	shelf_y:  int,
	shelf_h:  int,
}

// Empties the packer and sets the page to `size` x `size` pixels.
shelf_packer_reset :: proc(p: ^Shelf_Packer, size: int) {
	p^ = {
		size = size,
	}
}

// Packs `w` x `h`; false if the page is full.
shelf_packer_pack :: proc(
	p: ^Shelf_Packer,
	w, h: int,
) -> (
	slot: Glyph_Slot,
	ok: bool,
) {
	pw, ph := w + 2, h + 2
	if pw > p.size {
		return
	}
	wrap := p.cursor_x + pw > p.size
	x := 0 if wrap else p.cursor_x
	y := p.shelf_y + p.shelf_h if wrap else p.shelf_y
	if y + ph > p.size {
		return
	}
	p.shelf_h = ph if wrap else max(ph, p.shelf_h)
	p.shelf_y = y
	p.cursor_x = x + pw
	return {i16(x + 1), i16(y + 1), i16(w), i16(h)}, true
}

Glyph_Atlas :: struct {
	slots:        map[Glyph_Key]Glyph_Slot,
	packer:       Shelf_Packer,
	// 0 until the first glyph with an image.
	texture:      u32,
	// Width and height in pixels.
	size:         int,
	max_size:     int,
	// Bumped whenever the texture is reallocated or cleared.
	generation:   u64,
	// Called before the texture is deleted or reallocated: queued draws
	// which sample it must be submitted here.
	before_reset: proc(data: rawptr),
	data:         rawptr,
	allocator:    runtime.Allocator,
}

glyph_atlas_init :: proc(
	a: ^Glyph_Atlas,
	initial_size, max_size: int,
	allocator := context.allocator,
	loc := #caller_location,
) {
	assert(initial_size > 0 && max_size >= initial_size, loc = loc)
	assert(max_size <= int(max(i16)), "atlas size must fit in i16", loc)
	a^ = {
		slots     = make(map[Glyph_Key]Glyph_Slot, allocator, loc),
		size      = initial_size,
		max_size  = max_size,
		allocator = allocator,
	}
	shelf_packer_reset(&a.packer, initial_size)
}

// Frees the texture and the slots. Safe on a zeroed atlas.
glyph_atlas_destroy :: proc(a: ^Glyph_Atlas) {
	glyph_atlas_notify(a)
	texture_delete(&a.texture)
	delete(a.slots)
	a.slots = nil
}

// Drops all slots and frees the texture; the atlas stays usable, at the size
// it has grown to.
glyph_atlas_release :: proc(a: ^Glyph_Atlas) {
	glyph_atlas_notify(a)
	texture_delete(&a.texture)
	glyph_atlas_reset(a)
}

// Drops all slots and zeroes the texture.
glyph_atlas_clear :: proc(a: ^Glyph_Atlas) {
	glyph_atlas_notify(a)
	glyph_atlas_reset(a)
}

// The slot of glyph `glyph` of `f`, rasterizing it on a miss. The caller has
// set the outline of the font to `outline`. An empty glyph (space) has an
// empty slot. May grow or clear the atlas, which invalidates earlier slots.
// Returns false if the glyph does not fit.
glyph_atlas_slot :: proc(
	a: ^Glyph_Atlas,
	f: ^Font,
	outline: int,
	glyph: u32,
) -> (
	slot: Glyph_Slot,
	ok: bool,
) {
	key := Glyph_Key {
		font_id = f.id,
		size    = font_scaled_size(f),
		outline = i32(outline),
		glyph   = glyph,
	}
	if hit, found := a.slots[key]; found {
		return hit, true
	}
	return glyph_atlas_rasterize(a, f, key)
}

// Drops the slots of font `font_id`; the space is reclaimed on clear.
glyph_atlas_remove_font :: proc(a: ^Glyph_Atlas, font_id: u64) {
	keys := make([dynamic]Glyph_Key, context.temp_allocator)
	for key in a.slots {
		if key.font_id == font_id {
			append(&keys, key)
		}
	}
	for key in keys {
		delete_key(&a.slots, key)
	}
}

@(private = "file")
glyph_atlas_rasterize :: proc(
	a: ^Glyph_Atlas,
	f: ^Font,
	key: Glyph_Key,
) -> (
	slot: Glyph_Slot,
	ok: bool,
) {
	image := ttf.GetGlyphImageForIndex(f.handle, key.glyph, nil)
	if image == nil {
		// SDL_ttf has no image for blank glyphs (space); store them empty
		a.slots[key] = {}
		return {}, true
	}
	surface := sdl.ConvertSurface(image, .RGBA32)
	sdl.DestroySurface(image)
	if surface == nil {
		return
	}
	defer sdl.DestroySurface(surface)
	w, h := int(surface.w), int(surface.h)
	if w <= 0 || h <= 0 {
		a.slots[key] = {}
		return {}, true
	}
	needed := max(w, h) + 2
	if needed > a.max_size {
		sdl.Log("yoguilib: a glyph exceeds the largest atlas")
		return
	}
	if a.texture == 0 {
		glyph_atlas_allocate(a)
	}
	slot, ok = shelf_packer_pack(&a.packer, w, h)
	if !ok {
		glyph_atlas_make_room(a, needed)
		slot = shelf_packer_pack(&a.packer, w, h) or_return
	}
	gl.BindTexture(gl.TEXTURE_2D, a.texture)
	gl.PixelStorei(gl.UNPACK_ROW_LENGTH, surface.pitch / 4)
	gl.TexSubImage2D(
		gl.TEXTURE_2D,
		0,
		i32(slot.x),
		i32(slot.y),
		i32(w),
		i32(h),
		gl.RGBA,
		gl.UNSIGNED_BYTE,
		surface.pixels,
	)
	gl.PixelStorei(gl.UNPACK_ROW_LENGTH, 0)
	gl.BindTexture(gl.TEXTURE_2D, 0)
	a.slots[key] = slot
	return slot, true
}

// A transparent texture of the current size: the gutters stay clear.
@(private = "file")
glyph_atlas_allocate :: proc(a: ^Glyph_Atlas) {
	zeros := make([]u8, a.size * a.size * 4, a.allocator)
	defer delete(zeros, a.allocator)
	gl.GenTextures(1, &a.texture)
	texture_specify(a.texture, a.size, a.size, 4, raw_data(zeros))
}

// Doubles the size until `needed` fits or the largest, else only clears.
@(private = "file")
glyph_atlas_make_room :: proc(a: ^Glyph_Atlas, needed: int) {
	glyph_atlas_notify(a)
	if a.size < a.max_size {
		for {
			a.size = min(a.size * 2, a.max_size)
			if a.size >= needed || a.size >= a.max_size {
				break
			}
		}
	}
	glyph_atlas_reset(a)
}

@(private = "file")
glyph_atlas_reset :: proc(a: ^Glyph_Atlas) {
	clear(&a.slots)
	shelf_packer_reset(&a.packer, a.size)
	a.generation += 1
	if a.texture != 0 {
		texture_delete(&a.texture)
		glyph_atlas_allocate(a)
	}
}

@(private = "file")
glyph_atlas_notify :: proc(a: ^Glyph_Atlas) {
	if a.texture != 0 && a.before_reset != nil {
		a.before_reset(a.data)
	}
}
