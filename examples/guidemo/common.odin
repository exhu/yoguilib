package main

// Colors and widget helpers shared by the shell and the pages.

import "base:runtime"
import "core:fmt"
import "core:strings"
import sdl "vendor:sdl3"

import yg "../../yoguilib"
import "../../yoguilib/controls"
import "../../yoguilib/render"

// Section cards, header and footer.
CARD_BG :: yg.Color_Role.Surface_Raised
CARD_BORDER :: yg.Color_Role.Border
// Boxes inside a card: notes, status readouts, demo areas.
NOTE_BG :: yg.Color_Role.Surface_Sunken
NOTE_BORDER :: yg.Color_Role.Border_Muted
// Stronger border of boxes which show an area.
FRAME_BORDER :: yg.Color_Role.Border
BODY_TEXT :: yg.Color_Role.Text
HINT_TEXT :: yg.Color_Role.Text_Muted
// Titles of note boxes and live status texts.
HIGHLIGHT_TEXT :: yg.Color_Role.Warning
// Counters and readouts of a successful state.
POSITIVE_TEXT :: yg.Color_Role.Success

// Decorative tints. Each takes the color of the dark theme and derives the
// light one from its hue: pale fills which carry dark text, darker lines and
// text.

tint_bg :: proc(dark: render.Color) -> yg.Theme_Color {
	return yg.theme_color_pair(dark, pale_from(dark, 0.35))
}

// Of a hovered button.
tint_hover :: proc(dark: render.Color) -> yg.Theme_Color {
	return yg.theme_color_pair(dark, pale_from(dark, 0.6))
}

// Of a pressed button or a strong mark.
tint_press :: proc(dark: render.Color) -> yg.Theme_Color {
	return yg.theme_color_pair(dark, pale_from(dark, 0.85))
}

// Border, stroke or small mark.
tint_line :: proc(dark: render.Color) -> yg.Theme_Color {
	h := hue_from(dark)
	return yg.theme_color_pair(
		dark,
		{h.r * 0.63, h.g * 0.63, h.b * 0.63, dark.a},
	)
}

// Text on a card or a pale fill.
tint_text :: proc(dark: render.Color) -> yg.Theme_Color {
	h := hue_from(dark)
	return yg.theme_color_pair(
		dark,
		{h.r * h.r * 0.42, h.g * h.g * 0.42, h.b * h.b * 0.42, dark.a},
	)
}

// Mixes `a` and `b` by `t` in 0..1 for the dark and the light theme, so that
// the result still follows a theme switch. The high contrast theme shows the
// mix of the light one. The ends return `a` and `b` themselves.
lerp_theme_color :: proc(a, b: yg.Theme_Color, t: f32) -> yg.Theme_Color {
	if t <= 0 {
		return a
	}
	if t >= 1 {
		return b
	}
	mix :: proc(
		a, b: yg.Theme_Color,
		t: f32,
		kind: yg.Theme_Kind,
	) -> render.Color {
		return render.color_lerp(
			yg.theme_color_resolve(a, kind),
			yg.theme_color_resolve(b, kind),
			t,
		)
	}
	return yg.theme_color_pair(mix(a, b, t, .Dark), mix(a, b, t, .Light))
}

// `c` scaled to full brightness; grey for black. Keeps the alpha.
@(private = "file")
hue_from :: proc(c: render.Color) -> render.Color {
	top := max(c.r, c.g, c.b)
	if top <= 0 {
		return {1, 1, 1, c.a}
	}
	return {c.r / top, c.g / top, c.b / top, c.a}
}

// White tinted with the hue of `c` by `strength` in 0..1.
@(private = "file")
pale_from :: proc(c: render.Color, strength: f32) -> render.Color {
	pale := render.color_lerp({1, 1, 1, 1}, hue_from(c), strength)
	pale.a = c.a
	return pale
}

