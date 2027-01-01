package controls

// Modal dialogs: a stack of cards on the dialog layer (see `ui_layers`), of
// which only the top one is shown. While it is not empty the "dialog" input
// context blocks the ones below, raw input skips the controllers, and the
// layer is the focus scope.
//
// Esc sends `Dialog_Events.cancel` from the top dialog; dialogs never close
// themselves. Closing the top dialog gives the focus back to the widget which
// had it when that dialog was shown.
//
// Only one dialog is visible at a time, so a nested one should restate in its
// title or text what it is about.

import sdl "vendor:sdl3"

import yg ".."

Dialog_Events :: struct {
	// Esc; the widget of the event is the top dialog.
	cancel: yg.Event_Id,
	// The default one of a header Close button.
	close:  yg.Event_Id,
}

CLOSE_ICON :: yg.Vector_Icon {
	stroke = "M6 6L18 18M18 6L6 18",
}

DIALOG_CARD_WIDTH :: 480
DIALOG_CARD_HEIGHT :: 320
TEXT_DIALOG_WIDTH :: 640
TEXT_DIALOG_HEIGHT :: 480

@(private)
DIALOG_PADDING :: 16
@(private)
DIALOG_GAP :: 10
@(private)
DIALOG_HEADER_HEIGHT :: 30

@(private = "file")
Dialog_Entry :: struct {
	dialog:  yg.Widget_Handle,
	// The focus when it was shown.
	focus:   yg.Widget_Handle,
	visible: bool,
}

@(private = "file")
Dialog_System :: struct {
	using system: yg.Widget_System,
	events:       Dialog_Events,
	// Bottom to top.
	stack:        [dynamic]Dialog_Entry,
}

// The events, registered on the first call.
dialog_events :: proc(ui: ^yg.Ui) -> Dialog_Events {
	return dialog_require_system(ui).events
}

// Shows `dialog`, a child of the dialog layer, as the only visible one; one
// which is open already moves to the top. Closes an open popup menu and
// leaves captured viewport mode.
dialog_show :: proc(
	ui: ^yg.Ui,
	dialog: ^yg.Widget,
	loc := #caller_location,
) {
	layer := yg.ui_layer(ui, .Dialog)
	assert(layer != nil, "build the dialog layer before dialogs", loc)
	assert(
		dialog != nil && !dialog.releasing && dialog.parent == layer,
		"not a child of the dialog layer",
		loc,
	)
	s := dialog_require_system(ui, loc)
	popup_menu_close(ui)
	if ui.captured != {} {
		yg.ui_leave_captured_mode(ui)
	}
	i := dialog_index(s, dialog.handle)
	if i < 0 || i != len(s.stack) - 1 {
		entry := Dialog_Entry{dialog.handle, ui.focused, ui.focus_visible}
		if i >= 0 {
			dialog_remove(s, i)
		}
		append(&s.stack, entry, loc)
	}
	dialog_sync(s, nil)
}

// Closes `dialog`, on the top or not; one which is not open is left alone.
dialog_close :: proc(ui: ^yg.Ui, dialog: ^yg.Widget) {
	s := dialog_system(ui)
	if s == nil || dialog == nil {
		return
	}
	if i := dialog_index(s, dialog.handle); i >= 0 {
		dialog_drop(s, i, nil)
	}
}

dialog_close_all :: proc(ui: ^yg.Ui) {
	s := dialog_system(ui)
	if s == nil || len(s.stack) == 0 {
		return
	}
	bottom := s.stack[0]
	clear(&s.stack)
	dialog_sync(s, nil)
	dialog_restore_focus(s, bottom)
}

// The shown dialog, or nil.
dialog_active :: proc(ui: ^yg.Ui) -> ^yg.Widget {
	s := dialog_system(ui)
	if s == nil || len(s.stack) == 0 {
		return nil
	}
	return yg.ui_widget(ui, s.stack[len(s.stack) - 1].dialog)
}

// On the stack, shown or hidden below the top.
dialog_is_open :: proc(ui: ^yg.Ui, dialog: ^yg.Widget) -> bool {
	s := dialog_system(ui)
	return s != nil && dialog != nil && dialog_index(s, dialog.handle) >= 0
}

