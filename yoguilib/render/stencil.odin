// Use of the stencil buffer.
package render

import gl "vendor:OpenGL"

// Stencil bit set where drawing is allowed by a path clip.
STENCIL_CLIP_BIT :: 0x80

// Draws color only where the clip bit is set; the stencil is not written.
stencil_begin_clip_test :: proc() {
	gl.ColorMask(true, true, true, true)
	gl.Enable(gl.STENCIL_TEST)
	gl.StencilMask(0)
	gl.StencilFunc(gl.EQUAL, STENCIL_CLIP_BIT, STENCIL_CLIP_BIT)
	gl.StencilOp(gl.KEEP, gl.KEEP, gl.KEEP)
}

// Back to no stencil test.
stencil_end :: proc() {
	gl.Disable(gl.STENCIL_TEST)
	gl.ColorMask(true, true, true, true)
	gl.StencilMask(0xFF)
	gl.StencilOp(gl.KEEP, gl.KEEP, gl.KEEP)
}
