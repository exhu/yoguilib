package controls

// A dialog like the Win32 `MessageBox`:
//
//	card    auto sized, keys
//	 |- header       title, Close button (not built if Esc is ignored)
//	 |- body         icon (optional) and selectable text
//	 `- buttons      one button per result
//
// `message_box` builds a hidden card for `dialog_show`; it can be shown
// again. Buttons, their letters (also with Alt), Esc and Close all close the
// box and send one result event from the card; Help leaves it open. Enter
// presses the default button unless another one has the focus. Ctrl+C copies
// the selected text, or else the title, message and button captions.

import "base:runtime"
import "core:strings"
import sdl "vendor:sdl3"

import yg ".."

Message_Box_Buttons :: enum u8 {
	Ok,
	Ok_Cancel,
	Abort_Retry_Ignore,
	Yes_No_Cancel,
	Yes_No,
	Retry_Cancel,
	Cancel_Try_Continue,
}

Message_Box_Icon :: enum u8 {
	None,
	Error,
	Question,
	Warning,
	Info,
}

Message_Box_Result :: enum u8 {
	Ok,
	Cancel,
	Abort,
	Retry,
	Ignore,
	Yes,
	No,
	Try_Again,
	Continue,
	Help,
}

Message_Box_Events :: struct {
	// Internal: a button or letter chose a result; in the order of
	// `Message_Box_Result`.
	press_ok, press_cancel, press_abort:     yg.Event_Id,
	press_retry, press_ignore, press_yes:    yg.Event_Id,
	press_no, press_try_again:               yg.Event_Id,
	press_continue, press_help:              yg.Event_Id,
	// Internal: Ctrl+C or Ctrl+Insert, and the resize grip.
	copy, resized:                           yg.Event_Id,
	// The choice, unless `Message_Box_Desc.event` is set.
	result:                                  yg.View_Event(Message_Box_Result),
}

Message_Box_Desc :: struct {
	// Of the card, borrowed; empty is "message_box".
	name:           string,
	// Cloned. The message may have line breaks and is wrapped.
	title:          string,
	message:        string,
	buttons:        Message_Box_Buttons,
	icon:           Message_Box_Icon,
	// Adds a Help button after the others.
	help:           bool,
	// 1 to 4, Help counted; the first if 0 or if there is no such button.
	default_button: int,
	// Sent with a `Message_Box_Result`; 0 is `Message_Box_Events.result`.
	event:          yg.Event_Id,
	no_event:       bool,
	no_resize:      bool,
}

// One-color icons: filled shapes with their symbols cut out. The painter
// fills with the non-zero rule, so the outer shapes run clockwise (on screen)
// and the cut-outs counter-clockwise.
@(private = "file")
DISC :: "M12 1A11 11 0 1 1 12 23A11 11 0 1 1 12 1Z"

MESSAGE_BOX_ERROR_ICON :: yg.Vector_Icon {
	fill = DISC +
	"M8.9 6.8L6.8 8.9L9.9 12L6.8 15.1L8.9 17.2L12 14.1L15.1 17.2" +
	"L17.2 15.1L14.1 12L17.2 8.9L15.1 6.8L12 9.9Z",
}
MESSAGE_BOX_QUESTION_ICON :: yg.Vector_Icon {
	fill = DISC +
	"M8 9.4H11A1 1 0 0 1 13 9.4C13 10.9 10.5 10.6 10.5 11.6V14.8H13.5" +
	"V13.1A4 4 0 1 0 8 9.4Z" +
	"M12 16.1A1.7 1.7 0 1 0 12 19.5A1.7 1.7 0 1 0 12 16.1Z",
}
MESSAGE_BOX_WARNING_ICON :: yg.Vector_Icon {
	fill = "M12 1.5L23.2 21.5H0.8Z" +
	"M10.4 8L10.8 14.8H13.2L13.6 8Z" +
	"M12 16.2A1.7 1.7 0 1 0 12 19.6A1.7 1.7 0 1 0 12 16.2Z",
}
MESSAGE_BOX_INFO_ICON :: yg.Vector_Icon {
	fill = DISC +
	"M12 5.1A1.8 1.8 0 1 0 12 8.7A1.8 1.8 0 1 0 12 5.1Z" +
	"M10.4 10.3V18.5H13.6V10.3Z",
}