Dialog_Card_Desc :: struct {
	// Borrowed; empty is "dialog_card".
	name:         string,
	// 0 is the default size.
	width:        f32,
	height:       f32,
	// Sized to its content instead, at least `width` wide.
	auto_size:    bool,
	min_width:    f32,
	min_height:   f32,
	max_width:    Maybe(f32),
	max_height:   Maybe(f32),
	// Nil is the default.
	bg:           yg.Theme_Color,
	border:       yg.Theme_Color,
	no_shadow:    bool,
}

// A hidden column for the content of a dialog. It takes the clicks, so that
// they do not reach the backdrop. `parent` is normally the dialog layer.
dialog_card :: proc(
	ui: ^yg.Ui,
	parent: ^yg.Widget,
	desc := Dialog_Card_Desc{},
	loc := #caller_location,
) -> ^yg.Widget {
	width := desc.width if desc.width > 0 else DIALOG_CARD_WIDTH
	height := desc.height if desc.height > 0 else DIALOG_CARD_HEIGHT
	w := yg.widget_create(
		ui,
		desc.name if desc.name != "" else "dialog_card",
		loc,
	)
	w.rect = {0, 0, width, height}
	w.hidden = true
	w.handle_input = true
	size := yg.size_fixed(width, height)
	if desc.auto_size {
		size = {
			min_width = width,
		}
	}
	if desc.min_width > 0 {
		size.min_width = desc.min_width
	}
	if desc.min_height > 0 {
		size.min_height = desc.min_height
	}
	size.max_width, size.max_height = desc.max_width, desc.max_height
	size.padding = yg.insets_all(DIALOG_PADDING)
	yg.widget_add_size(w, size, loc)
	yg.widget_add_flex(w, {direction = .Column, gap = DIALOG_GAP}, loc)
	bg, border := desc.bg, desc.border
	if bg == nil {
		bg = yg.Color_Role.Surface_Raised
	}
	if border == nil {
		border = yg.Color_Role.Border
	}
	add_face(w, bg, border, 1, 8, yg.RELIEF_RAISED, .None, loc)
	if !desc.no_shadow {
		w.background.shadow = {{4, 6}, 16, yg.Color_Role.Shadow}
	}
	if parent != nil {
		yg.widget_add_child(parent, w, loc)
	}
	return w
}

// A square button showing an X which sends `action`.
dialog_close_button :: proc(
	ui: ^yg.Ui,
	parent: ^yg.Widget,
	action: yg.Event_Id,
	name := "close",
	loc := #caller_location,
) -> ^yg.Widget {
	style := yg.button_style_default()
	style.normal = {
		yg.Color_Role.Danger_Bg,
		yg.Color_Role.Danger_Border,
		yg.Color_Role.On_Accent,
	}
	style.pressed = {
		yg.Color_Pair{{0.40, 0.10, 0.10, 1}, {0.50, 0.09, 0.09, 1}},
		yg.Color_Role.Danger_Border,
		yg.Color_Role.On_Accent,
	}
	return button(
		ui,
		parent,
		{
			name = name,
			rect = {0, 0, 28, 28},
			icon = CLOSE_ICON,
			icon_style = {14, 2},
			style = style,
			shape = Button_Shape{4, 1, 13, {4, 4, 4, 4}},
			action = action,
		},
		loc,
	)
}

Dialog_Header_Desc :: struct {
	// Borrowed; empty is "header".
	name:       string,
	title:      string,
	// Of the Close button, borrowed; empty is "close".
	close_name: string,
	// 0 is `Dialog_Events.close`.
	close:      yg.Event_Id,
	no_close:   bool,
	// A button before Close, named "extra", if `extra` is not 0.
	extra_text: string,
	extra:      yg.Event_Id,
}

