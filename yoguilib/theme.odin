package yoguilib

// Color roles, palettes and the switchable theme. Widgets store a
// `Theme_Color`, which is looked up in the current palette when painting, so
// a theme switch needs one repaint and no layout.

import "render"

// The zero value is the default theme.
Theme_Kind :: enum u8 {
	Light_Contrast,
	Dark,
	Light,
}

Control_Look :: enum u8 {
	Relief,
	Flat,
}

Color_Role :: enum u8 {
	Window_Bg,
	Surface,
	Surface_Raised,
	Surface_Sunken,
	Field_Bg,
	Border,
	Border_Muted,
	Control_Bg,
	Control_Border,
	Control_Hover_Bg,
	Control_Hover_Border,
	Control_Pressed_Bg,
	Control_Pressed_Border,
	Control_Disabled_Bg,
	Control_Disabled_Border,
	Text,
	Text_Muted,
	Text_Disabled,
	Accent,
	Accent_Border,
	Toggle_Bg,
	Toggle_Border,
	On_Accent,
	Thumb,
	Thumb_Border,
	Thumb_Active,
	Thumb_Active_Border,
	Selection_Bg,
	Focus_Ring,
	Danger,
	Danger_Bg,
	Danger_Border,
	Warning,
	Success,
	Backdrop,
	Shadow,
}

// A literal color per theme brightness.
Color_Pair :: struct {
	dark, light: render.Color,
}

// A palette role with its alpha multiplied by `factor`.
Faded_Role :: struct {
	role:   Color_Role,
	factor: f32,
}

// The color of a widget part: a literal color (the same in all themes), a
// palette role, or a pair of literals. Nil stands for the default of the part.
Theme_Color :: union {
	render.Color,
	Color_Role,
	Color_Pair,
	Faded_Role,
}

Theme_Palette :: [Color_Role]render.Color

@(private, rodata)
DARK_PALETTE := Theme_Palette {
	.Window_Bg = {0.15, 0.15, 0.18, 1},
	.Surface = {0.08, 0.1, 0.14, 1},
	.Surface_Raised = {0.12, 0.14, 0.18, 1},
	.Surface_Sunken = {0.1, 0.12, 0.15, 1},
	.Field_Bg = {0.1, 0.11, 0.14, 1},
	.Border = {0.3, 0.35, 0.45, 1},
	.Border_Muted = {0.24, 0.27, 0.34, 1},
	.Control_Bg = {0.2, 0.22, 0.28, 1},
	.Control_Border = {0.35, 0.38, 0.48, 1},
	.Control_Hover_Bg = {0.28, 0.38, 0.55, 1},
	.Control_Hover_Border = {0.5, 0.7, 1, 1},
	.Control_Pressed_Bg = {0.12, 0.13, 0.17, 1},
	.Control_Pressed_Border = {0.55, 0.6, 0.75, 1},
	.Control_Disabled_Bg = {0.11, 0.12, 0.15, 1},
	.Control_Disabled_Border = {0.19, 0.21, 0.25, 1},
	.Text = {0.95, 0.95, 0.95, 1},
	.Text_Muted = {0.62, 0.67, 0.76, 1},
	.Text_Disabled = {0.42, 0.45, 0.52, 1},
	.Accent = {0.2, 0.45, 0.85, 1},
	.Accent_Border = {0.4, 0.7, 1, 1},
	.Toggle_Bg = {0.16, 0.44, 0.62, 1},
	.Toggle_Border = {0.34, 0.76, 0.96, 1},
	.On_Accent = {1, 1, 1, 1},
	.Thumb = {0.32, 0.46, 0.68, 1},
	.Thumb_Border = {0.45, 0.62, 0.88, 1},
	.Thumb_Active = {0.42, 0.62, 0.92, 1},
	.Thumb_Active_Border = {0.62, 0.8, 1, 1},
	.Selection_Bg = {0.22, 0.4, 0.7, 1},
	.Focus_Ring = {0.25, 0.62, 1, 1},
	.Danger = {0.95, 0.45, 0.45, 1},
	.Danger_Bg = {0.58, 0.2, 0.2, 1},
	.Danger_Border = {0.88, 0.36, 0.36, 1},
	.Warning = {0.95, 0.8, 0.3, 1},
	.Success = {0.4, 0.85, 0.55, 1},
	.Backdrop = {0.02, 0.03, 0.05, 0.72},
	.Shadow = {0, 0, 0, 0.5},
}