@(private = "file")
MESSAGE_MIN_WIDTH :: 320
@(private = "file")
MESSAGE_TEXT_WIDTH :: 420

@(private = "file", rodata)
CAPTIONS := [Message_Box_Result]string {
	.Ok        = "OK",
	.Cancel    = "Cancel",
	.Abort     = "Abort",
	.Retry     = "Retry",
	.Ignore    = "Ignore",
	.Yes       = "Yes",
	.No        = "No",
	.Try_Again = "Try Again",
	.Continue  = "Continue",
	.Help      = "Help",
}

@(private = "file", rodata)
BUTTON_NAMES := [Message_Box_Result]string {
	.Ok        = "ok",
	.Cancel    = "cancel",
	.Abort     = "abort",
	.Retry     = "retry",
	.Ignore    = "ignore",
	.Yes       = "yes",
	.No        = "no",
	.Try_Again = "try_again",
	.Continue  = "continue",
	.Help      = "help",
}

// Also with Alt; 0 for none. OK and Cancel have none: they have Enter and
// Esc, and the C of Cancel would clash with Continue.
@(private = "file", rodata)
LETTERS := [Message_Box_Result]u8 {
	.Ok        = 0,
	.Cancel    = 0,
	.Abort     = 'a',
	.Retry     = 'r',
	.Ignore    = 'i',
	.Yes       = 'y',
	.No        = 'n',
	.Try_Again = 't',
	.Continue  = 'c',
	.Help      = 'h',
}

@(private = "file")
Message_View :: struct {
	allocator:      runtime.Allocator,
	body, text:     ^yg.Widget,
	title, message: string,
	// The buttons from left to right.
	results:        [4]Message_Box_Result,
	count:          int,
	// Of Esc and Close; nil ignores them.
	dismiss:        Maybe(Message_Box_Result),
	event:          yg.Event_Id,
	reflowed:       bool,
}

@(private = "file")
Message_System :: struct {
	using system: yg.Widget_System,
	events:       Message_Box_Events,
	cancel:       yg.Event_Id,
}

// The events, registered on the first call.
message_box_events :: proc(ui: ^yg.Ui) -> Message_Box_Events {
	return message_require_system(ui).events
}

// Builds the hidden card under `parent`, normally the dialog layer.
message_box :: proc(
	ui: ^yg.Ui,
	parent: ^yg.Widget,
	desc: Message_Box_Desc,
	loc := #caller_location,
) -> ^yg.Widget {
	s := message_require_system(ui, loc)
	v := new(Message_View, ui.allocator, loc)
	v^ = {
		allocator = ui.allocator,
		title     = strings.clone(desc.title, ui.allocator, loc),
		message   = strings.clone(desc.message, ui.allocator, loc),
	}
	if !desc.no_event {
		v.event = desc.event if desc.event != 0 else s.events.result.id
	}
	button_set(v, desc.buttons, desc.help)

	card := dialog_card(
		ui,
		parent,
		{
			name = desc.name if desc.name != "" else "message_box",
			width = MESSAGE_MIN_WIDTH,
			auto_size = true,
		},
		loc,
	)
	ids := press_ids(s.events)
	close: yg.Event_Id
	if r, ok := v.dismiss.?; ok {
		close = ids[r]
	}
	dialog_header(
		ui,
		card,
		{title = v.title, close = close, no_close = close == 0},
		loc,
	)

	v.body = part(card, "body", loc)
	yg.widget_add_size(v.body, {}, loc)
	yg.widget_add_flex(
		v.body,
		{direction = .Row, gap = 14, align = .Center},
		loc,
	)
	if desc.icon != .None {
		add_icon(v.body, desc.icon, loc)
	}
	v.text = selectable_text(
		ui,
		v.body,
		{name = "text", text = v.message, max_width = f32(MESSAGE_TEXT_WIDTH)},
		loc,
	)

	buttons := part(card, "buttons", loc)
	yg.widget_add_size(buttons, {}, loc)
	yg.widget_add_flex(
		buttons,
		{direction = .Row, gap = 8, justify = .End},
		loc,
	)
	chosen := desc.default_button - 1
	if chosen < 0 || chosen >= v.count {
		chosen = 0
	}
	bindings: [6]yg.Key_Event_Binding
	n := 0
	for key in ([?]sdl.Keycode{sdl.K_C, sdl.K_INSERT}) {
		bindings[n] = {
			chord = {
				key = key,
				scancode = .C if key == sdl.K_C else .INSERT,
				mods = sdl.KMOD_CTRL,
			},
			event = s.events.copy,
		}
		n += 1
	}
	for r, i in v.results[:v.count] {
		button(
			ui,
			buttons,
			{
				name = BUTTON_NAMES[r],
				text = CAPTIONS[r],
				rect = {0, 0, 80, 30},
				width = yg.Dimension{},
				min_width = 80,
				action = ids[r],
				default_button = i == chosen,
				access_key = LETTERS[r],
			},
			loc,
		)
		if LETTERS[r] != 0 {
			// by key code: the letter of the current layout
			bindings[n] = {
				chord = {key = sdl.Keycode(LETTERS[r])},
				event = ids[r],
			}
			n += 1
		}
	}
	// they work with nothing focused, as when the box opens
	yg.widget_add_key_events(
		card,
		{bindings = bindings[:n], works_unfocused = true},
		loc,
	)
	if !desc.no_resize {
		resize_grip(
			ui,
			card,
			{
				min_size = {MESSAGE_MIN_WIDTH, MIN_RESIZE_HEIGHT},
				event = s.events.resized,
			},
			loc,
		)
	}
	yg.widget_add_view(card, &MESSAGE_VIEW, v, loc)
	return card
}