// A row with a title, named "title", and a Close button.
dialog_header :: proc(
	ui: ^yg.Ui,
	card: ^yg.Widget,
	desc: Dialog_Header_Desc,
	loc := #caller_location,
) -> ^yg.Widget {
	assert(card != nil, "a dialog header needs a card", loc)
	header := part(card, desc.name if desc.name != "" else "header", loc)
	header.rect.height = DIALOG_HEADER_HEIGHT
	yg.widget_add_size(
		header,
		{width = {1, .Fraction}, height = {DIALOG_HEADER_HEIGHT, .Fixed}},
		loc,
	)
	yg.widget_add_flex(
		header,
		{direction = .Row, gap = 12, justify = .Space_Between, align = .Center},
		loc,
	)
	title := part(header, "title", loc)
	yg.widget_add_size(title, {width = {1, .Fraction}, min_width = 1}, loc)
	yg.widget_add_text(
		title,
		{caption = desc.title, color = yg.Color_Role.Text, font_size = 16},
		loc,
	)
	if desc.extra != 0 {
		button(
			ui,
			header,
			{
				name = "extra",
				text = desc.extra_text,
				rect = {0, 0, 76, 28},
				width = yg.Dimension{},
				min_width = 76,
				shape = Button_Shape{4, 1, 12.5, {4, 10, 4, 10}},
				action = desc.extra,
			},
			loc,
		)
	}
	if !desc.no_close {
		close := desc.close
		if close == 0 {
			close = dialog_events(ui).close
		}
		dialog_close_button(
			ui,
			header,
			close,
			desc.close_name if desc.close_name != "" else "close",
			loc,
		)
	}
	return header
}

Text_Dialog_Desc :: struct {
	// Of the card, borrowed; empty is "text_dialog".
	name:        string,
	title:       string,
	// 0 is the default size.
	width:       f32,
	height:      f32,
	no_resize:   bool,
	// Of resizing; 0 is the default.
	min_width:   f32,
	min_height:  f32,
	// See `Dialog_Header_Desc`.
	close:       yg.Event_Id,
	no_close:    bool,
	extra_text:  string,
	extra:       yg.Event_Id,
	// Shown by the box; see `Scrollable_Textbox_Desc`.
	model:       ^Scrollable_Textbox_Model,
	text:        string,
}

// The widgets of a text dialog; `card` is the one to show.
Text_Dialog :: struct {
	card, header, textbox: ^yg.Widget,
}

// A card with a header and a read only scrollable text box.
text_dialog :: proc(
	ui: ^yg.Ui,
	parent: ^yg.Widget,
	desc: Text_Dialog_Desc,
	loc := #caller_location,
) -> (
	d: Text_Dialog,
) {
	width := desc.width if desc.width > 0 else TEXT_DIALOG_WIDTH
	height := desc.height if desc.height > 0 else TEXT_DIALOG_HEIGHT
	d.card = dialog_card(
		ui,
		parent,
		{
			name = desc.name if desc.name != "" else "text_dialog",
			width = width,
			height = height,
		},
		loc,
	)
	d.header = dialog_header(
		ui,
		d.card,
		{
			title = desc.title,
			close = desc.close,
			no_close = desc.no_close,
			extra_text = desc.extra_text,
			extra = desc.extra,
		},
		loc,
	)
	inner := width - 2 * DIALOG_PADDING
	body := height - 2 * DIALOG_PADDING - DIALOG_HEADER_HEIGHT - DIALOG_GAP
	d.textbox = scrollable_textbox(
		ui,
		d.card,
		{
			name = "textbox",
			rect = {0, 0, inner, body},
			width = yg.Dimension{1, .Fraction},
			height = yg.Dimension{1, .Fraction},
			min_width = 1,
			min_height = 1,
			model = desc.model,
			text = desc.text,
		},
		loc,
	)
	if !desc.no_resize {
		resize_grip(
			ui,
			d.card,
			{min_size = {desc.min_width, desc.min_height}},
			loc,
		)
	}
	return
}

@(private = "file")
dialog_system :: proc(ui: ^yg.Ui) -> ^Dialog_System {
	s := yg.ui_find_system(ui, &DIALOG_PROCS)
	return (^Dialog_System)(s.data) if s != nil else nil
}

@(private = "file")
dialog_require_system :: proc(
	ui: ^yg.Ui,
	loc := #caller_location,
) -> ^Dialog_System {
	if s := dialog_system(ui); s != nil {
		return s
	}
	s := new(Dialog_System, ui.allocator, loc)
	s.allocator = ui.allocator
	s.stack.allocator = ui.allocator
	s.procs = &DIALOG_PROCS
	s.data = s
	// released dialogs are dropped after the switchers reacted
	s.priority = -40
	s.phases = {.Event}
	yg.event_set_register(ui, &s.events, "yoguilib.dialog", loc)
	yg.ui_register_system(ui, s, loc)
	return s
}

