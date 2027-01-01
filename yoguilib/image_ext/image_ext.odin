// Optional image loading in every format SDL3_image supports (JPEG, WebP,
// ...). Only programs importing this package link SDL3_image; PNG and BMP
// need just `render.image_load_file`.
package image_ext

import "core:strings"
import sdl "vendor:sdl3"
import img "vendor:sdl3/image"

import "../render"

// Loads an image file. On failure logs the reason and returns false.
load_file :: proc(
	path: string,
	allocator := context.allocator,
	loc := #caller_location,
) -> (
	image: render.Image,
	ok: bool,
) {
	cpath := strings.clone_to_cstring(path, context.temp_allocator)
	return from_surface(img.Load(cpath), allocator, loc)
}

// Decodes an image from encoded bytes in memory; `data` is not retained.
// On failure logs the reason and returns false.
load_memory :: proc(
	data: []u8,
	allocator := context.allocator,
	loc := #caller_location,
) -> (
	image: render.Image,
	ok: bool,
) {
	if len(data) == 0 {
		sdl.Log("yoguilib: cannot decode an empty image")
		return
	}
	stream := sdl.IOFromConstMem(raw_data(data), len(data))
	if stream == nil {
		sdl.Log("yoguilib: cannot decode an image: %s", sdl.GetError())
		return
	}
	return from_surface(img.Load_IO(stream, true), allocator, loc)
}

// Takes over `surface` (nil if loading failed).
@(private = "file")
from_surface :: proc(
	surface: ^sdl.Surface,
	allocator := context.allocator,
	loc := #caller_location,
) -> (
	image: render.Image,
	ok: bool,
) {
	if surface == nil {
		sdl.Log("yoguilib: cannot load an image: %s", sdl.GetError())
		return
	}
	defer sdl.DestroySurface(surface)
	return render.image_from_surface(surface, allocator, loc)
}
