// GPU copies of images, drawn with `renderer_draw_image`.
package render

import gl "vendor:OpenGL"

// An RGBA8 texture with linear filtering and clamp-to-edge wrapping. The
// zero value is empty. An owned one is freed with `texture_destroy` while
// the GL context is current.
//
// A borrowed one (the color of a render target) belongs to its owner, which
// may delete or replace it; it must not be updated or destroyed. Uploads are
// straight alpha and top-down; a borrowed texture may be premultiplied and
// bottom-up (GL row order).
Texture :: struct {
	id:            u32,
	width:         int,
	height:        int,
	premultiplied: bool,
	bottom_up:     bool,
	borrowed:      bool,
}

// Uploads the pixels of a non-empty image, creating the GL texture if needed;
// the size may change.
texture_update :: proc(t: ^Texture, image: Image) {
	assert(!t.borrowed, "update of a borrowed texture")
	assert(!image_is_empty(image), "image must not be empty")
	if t.id == 0 {
		gl.GenTextures(1, &t.id)
	}
	texture_specify(t.id, image.width, image.height, 4, raw_data(image.pixels))
	t.width = image.width
	t.height = image.height
}

// Safe on a zeroed texture and to call more than once.
texture_destroy :: proc(t: ^Texture) {
	assert(!t.borrowed, "destroy of a borrowed texture")
	texture_delete(&t.id)
	t^ = {}
}

// A new texture holding `image`, owned by the caller; false if the image is
// empty.
renderer_create_texture :: proc(
	r: ^Renderer,
	image: Image,
) -> (
	texture: Texture,
	ok: bool,
) {
	if image_is_empty(image) {
		return
	}
	texture_update(&texture, image)
	return texture, true
}