@(private = "file")
dialog_index :: proc(s: ^Dialog_System, dialog: yg.Widget_Handle) -> int {
	for e, i in s.stack {
		if e.dialog == dialog {
			return i
		}
	}
	return -1
}

// The one above would give the focus back into the removed dialog.
@(private = "file")
dialog_remove :: proc(s: ^Dialog_System, i: int) {
	if i + 1 < len(s.stack) {
		s.stack[i + 1].focus = s.stack[i].focus
		s.stack[i + 1].visible = s.stack[i].visible
	}
	ordered_remove(&s.stack, i)
}

// Removes entry `i`; `released` is the widget being torn down.
@(private = "file")
dialog_drop :: proc(s: ^Dialog_System, i: int, released: ^yg.Widget) {
	entry := s.stack[i]
	top := i == len(s.stack) - 1
	dialog_remove(s, i)
	dialog_sync(s, released)
	if top {
		dialog_restore_focus(s, entry)
	}
}

@(private = "file")
dialog_restore_focus :: proc(s: ^Dialog_System, e: Dialog_Entry) {
	if w := yg.ui_widget(s.ui, e.focus); w != nil {
		yg.ui_focus_widget(s.ui, w, e.visible)
	}
}

// Shows only the top dialog and the layer while there is one.
@(private = "file")
dialog_sync :: proc(s: ^Dialog_System, released: ^yg.Widget) {
	ui := s.ui
	open := len(s.stack) > 0
	if layer := yg.ui_layer(ui, .Dialog); layer != nil {
		top: yg.Widget_Handle
		if open {
			top = s.stack[len(s.stack) - 1].dialog
		}
		// the switcher of the layer must agree, or it would undo this
		index, n := -1, 0
		for child in layer.children {
			if child == released {
				continue
			}
			if child.handle == top {
				index = n
			}
			n += 1
			if !child.releasing {
				yg.widget_update_visibility(child, child.handle == top)
			}
		}
		yg.widget_update_visibility(layer, open)
		if layer.switcher != nil {
			m := layer.switcher.model
			yg.model_edit(m)
			// not by name: names need not be unique
			m.active_name, m.active_index = "", index
			m.select_none = index < 0
			yg.model_commit(m)
		}
	}
	pushed := yg.input_contexts_has(
		&ui.input_contexts,
		yg.DIALOG_INPUT_CONTEXT,
	)
	ui.input_blocked = open
	if open && !pushed {
		yg.ui_push_input_context(ui, yg.DIALOG_INPUT_CONTEXT, true)
	} else if !open && pushed {
		yg.ui_pop_input_context(ui, yg.DIALOG_INPUT_CONTEXT)
	}
}

@(private = "file", rodata)
DIALOG_PROCS := yg.Widget_System_Procs {
	// after the controllers, and after a text edit reverted by Esc
	handle_event = proc(
		sys: ^yg.Widget_System,
		ev: yg.App_Event,
		ctx: ^yg.System_Context,
	) -> (
		result: yg.System_Event_Result,
	) {
		s := (^Dialog_System)(sys.data)
		esc := yg.Key_Chord {
			key      = sdl.K_ESCAPE,
			scancode = .ESCAPE,
		}
		if !yg.key_chord_matches_key_down(esc, ev) {
			return
		}
		top := dialog_active(ctx.ui)
		if top == nil || !yg.widget_is_shown(top) {
			return
		}
		yg.ui_pass_view_event(ctx.ui, top, s.events.cancel)
		result.consumed = true
		return
	},
	on_widget_released = proc(sys: ^yg.Widget_System, w: ^yg.Widget) {
		s := (^Dialog_System)(sys.data)
		// called before `w` is detached
		if i := dialog_index(s, w.handle); i >= 0 {
			dialog_drop(s, i, w)
		} else if len(s.stack) > 0 &&
		   w.parent != nil &&
		   w.parent == yg.ui_layer(s.ui, .Dialog) {
			// the index of the shown dialog may shift
			dialog_sync(s, w)
		}
	},
	destroy = proc(sys: ^yg.Widget_System) {
		s := (^Dialog_System)(sys.data)
		delete(s.stack)
		yg.system_free(s)
	},
}