@(private = "file")
button_set :: proc(
	v: ^Message_View,
	buttons: Message_Box_Buttons,
	help: bool,
) {
	set :: proc(v: ^Message_View, results: ..Message_Box_Result) {
		for r in results {
			v.results[v.count] = r
			v.count += 1
		}
	}
	switch buttons {
	case .Ok:
		set(v, .Ok)
		v.dismiss = .Ok
	case .Ok_Cancel:
		set(v, .Ok, .Cancel)
	case .Abort_Retry_Ignore:
		set(v, .Abort, .Retry, .Ignore)
	case .Yes_No_Cancel:
		set(v, .Yes, .No, .Cancel)
	case .Yes_No:
		set(v, .Yes, .No)
	case .Retry_Cancel:
		set(v, .Retry, .Cancel)
	case .Cancel_Try_Continue:
		set(v, .Cancel, .Try_Again, .Continue)
	}
	for r in v.results[:v.count] {
		if r == .Cancel {
			v.dismiss = .Cancel
		}
	}
	if help {
		set(v, .Help)
	}
}

@(private = "file")
press_ids :: proc(e: Message_Box_Events) -> [Message_Box_Result]yg.Event_Id {
	return {
		.Ok = e.press_ok,
		.Cancel = e.press_cancel,
		.Abort = e.press_abort,
		.Retry = e.press_retry,
		.Ignore = e.press_ignore,
		.Yes = e.press_yes,
		.No = e.press_no,
		.Try_Again = e.press_try_again,
		.Continue = e.press_continue,
		.Help = e.press_help,
	}
}

@(private = "file")
add_icon :: proc(
	body: ^yg.Widget,
	kind: Message_Box_Icon,
	loc: runtime.Source_Code_Location,
) {
	glyph: yg.Vector_Icon
	color := yg.Color_Role.Accent
	switch kind {
	case .None, .Info:
		glyph = MESSAGE_BOX_INFO_ICON
	case .Error:
		glyph, color = MESSAGE_BOX_ERROR_ICON, .Danger
	case .Question:
		glyph = MESSAGE_BOX_QUESTION_ICON
	case .Warning:
		glyph, color = MESSAGE_BOX_WARNING_ICON, .Warning
	}
	icon := part(body, "icon", loc)
	icon.rect = {0, 0, 40, 40}
	yg.widget_add_size(icon, yg.size_fixed(40, 40), loc)
	// holds the color of the icon
	yg.widget_add_text(icon, {color = color}, loc)
	yg.widget_add_icon(icon, glyph, {40, 1}, loc)
}

