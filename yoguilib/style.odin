package yoguilib

// Defaults of the looks shared by widgets.

import "render"

// Corner radius of a `Background` which gives none.
DEFAULT_BACKGROUND_RADIUS :: 15
// Of a `Border` which gives none.
DEFAULT_BORDER_RADIUS :: 10
DEFAULT_BORDER_WIDTH :: 2
DEFAULT_BORDER_DASH_LEN :: 5
DEFAULT_BORDER_DASH_GAP :: 2
// Of a border created by `widget_make` without a width.
DEFAULT_DESC_BORDER_WIDTH :: 1
DEFAULT_ROUND_RADIUS :: 6

// `Background.relief` of a fully raised, a flat and a fully sunken face.
RELIEF_RAISED :: 1
RELIEF_FLAT :: 0
RELIEF_SUNKEN :: -1

// Shading of the relief look in the dark theme.
DARK_RELIEF_SHADES :: render.Relief_Shades{0.09, 0.22, 0.26, 0.45, 0.30}
// In the light themes. Their controls are nearly white, so mostly the darker
// lower part shows the shape.
LIGHT_RELIEF_SHADES :: render.Relief_Shades{0.22, 0.13, 0.85, 0.20, 0.22}

relief_shades :: proc(kind: Theme_Kind) -> render.Relief_Shades {
	return LIGHT_RELIEF_SHADES if theme_is_light(kind) else DARK_RELIEF_SHADES
}

// Background, border and text colors of a control.
Widget_Colors :: struct {
	bg, border, text: Theme_Color,
}

// Drop shadow of a widget background; the zero value is none.
Box_Shadow :: struct {
	// From the widget rect, logic units.
	offset: render.Point,
	// Logic units, see `render.Shadow.blur`.
	blur:   f32,
	color:  Theme_Color,
}

box_shadow_is_visible :: proc(s: Box_Shadow) -> bool {
	return(
		theme_color_is_visible(s.color) &&
		(s.blur > 0 || s.offset.x != 0 || s.offset.y != 0) \
	)
}

DEFAULT_ICON_SIZE :: 16
DEFAULT_ICON_STROKE_WIDTH :: 1.75

// Size of a vector icon in logic units; 0 fields take the defaults.
Icon_Style :: struct {
	// Side of the square the icon box is scaled to (shrunk to fit).
	size:         f32,
	// Of the stroked lines; does not scale with `size`.
	stroke_width: f32,
}

// Underline of the access key in a caption, in the caption color.
ACCESS_KEY_LINE_WIDTH :: 1
// From the baseline to the line.
ACCESS_KEY_GAP :: 1
