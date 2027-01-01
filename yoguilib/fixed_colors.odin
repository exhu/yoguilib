package yoguilib

// Finds colors which do not follow the theme.

import "render"

// The widgets of the tree, hidden ones included, with a literal color (not a
// role or a pair) in background, shadow, border or text. Fully transparent
// colors and black shadows are not reported, nor is what custom draw paints.
widgets_with_fixed_colors :: proc(
	root: ^Widget,
	allocator := context.allocator,
	loc := #caller_location,
) -> []^Widget {
	found := make([dynamic]^Widget, allocator, loc)
	find_fixed(root, &found)
	return found[:]
}

@(private = "file")
find_fixed :: proc(w: ^Widget, found: ^[dynamic]^Widget) {
	if has_fixed_color(w) {
		append(found, w)
	}
	for child in w.children {
		find_fixed(child, found)
	}
}

@(private = "file")
has_fixed_color :: proc(w: ^Widget) -> bool {
	is_literal :: proc(color: Theme_Color) -> bool {
		c, ok := color.(render.Color)
		return ok && c.a > 0
	}
	if bg := w.background; bg != nil && bg.style != .None {
		if is_literal(bg.color) {
			return true
		}
		c, ok := bg.shadow.color.(render.Color)
		if ok &&
		   box_shadow_is_visible(bg.shadow) &&
		   c.a > 0 &&
		   c.rgb != {} {
			return true
		}
	}
	if b := w.border;
	   b != nil && b.style != .None && border_width(b^) > 0 {
		if is_literal(b.color) {
			return true
		}
	}
	return w.text != nil && is_literal(w.text.color)
}