// The text and body of a resized box fill the card.
@(private = "file")
reflow :: proc(v: ^Message_View) {
	if v.reflowed {
		return
	}
	v.reflowed = true
	text := v.text.size
	text.max_width = nil
	text.width = {1, .Fraction}
	text.min_width = 1
	yg.widget_update(v.text, .Layout)
	body := v.body.size
	body.height = {1, .Fraction}
	body.min_height = 1
	yg.widget_update(v.body, .Layout)
}

@(private = "file")
choose :: proc(
	ui: ^yg.Ui,
	card: ^yg.Widget,
	v: ^Message_View,
	result: Message_Box_Result,
) {
	if result != .Help {
		dialog_close(ui, card)
		if yg.text_view_select(v.text.text_view, 0, 0) {
			yg.widget_update(v.text, .Visuals)
		}
	}
	emit(card, v.event, result)
}

@(private = "file")
copy_box :: proc(ui: ^yg.Ui, v: ^Message_View) {
	view := v.text.text_view
	if yg.text_view_has_selection(view) {
		yg.ui_set_clipboard(ui, yg.text_view_selected_text(view))
		return
	}
	b := strings.builder_make(context.temp_allocator)
	strings.write_string(&b, v.title)
	strings.write_string(&b, "\n\n")
	strings.write_string(&b, v.message)
	strings.write_string(&b, "\n\n")
	for r, i in v.results[:v.count] {
		if i > 0 {
			strings.write_string(&b, "  ")
		}
		strings.write_string(&b, CAPTIONS[r])
	}
	yg.ui_set_clipboard(ui, strings.to_string(b))
}

@(private = "file")
message_require_system :: proc(
	ui: ^yg.Ui,
	loc := #caller_location,
) -> ^Message_System {
	if s := yg.ui_find_system(ui, &MESSAGE_PROCS); s != nil {
		return (^Message_System)(s.data)
	}
	s := new(Message_System, ui.allocator, loc)
	s.allocator = ui.allocator
	s.procs = &MESSAGE_PROCS
	s.data = s
	s.phases = {.Capture}
	s.cancel = dialog_events(ui).cancel
	yg.event_set_register(ui, &s.events, "yoguilib.message_box", loc)
	yg.ui_register_system(ui, s, loc)
	return s
}

@(private = "file", rodata)
MESSAGE_VIEW := yg.Widget_View_Procs {
	destroy = proc(data: rawptr) {
		v := (^Message_View)(data)
		delete(v.title, v.allocator)
		delete(v.message, v.allocator)
		free(v, v.allocator)
	},
}

@(private = "file", rodata)
MESSAGE_PROCS := yg.Widget_System_Procs {
	handle_capture_event = proc(
		sys: ^yg.Widget_System,
		ev: yg.App_Event,
		ctx: ^yg.System_Context,
	) -> (
		result: yg.System_Event_Result,
	) {
		data, ok := ev.data.(yg.View_Data)
		if !ok {
			return
		}
		s := (^Message_System)(sys.data)
		e := &s.events
		ids := press_ids(e^)
		pressed: Maybe(Message_Box_Result)
		for id, r in ids {
			if id == data.id {
				pressed = r
			}
		}
		if pressed == nil &&
		   data.id != e.copy &&
		   data.id != e.resized &&
		   data.id != s.cancel {
			return
		}
		card: ^yg.Widget
		v: ^Message_View
		for w := yg.ui_widget(ctx.ui, data.widget);
		    w != nil && v == nil;
		    w = w.parent {
			card = w
			v = (^Message_View)(view_data(w, &MESSAGE_VIEW))
		}
		if v == nil {
			return
		}
		result = {true, true}
		// a second press may be queued behind the one which closed the box
		if !dialog_is_open(ctx.ui, card) {
			return
		}
		switch {
		case data.id == e.resized:
			reflow(v)
		case data.id == e.copy:
			copy_box(ctx.ui, v)
		case pressed != nil:
			button, _ := pressed.?
			choose(ctx.ui, card, v, button)
		case v.dismiss != nil:
			button, _ := v.dismiss.?
			choose(ctx.ui, card, v, button)
		}
		return
	},
	destroy = yg.system_free,
}