@(private, rodata)
LIGHT_PALETTE := Theme_Palette {
	.Window_Bg = {0.9, 0.91, 0.93, 1},
	.Surface = {0.96, 0.965, 0.975, 1},
	.Surface_Raised = {1, 1, 1, 1},
	.Surface_Sunken = {0.92, 0.93, 0.95, 1},
	.Field_Bg = {1, 1, 1, 1},
	.Border = {0.72, 0.75, 0.8, 1},
	.Border_Muted = {0.82, 0.84, 0.88, 1},
	.Control_Bg = {0.98, 0.985, 0.99, 1},
	.Control_Border = {0.56, 0.6, 0.67, 1},
	.Control_Hover_Bg = {0.86, 0.92, 1, 1},
	.Control_Hover_Border = {0.25, 0.52, 0.9, 1},
	.Control_Pressed_Bg = {0.8, 0.84, 0.9, 1},
	.Control_Pressed_Border = {0.35, 0.5, 0.75, 1},
	.Control_Disabled_Bg = {0.93, 0.935, 0.945, 1},
	.Control_Disabled_Border = {0.83, 0.85, 0.88, 1},
	.Text = {0.1, 0.12, 0.16, 1},
	.Text_Muted = {0.36, 0.4, 0.47, 1},
	.Text_Disabled = {0.6, 0.63, 0.68, 1},
	.Accent = {0.15, 0.42, 0.82, 1},
	.Accent_Border = {0.1, 0.32, 0.68, 1},
	.Toggle_Bg = {0.12, 0.45, 0.66, 1},
	.Toggle_Border = {0.08, 0.36, 0.55, 1},
	.On_Accent = {1, 1, 1, 1},
	.Thumb = {0.62, 0.7, 0.82, 1},
	.Thumb_Border = {0.5, 0.6, 0.75, 1},
	.Thumb_Active = {0.42, 0.56, 0.78, 1},
	.Thumb_Active_Border = {0.3, 0.45, 0.7, 1},
	.Selection_Bg = {0.68, 0.82, 1, 1},
	.Focus_Ring = {0.04, 0.18, 0.48, 1},
	.Danger = {0.78, 0.15, 0.15, 1},
	.Danger_Bg = {0.78, 0.2, 0.2, 1},
	.Danger_Border = {0.62, 0.14, 0.14, 1},
	.Warning = {0.52, 0.34, 0, 1},
	.Success = {0.08, 0.46, 0.22, 1},
	.Backdrop = {0.1, 0.12, 0.16, 0.45},
	.Shadow = {0, 0, 0, 0.25},
}

@(private, rodata)
LIGHT_CONTRAST_PALETTE := Theme_Palette {
	.Window_Bg = {0.9, 0.91, 0.93, 1},
	.Surface = {0.96, 0.965, 0.975, 1},
	.Surface_Raised = {1, 1, 1, 1},
	.Surface_Sunken = {0.92, 0.93, 0.95, 1},
	.Field_Bg = {1, 1, 1, 1},
	.Border = {0.42, 0.45, 0.51, 1},
	.Border_Muted = {0.58, 0.61, 0.66, 1},
	.Control_Bg = {0.98, 0.985, 0.99, 1},
	.Control_Border = {0.28, 0.31, 0.37, 1},
	.Control_Hover_Bg = {0.82, 0.9, 1, 1},
	.Control_Hover_Border = {0.1, 0.34, 0.7, 1},
	.Control_Pressed_Bg = {0.74, 0.79, 0.87, 1},
	.Control_Pressed_Border = {0.16, 0.28, 0.5, 1},
	.Control_Disabled_Bg = {0.93, 0.935, 0.945, 1},
	.Control_Disabled_Border = {0.64, 0.66, 0.7, 1},
	.Text = {0, 0, 0, 1},
	.Text_Muted = {0.15, 0.17, 0.21, 1},
	.Text_Disabled = {0.4, 0.42, 0.46, 1},
	.Accent = {0.08, 0.3, 0.66, 1},
	.Accent_Border = {0.04, 0.2, 0.48, 1},
	.Toggle_Bg = {0.06, 0.33, 0.5, 1},
	.Toggle_Border = {0.03, 0.22, 0.36, 1},
	.On_Accent = {1, 1, 1, 1},
	.Thumb = {0.36, 0.47, 0.64, 1},
	.Thumb_Border = {0.22, 0.32, 0.48, 1},
	.Thumb_Active = {0.2, 0.36, 0.6, 1},
	.Thumb_Active_Border = {0.08, 0.2, 0.42, 1},
	.Selection_Bg = {0.62, 0.78, 1, 1},
	.Focus_Ring = {0.02, 0.12, 0.36, 1},
	.Danger = {0.64, 0.08, 0.08, 1},
	.Danger_Bg = {0.62, 0.12, 0.12, 1},
	.Danger_Border = {0.45, 0.06, 0.06, 1},
	.Warning = {0.4, 0.25, 0, 1},
	.Success = {0.03, 0.34, 0.15, 1},
	.Backdrop = {0.1, 0.12, 0.16, 0.45},
	.Shadow = {0, 0, 0, 0.35},
}