round_bg :: proc(color: yg.Theme_Color, radius: f32) -> yg.Background {
	return {color = color, style = .Round, corner_radius = radius}
}

flat_bg :: proc(color: yg.Theme_Color) -> yg.Background {
	return {color = color, style = .Rect, corner_radius = 0}
}

// A square cornered border.
edge :: proc(color: yg.Theme_Color, width: f32 = 1) -> yg.Border {
	return {color = color, style = .Rect, width = width}
}

round_edge :: proc(
	color: yg.Theme_Color,
	radius: f32,
	width: f32 = 2,
) -> yg.Border {
	return {
		color = color,
		style = .Round,
		width = width,
		corner_radius = radius,
	}
}

dashed_edge :: proc(
	color: yg.Theme_Color,
	width: f32 = 1.5,
	dash_len: f32 = 5,
	gap: f32 = 2,
) -> yg.Border {
	return {
		color = color,
		style = .Dashed,
		width = width,
		dash_len = dash_len,
		gap = gap,
	}
}

txt :: proc(
	caption: string,
	color: yg.Theme_Color = nil,
	size: f32 = 0,
	multiline := false,
	alignment := yg.Text_Alignment.Left,
) -> yg.Text_Label {
	return {
		caption = caption,
		color = color,
		font_size = size,
		multiline = multiline,
		alignment = alignment,
	}
}

// A text only widget.
label :: proc(
	parent: ^yg.Widget,
	name: string,
	rect: render.Rect,
	caption: string,
	color: yg.Theme_Color = nil,
	size: f32 = 0,
	multiline := false,
) -> ^yg.Widget {
	return yg.widget_make(
		parent.ui,
		parent,
		{
			name = name,
			rect = rect,
			text = txt(caption, color, size, multiline),
		},
	)
}

// A box inside a card.
note_box :: proc(
	parent: ^yg.Widget,
	name: string,
	rect: render.Rect,
	border: yg.Theme_Color = NOTE_BORDER,
	border_width: f32 = 1,
) -> ^yg.Widget {
	return yg.widget_make(
		parent.ui,
		parent,
		{
			name = name,
			rect = rect,
			background = round_bg(NOTE_BG, 6),
			border = edge(border, border_width),
		},
	)
}

// A row of controls, laid out from the left.
control_row :: proc(
	parent: ^yg.Widget,
	name: string,
	rect: render.Rect,
	gap: f32 = 14,
) -> ^yg.Widget {
	return yg.widget_make(
		parent.ui,
		parent,
		{
			name = name,
			rect = rect,
			flex = yg.Flex_Container{gap = gap, align = .Center},
		},
	)
}

// A titled card. Both names are borrowed.
section_card :: proc(
	parent: ^yg.Widget,
	name, title_name: string,
	rect: render.Rect,
	title: string,
) -> ^yg.Widget {
	card := yg.widget_make(
		parent.ui,
		parent,
		{
			name = name,
			rect = rect,
			background = round_bg(CARD_BG, 8),
			border = edge(CARD_BORDER),
		},
	)
	label(
		card,
		title_name,
		{12, 10, rect.width - 24, 20},
		title,
		BODY_TEXT,
	)
	return card
}

// Makes `w` the root of the focus group `name`: F6 and Shift+F6 jump between
// groups, Tab cycles inside one. `w` itself is not focusable.
focus_group :: proc(w: ^yg.Widget, name: string) {
	yg.widget_add_focus(
		w,
		{focus_root = true, skip = true, group_name = name},
	)
}

// The key of a key down event, repeats too; modifiers are not checked.
is_key :: proc(ev: yg.App_Event, key: sdl.Keycode, sc: sdl.Scancode) -> bool {
	k, ok := ev.data.(yg.Key_Data)
	return ok && k.down && (k.scancode == sc || k.key == key)
}

