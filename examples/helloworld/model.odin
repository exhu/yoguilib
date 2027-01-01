package main

import yg "../../yoguilib"
import "../../yoguilib/render"

// Cycled when the color button is pressed.
@(rodata)
HELLO_TEXT_PALETTE := [?]render.Color {
	render.BRIGHT_WHITE,
	render.BRIGHT_CYAN,
	render.YELLOW,
	render.BRIGHT_GREEN,
	render.BRIGHT_MAGENTA,
	render.BRIGHT_RED,
}

Hello_Model :: struct {
	using model: yg.Model,
	color_index: int,
}

hello_current_color :: proc(m: ^Hello_Model) -> render.Color {
	return HELLO_TEXT_PALETTE[m.color_index % len(HELLO_TEXT_PALETTE)]
}