theme_is_light :: proc(kind: Theme_Kind) -> bool {
	return kind != .Dark
}

// The colors of theme `kind`.
theme_palette :: proc(kind: Theme_Kind) -> ^Theme_Palette {
	switch kind {
	case .Dark:
		return &DARK_PALETTE
	case .Light:
		return &LIGHT_PALETTE
	case .Light_Contrast:
	}
	return &LIGHT_CONTRAST_PALETTE
}

// A pair; equal halves give the literal color.
theme_color_pair :: proc(dark, light: render.Color) -> Theme_Color {
	if dark == light {
		return dark
	}
	return Color_Pair{dark, light}
}

// `color` with its alpha multiplied by `factor`.
theme_color_with_alpha :: proc(
	color: Theme_Color,
	factor: f32,
) -> Theme_Color {
	faded :: proc(role: Color_Role, factor: f32) -> Theme_Color {
		if factor == 1 {
			return role
		}
		return Faded_Role{role, factor}
	}
	switch c in color {
	case render.Color:
		v := c
		v.a *= factor
		return v
	case Color_Pair:
		v := c
		v.dark.a *= factor
		v.light.a *= factor
		return v
	case Color_Role:
		return faded(c, factor)
	case Faded_Role:
		return faded(c.role, c.factor * factor)
	}
	return nil
}

// The color in theme `kind`. Nil resolves as `fallback`, and as transparent
// when that is nil too.
theme_color_resolve :: proc(
	color: Theme_Color,
	kind: Theme_Kind,
	fallback: Theme_Color = nil,
) -> render.Color {
	v := color if color != nil else fallback
	switch c in v {
	case render.Color:
		return c
	case Color_Pair:
		return c.light if theme_is_light(kind) else c.dark
	case Color_Role:
		return theme_palette(kind)[c]
	case Faded_Role:
		out := theme_palette(kind)[c.role]
		out.a *= c.factor
		return out
	}
	return {}
}

// False for nil and for fully transparent colors.
theme_color_is_visible :: proc(color: Theme_Color) -> bool {
	switch c in color {
	case render.Color:
		return c.a > 0
	case Color_Pair:
		return c.dark.a > 0 || c.light.a > 0
	case Color_Role:
		return true
	case Faded_Role:
		return c.factor > 0
	}
	return false
}

// A system model of the `Ui` (`ui.theme`); the zero value is the default.
Theme_Model :: struct {
	using model: Model,
	kind:        Theme_Kind,
	look:        Control_Look,
}

// Commits only when the theme changes.
theme_set_kind :: proc(m: ^Theme_Model, kind: Theme_Kind) {
	if kind == m.kind {
		return
	}
	model_edit(m)
	m.kind = kind
	model_commit(m)
}

// Commits only when the look changes.
theme_set_look :: proc(m: ^Theme_Model, look: Control_Look) {
	if look == m.look {
		return
	}
	model_edit(m)
	m.look = look
	model_commit(m)
}
