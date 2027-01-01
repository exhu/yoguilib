package tests

import "core:testing"

import "../yoguilib/controls"

@(test)
test_popup_menu_place :: proc(t: ^testing.T) {
	style := controls.popup_menu_style_default()
	layer := [2]f32{400, 300}
	place :: controls.popup_menu_place
	expect :: testing.expect_value

	expect(t, place({50, 60}, {100, 80}, layer, style), [2]f32{51, 61})
	// overflow right and bottom: flipped
	expect(t, place({350, 60}, {100, 80}, layer, style), [2]f32{249, 61})
	expect(t, place({50, 280}, {100, 80}, layer, style), [2]f32{51, 199})
	// the flipped side does not fit: shifted in
	expect(t, place({60, 60}, {380, 80}, layer, style), [2]f32{16, 61})
	// larger than the layer, and a point outside
	expect(t, place({200, 150}, {500, 400}, layer, style), [2]f32{4, 4})
	expect(t, place({-30, -30}, {100, 80}, layer, style), [2]f32{4, 4})
}