// A push button with its own colors; nil colors keep those of the default
// style.
Tint_Button :: struct {
	name, caption: string,
	width, height: f32,
	// 0 is 6.
	radius:        f32,
	// 0 is 1.
	border_width:  f32,
	bg, border:    yg.Theme_Color,
	hover_bg:      yg.Theme_Color,
	hover_border:  yg.Theme_Color,
	press_bg:      yg.Theme_Color,
	press_border:  yg.Theme_Color,
	action:        yg.Event_Id,
	// A tooltip showing the caption.
	tooltip:       bool,
}

// Fades to its hover colors under the pointer.
tint_button :: proc(parent: ^yg.Widget, b: Tint_Button) -> ^yg.Widget {
	set :: proc(field: ^yg.Theme_Color, color: yg.Theme_Color) {
		if color != nil {
			field^ = color
		}
	}
	style := yg.button_style_default()
	set(&style.normal.bg, b.bg)
	set(&style.normal.border, b.border)
	set(&style.hovered.bg, b.hover_bg)
	set(&style.hovered.border, b.hover_border)
	set(&style.pressed.bg, b.press_bg)
	set(&style.pressed.border, b.press_border)
	shape := controls.button_shape_default()
	if b.radius > 0 {
		shape.corner_radius = b.radius
	}
	if b.border_width > 0 {
		shape.border_width = b.border_width
	}
	desc := controls.Button_Desc {
		name = b.name,
		text = b.caption,
		rect = {0, 0, b.width, b.height},
		size = yg.size_fixed(b.width, b.height),
		style = style,
		shape = shape,
		hover = true,
		action = b.action,
	}
	if b.tooltip {
		// empty: the caption
		desc.tooltip = ""
	}
	return controls.button(parent.ui, parent, desc)
}

// A note box with a title and a body in it.
Note :: struct {
	name, title_name, body_name: string,
	rect:                        render.Rect,
	title, body:                 string,
	body_size:                   f32,
	// Height of the title.
	title_height:                f32,
}

note :: proc(card: ^yg.Widget, n: Note) {
	size := yg.size_fixed(n.rect.width, n.rect.height)
	size.padding = yg.insets_vh(10, 12)
	box := yg.widget_make(
		card.ui,
		card,
		{
			name = n.name,
			rect = n.rect,
			size = size,
			background = round_bg(NOTE_BG, 6),
			border = edge(NOTE_BORDER),
		},
	)
	width := n.rect.width - 24
	compact := n.title_height > 0 && n.title_height < 20
	title_y: f32 = 8 if compact else 10
	body_y: f32 = 28 if compact else 34
	label(
		box,
		n.title_name,
		{12, title_y, width, n.title_height if compact else 20},
		n.title,
		HIGHLIGHT_TEXT,
		13,
	)
	label(
		box,
		n.body_name,
		{12, body_y, width, 72 if compact else 60},
		n.body,
		HINT_TEXT,
		n.body_size if n.body_size > 0 else 12,
		multiline = true,
	)
}

// A small multiline hint text.
info_label :: proc(
	parent: ^yg.Widget,
	name: string,
	rect: render.Rect,
	caption: string,
	color: yg.Theme_Color = HINT_TEXT,
) -> ^yg.Widget {
	return label(parent, name, rect, caption, color, 13, multiline = true)
}

// Sets a caption built in the temporary allocator.
set_caption :: proc(w: ^yg.Widget, format: string, args: ..any) {
	yg.widget_update_caption(w, fmt.tprintf(format, ..args))
}

// Replaces the owned string `s` with a clone of `value`.
owned_set :: proc(s: ^string, value: string, allocator: runtime.Allocator) {
	old := s^
	s^ = strings.clone(value, allocator)
	delete(old, allocator)
}

// A push button sending `action`.
action_button :: proc(
	parent: ^yg.Widget,
	name, caption: string,
	rect: render.Rect,
	action: yg.Event_Id,
) -> ^yg.Widget {
	return controls.button(
		parent.ui,
		parent,
		{name = name, text = caption, rect = rect, action = action},
	)
}
