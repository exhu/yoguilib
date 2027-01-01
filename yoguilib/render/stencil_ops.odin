// Use of the stencil buffer. Bit 7 is the canvas clip (set inside, valid
// while a clip is active). Bits 0 to 6 hold the fill winding, the even-odd
// parity (bit 0) or the stroke "drawn once" mark, and are 0 after every
// canvas call.
//
// The non-zero winding is counted modulo 128: a pixel whose winding number is
// a non-zero multiple of 128 counts as outside.
package render

import gl "vendor:OpenGL"

// Stencil bit set where drawing is allowed by a path clip.
STENCIL_CLIP_BIT :: 0x80
// Per-call winding, parity and marks.
STENCIL_LOW_BITS :: 0x7F

// Winding pass: front faces increment and back faces decrement (non-zero), or
// every triangle flips bit 0 (even-odd).
stencil_begin_winding :: proc(rule: Fill_Rule) {
	gl.Enable(gl.STENCIL_TEST)
	gl.Disable(gl.CULL_FACE)
	gl.ColorMask(false, false, false, false)
	switch rule {
	case .Non_Zero:
		gl.StencilMask(STENCIL_LOW_BITS)
		gl.StencilFunc(gl.ALWAYS, 0, 0xFF)
		gl.StencilOpSeparate(gl.FRONT, gl.KEEP, gl.KEEP, gl.INCR_WRAP)
		gl.StencilOpSeparate(gl.BACK, gl.KEEP, gl.KEEP, gl.DECR_WRAP)
	case .Even_Odd:
		gl.StencilMask(0x01)
		gl.StencilFunc(gl.ALWAYS, 0, 0xFF)
		gl.StencilOp(gl.KEEP, gl.KEEP, gl.INVERT)
	}
}

// Cover pass: draws color where the winding test (and the clip) passes, and
// zeroes the low bits wherever it touches.
stencil_begin_cover :: proc(rule: Fill_Rule, clip_active: bool) {
	gl.Enable(gl.STENCIL_TEST)
	gl.ColorMask(true, true, true, true)
	gl.StencilMask(STENCIL_LOW_BITS)
	gl.StencilOp(gl.ZERO, gl.ZERO, gl.ZERO)
	switch rule {
	case .Non_Zero:
		// passes when ref < (stencil & mask): low bits non-zero
		if clip_active {
			gl.StencilFunc(gl.LESS, STENCIL_CLIP_BIT, 0xFF)
		} else {
			gl.StencilFunc(gl.LESS, 0, STENCIL_LOW_BITS)
		}
	case .Even_Odd:
		bits: u32 = 0x01
		if clip_active {
			bits |= STENCIL_CLIP_BIT
		}
		gl.StencilFunc(gl.EQUAL, i32(bits), bits)
	}
}

// Stroke pass: each pixel is drawn once, then marked in the low bits.
stencil_begin_stroke_once :: proc(clip_active: bool) {
	gl.Enable(gl.STENCIL_TEST)
	gl.ColorMask(true, true, true, true)
	gl.StencilMask(STENCIL_LOW_BITS)
	if clip_active {
		gl.StencilFunc(gl.EQUAL, STENCIL_CLIP_BIT, 0xFF)
	} else {
		gl.StencilFunc(gl.EQUAL, 0, STENCIL_LOW_BITS)
	}
	gl.StencilOp(gl.KEEP, gl.KEEP, gl.INCR)
}

// Draws color only where the clip bit is set, without writing the stencil;
// with no active clip the stencil test is off.
stencil_begin_clip_test :: proc(clip_active := true) {
	gl.ColorMask(true, true, true, true)
	if !clip_active {
		gl.Disable(gl.STENCIL_TEST)
		return
	}
	gl.Enable(gl.STENCIL_TEST)
	gl.StencilMask(0)
	gl.StencilFunc(gl.EQUAL, STENCIL_CLIP_BIT, STENCIL_CLIP_BIT)
	gl.StencilOp(gl.KEEP, gl.KEEP, gl.KEEP)
}

// Zeroes the low bits under the drawn geometry without drawing color.
stencil_begin_reset_low :: proc() {
	gl.Enable(gl.STENCIL_TEST)
	gl.ColorMask(false, false, false, false)
	gl.StencilMask(STENCIL_LOW_BITS)
	gl.StencilFunc(gl.ALWAYS, 0, 0xFF)
	gl.StencilOp(gl.ZERO, gl.ZERO, gl.ZERO)
}

// Clip intersection, drawn over the whole viewport: clears bit 7 outside of
// the path which the winding pass of `rule` just wrote to the low bits.
stencil_begin_clip_intersect :: proc(rule: Fill_Rule) {
	gl.Enable(gl.STENCIL_TEST)
	gl.ColorMask(false, false, false, false)
	gl.StencilMask(STENCIL_CLIP_BIT)
	gl.StencilOp(gl.KEEP, gl.KEEP, gl.REPLACE)
	switch rule {
	case .Non_Zero:
		gl.StencilFunc(gl.EQUAL, 0, STENCIL_LOW_BITS)
	case .Even_Odd:
		gl.StencilFunc(gl.EQUAL, 0, 0x01)
	}
}

// Back to no stencil test, with all writes enabled.
stencil_end :: proc() {
	gl.Disable(gl.STENCIL_TEST)
	gl.ColorMask(true, true, true, true)
	gl.StencilMask(0xFF)
	gl.StencilOp(gl.KEEP, gl.KEEP, gl.KEEP)
}
