package yoguilib

// Edits the focused `Text_Edit`: sessions, keys, clipboard shortcuts, text
// input, IME composition, mouse selection, model sync and caret blink.
//
// A session starts on focus and holds a draft of the model text. Enter or
// focus loss sends `edited_event`, Esc reverts; of the model only a changed
// text replaces the draft.
//
// While an enabled text edit is focused, text and IME events and every key
// down without Ctrl, Alt or Gui are consumed before the controllers, so that
// 1 key shortcuts do not fire while typing. F keys and Tab pass, as do Enter
// and Esc outside a session, and Enter after its commit in a dialog with a
// default button.

import "core:slice"
import "core:strings"
import sdl "vendor:sdl3"

// What a clipboard shortcut or menu item does.
Clipboard_Action :: enum u8 {
	None,
	Copy,
	Cut,
	Paste,
}

@(private = "file")
Drag_Mode :: enum u8 {
	Chars,
	Words,
	// Started by a triple click: everything stays selected.
	All,
}

@(private = "file")
Watched :: struct {
	widget: Widget_Handle,
	store:  ^Model_Store,
	slot:   Model_Slot_Id,
}

@(private = "file")
Text_Edit_System :: struct {
	using system: Widget_System,
	// The widget with a session.
	focused:      Widget_Handle,
	// Being drag selected.
	drag:         Widget_Handle,
	drag_mode:    u8,
	// Double clicked word, which a word drag extends.
	word:         Text_Range,
	// Of the last key event: mouse events carry none.
	key_mods:     sdl.Keymod,
	// SDL text input was started on the window.
	input_on:     bool,
	blink:        Timer_Id,
	watched:      [dynamic]Watched,
	// Texts of `edited` events which are still queued, oldest first.
	sent:         [dynamic]string,
}

ui_require_text_edit_system :: proc(ui: ^Ui, loc := #caller_location) {
	if ui_find_system(ui, &TEXT_EDIT_PROCS) != nil {
		return
	}
	s := new(Text_Edit_System, ui.allocator, loc)
	s.allocator = ui.allocator
	s.watched.allocator = ui.allocator
	s.sent.allocator = ui.allocator
	s.procs = &TEXT_EDIT_PROCS
	s.data = s
	s.phases = {.Capture, .Event, .Pre_Layout}
	ui_register_system(ui, s, loc)
}

// The selected part of an enabled text edit, else empty. Borrowed until the
// next change.
text_edit_selected_text :: proc(w: ^Widget) -> string {
	if !accepts_text(w) {
		return ""
	}
	draft := &w.text_edit.draft
	start, end := text_edit_state_selection(draft)
	return text_edit_state_text(draft)[start:end]
}

// Removes and returns the selection of an editable text edit.
text_edit_cut_selection :: proc(
	w: ^Widget,
	allocator := context.temp_allocator,
	loc := #caller_location,
) -> string {
	if !accepts_text(w) || w.text_edit.read_only {
		return ""
	}
	s := text_edit_system(w.ui)
	poll_focus(s)
	te := w.text_edit
	if !text_edit_state_has_selection(&te.draft) {
		return ""
	}
	before := snapshot(s)
	ensure_session_draft(te)
	// a draft taken from the model just now has the model's selection
	if !text_edit_state_has_selection(&te.draft) {
		return ""
	}
	removed := strings.clone(text_edit_selected_text(w), allocator, loc)
	text_edit_state_delete_backward(&te.draft)
	finish_external_edit(s, w, before)
	return removed
}

// Inserts `text` at the caret of an editable text edit, replacing the
// selection.
text_edit_paste :: proc(w: ^Widget, text: string) {
	if len(text) == 0 || !accepts_text(w) || w.text_edit.read_only {
		return
	}
	s := text_edit_system(w.ui)
	poll_focus(s)
	before := snapshot(s)
	ensure_session_draft(w.text_edit)
	text_edit_state_insert(&w.text_edit.draft, text)
	finish_external_edit(s, w, before)
}

// True if the text changed.
text_edit_apply_clipboard :: proc(
	w: ^Widget,
	action: Clipboard_Action,
) -> bool {
	if !accepts_text(w) {
		return false
	}
	switch action {
	case .None:
	case .Copy:
		if selected := text_edit_selected_text(w); selected != "" {
			ui_set_clipboard(w.ui, selected)
		}
	case .Cut:
		if removed := text_edit_cut_selection(w); removed != "" {
			ui_set_clipboard(w.ui, removed)
			return true
		}
	case .Paste:
		clip := ui_clipboard(w.ui)
		if clip != "" && !w.text_edit.read_only {
			text_edit_paste(w, clip)
			return true
		}
	}
	return false
}

@(private = "file")
text_edit_system :: proc(ui: ^Ui) -> ^Text_Edit_System {
	ui_require_text_edit_system(ui)
	return (^Text_Edit_System)(ui_find_system(ui, &TEXT_EDIT_PROCS).data)
}

@(private = "file")
accepts_text :: proc(w: ^Widget) -> bool {
	return(
		w != nil &&
		!w.releasing &&
		w.text_edit != nil &&
		widget_is_enabled(w) \
	)
}

// The widget with the session, or nil.
@(private = "file")
focused_edit :: proc(s: ^Text_Edit_System) -> ^Widget {
	w := ui_widget(s.ui, s.focused)
	return w if w != nil && w.text_edit != nil else nil
}

@(private = "file")
ensure_session_draft :: proc(te: ^Text_Edit) {
	if !te.editing {
		text_edit_reset_draft(te)
		te.editing = true
	}
}

// Starts or ends sessions when the focused text edit changed; true if one
// started.
@(private = "file")
poll_focus :: proc(s: ^Text_Edit_System) -> (started: bool) {
	cur := ui_focused_widget(s.ui)
	if !accepts_text(cur) {
		cur = nil
	}
	handle := cur.handle if cur != nil else Widget_Handle{}
	if handle == s.focused {
		if cur != nil {
			start_text_input(s)
		}
		return false
	}
	if s.focused != {} {
		lose_focus(s)
	}
	if cur != nil {
		s.focused = handle
		cur.text_edit.has_focus = true
		start_text_input(s)
		begin_session(s, cur)
		if cur.text_edit.select_on_focus {
			text_edit_state_select_all(&cur.text_edit.draft)
			refresh(s, cur)
			publish_caret_change(s, {})
		}
		return true
	}
	return false
}

@(private = "file")
lose_focus :: proc(s: ^Text_Edit_System) {
	w := focused_edit(s)
	s.focused = {}
	end_drag(s)
	if w != nil {
		w.text_edit.has_focus = false
		if w.text_edit.editing {
			commit(s, w)
		} else {
			end_session(s, w)
		}
	}
	system_stop_timer(s, &s.blink)
	stop_text_input(s)
}

@(private = "file")
start_text_input :: proc(s: ^Text_Edit_System) {
	if !s.input_on && s.ui.window.handle != nil {
		s.input_on = true
		window_start_text_input(&s.ui.window)
	}
}

@(private = "file")
stop_text_input :: proc(s: ^Text_Edit_System) {
	if s.input_on && s.ui.window.handle != nil {
		window_stop_text_input(&s.ui.window)
	}
	s.input_on = false
}

@(private = "file")
begin_session :: proc(s: ^Text_Edit_System, w: ^Widget) {
	te := w.text_edit
	text_edit_reset_draft(te)
	te.editing = true
	clear(&te.preedit)
	after_edit(s, w)
}

// Ends the session and shows the model again.
@(private = "file")
end_session :: proc(s: ^Text_Edit_System, w: ^Widget) {
	te := w.text_edit
	te.editing = false
	te.caret_on = false
	clear(&te.preedit)
	system_stop_timer(s, &s.blink)
	text_edit_reset_draft(te)
	refresh(s, w)
}

@(private = "file")
commit :: proc(s: ^Text_Edit_System, w: ^Widget) {
	te := w.text_edit
	if !te.read_only && te.edited_event != 0 {
		text := strings.clone(text_edit_state_text(&te.draft), s.allocator)
		append(&s.sent, text)
		start, end := text_edit_state_selection(&te.draft)
		ui_pass_view_event(
			s.ui,
			w,
			te.edited_event,
			payload_make(Text_Edit_Payload{text, te.draft.cursor, start, end}),
		)
		// queued behind the event: then its text can be freed
		system_post_event(s, w.handle, 0)
	}
	end_session(s, w)
}

@(private = "file")
restart_blink :: proc(s: ^Text_Edit_System, te: ^Text_Edit) {
	system_stop_timer(s, &s.blink)
	ms := te.style.blink_ms if te.style.blink_ms > 0 else 530
	s.blink = system_start_timer(s, int(ms), .Repeat)
	te.caret_on = true
}

// Shows the caret and refreshes the widget.
@(private = "file")
after_edit :: proc(s: ^Text_Edit_System, w: ^Widget) {
	restart_blink(s, w.text_edit)
	refresh(s, w)
}

// Scrolls to the caret, moves the IME area and redraws.
@(private = "file")
refresh :: proc(s: ^Text_Edit_System, w: ^Widget) {
	te := w.text_edit
	r := s.ui.window.renderer
	content := widget_content_area(w)
	text_edit_layout_caret(te, r, content.width)
	if w.handle == s.focused && s.input_on && s.ui.window.handle != nil {
		abs := widget_window_rect(w)
		window_set_text_input_area(
			&s.ui.window,
			{
				abs.x + content.x,
				abs.y + content.y,
				content.width,
				content.height,
			},
			text_edit_caret_x(te, r),
		)
	}
	widget_update(w, .Visuals)
}

@(private = "file")
finish_external_edit :: proc(
	s: ^Text_Edit_System,
	w: ^Widget,
	before: Snapshot,
) {
	clear(&w.text_edit.preedit)
	restart_blink(s, w.text_edit)
	refresh(s, w)
	publish_caret_change(s, before)
}

// Cursor and selection of the focused edit before an input.
@(private = "file")
Snapshot :: struct {
	widget:             Widget_Handle,
	cursor, start, end: int,
}

@(private = "file")
snapshot :: proc(s: ^Text_Edit_System) -> Snapshot {
	w := focused_edit(s)
	if w == nil {
		return {}
	}
	draft := &w.text_edit.draft
	start, end := text_edit_state_selection(draft)
	return {w.handle, draft.cursor, start, end}
}

// Stores a moved cursor in the model, so that a later paste knows where to
// insert, and sends `selection_event` if the selection changed.
@(private = "file")
publish_caret_change :: proc(s: ^Text_Edit_System, before: Snapshot) {
	w := focused_edit(s)
	if w == nil || !w.text_edit.editing {
		return
	}
	te := w.text_edit
	now := snapshot(s)
	if handle_is_alive(te.model) && handle_get(te.model).cursor != now.cursor {
		handle_edit(te.model).cursor = now.cursor
		handle_commit(te.model)
	}
	had := before.widget == now.widget && before.start != before.end
	has := now.start != now.end
	moved := before.start != now.start || before.end != now.end
	if (had != has || (has && moved)) && te.selection_event != 0 {
		ui_pass_view_event(
			s.ui,
			w,
			te.selection_event,
			payload_make(Text_Selection{now.cursor, now.start, now.end}),
		)
	}
}

@(private = "file")
watch_widget :: proc(s: ^Text_Edit_System, w: ^Widget) {
	h := w.text_edit.model
	if h.store == nil || !handle_is_alive(h) {
		return
	}
	entry := Watched{w.handle, h.store, h.slot}
	if slice.contains(s.watched[:], entry) {
		return
	}
	unwatch_widget(s, w.handle)
	append(&s.watched, entry)
	model_watch_system(h.store, h.slot, s)
}

@(private = "file")
unwatch_widget :: proc(s: ^Text_Edit_System, handle: Widget_Handle) {
	for e, i in s.watched {
		if e.widget != handle {
			continue
		}
		ordered_remove(&s.watched, i)
		for other in s.watched {
			if other.store == e.store && other.slot == e.slot {
				return
			}
		}
		if model_store_is_alive(e.store, e.slot) {
			model_unwatch_system(e.store, e.slot, s)
		}
		return
	}
}

// Shows a new model version; during a session only a changed model text
// replaces the draft.
@(private = "file")
sync_model :: proc(s: ^Text_Edit_System, w: ^Widget) {
	te := w.text_edit
	if !handle_is_alive(te.model) {
		return
	}
	m := handle_get(te.model)
	version := model_version(m)
	if version == te.seen {
		return
	}
	te.seen = version
	if te.editing && m.text == string(te.synced[:]) {
		return
	}
	text_edit_reset_draft(te)
	refresh(s, w)
}

@(private = "file")
clipboard_action :: proc(k: Key_Data) -> Clipboard_Action {
	ctrl := k.mod & sdl.KMOD_CTRL != {}
	shift := k.mod & sdl.KMOD_SHIFT != {}
	if k.mod & (sdl.KMOD_ALT | sdl.KMOD_GUI) != {} || ctrl == shift {
		return .None
	}
	insert := k.key == sdl.K_INSERT || k.scancode == .INSERT
	if ctrl {
		switch {
		case k.key == sdl.K_C || insert:
			return .Copy
		case k.key == sdl.K_X:
			return .Cut
		case k.key == sdl.K_V:
			return .Paste
		}
	} else if insert {
		return .Paste
	} else if k.key == sdl.K_DELETE || k.scancode == .DELETE {
		return .Cut
	}
	return .None
}

// True for a key which a focused text edit swallows though it did nothing.
@(private = "file")
captures_key :: proc(k: Key_Data, editing: bool) -> bool {
	if k.mod & (sdl.KMOD_CTRL | sdl.KMOD_ALT | sdl.KMOD_GUI) != {} ||
	   k.key == sdl.K_TAB ||
	   k.scancode == .TAB ||
	   (k.key >= sdl.K_F1 && k.key <= sdl.K_F12) ||
	   (k.key >= sdl.K_F13 && k.key <= sdl.K_F24) ||
	   (k.scancode >= .F1 && k.scancode <= .F12) ||
	   (k.scancode >= .F13 && k.scancode <= .F24) {
		return false
	}
	return editing || !(is_enter_key(k) || is_escape_key(k))
}

@(private = "file")
is_escape_key :: proc(k: Key_Data) -> bool {
	return k.key == sdl.K_ESCAPE || k.scancode == .ESCAPE
}

@(private = "file")
Edit_Key :: enum u8 {
	None,
	Left,
	Right,
	Home,
	End,
	Backspace,
	Delete,
	Select_All,
}

@(private = "file")
edit_key :: proc(k: Key_Data, ctrl: bool) -> Edit_Key {
	switch {
	case k.key == sdl.K_LEFT || k.scancode == .LEFT:
		return .Left
	case k.key == sdl.K_RIGHT || k.scancode == .RIGHT:
		return .Right
	case k.key == sdl.K_HOME || k.scancode == .HOME:
		return .Home
	case k.key == sdl.K_END || k.scancode == .END:
		return .End
	case k.key == sdl.K_BACKSPACE || k.scancode == .BACKSPACE:
		return .Backspace
	case k.key == sdl.K_DELETE || k.scancode == .DELETE:
		return .Delete
	// letters by key code only: the shortcut follows the layout
	case ctrl && k.key == sdl.K_A:
		return .Select_All
	}
	return .None
}

// `ctrl` moves and deletes by words.
@(private = "file")
apply_edit_key :: proc(
	st: ^Text_Edit_State,
	key: Edit_Key,
	ctrl, extend: bool,
) {
	switch key {
	case .None:
	case .Left:
		if ctrl {
			text_edit_state_move_word_left(st, extend)
		} else {
			text_edit_state_move_left(st, extend)
		}
	case .Right:
		if ctrl {
			text_edit_state_move_word_right(st, extend)
		} else {
			text_edit_state_move_right(st, extend)
		}
	case .Home:
		text_edit_state_move_home(st, extend)
	case .End:
		text_edit_state_move_end(st, extend)
	case .Backspace:
		if ctrl {
			text_edit_state_delete_word_backward(st)
		} else {
			text_edit_state_delete_backward(st)
		}
	case .Delete:
		if ctrl {
			text_edit_state_delete_word_forward(st)
		} else {
			text_edit_state_delete_forward(st)
		}
	case .Select_All:
		text_edit_state_select_all(st)
	}
}

// True if consumed.
@(private = "file")
key_down :: proc(s: ^Text_Edit_System, w: ^Widget, k: Key_Data) -> bool {
	if k.mod & (sdl.KMOD_ALT | sdl.KMOD_GUI) != {} {
		return false
	}
	te := w.text_edit
	ctrl := k.mod & sdl.KMOD_CTRL != {}
	if is_enter_key(k) || is_escape_key(k) {
		if ctrl || !te.editing {
			return false
		}
		if is_enter_key(k) {
			commit(s, w)
			// the default button is pressed next
			return ui_default_button(s.ui) == nil
		}
		end_session(s, w)
		return true
	}
	key := edit_key(k, ctrl)
	if key == .None {
		return false
	}
	if !te.editing {
		begin_session(s, w)
	}
	if te.read_only && (key == .Backspace || key == .Delete) {
		return true
	}
	apply_edit_key(&te.draft, key, ctrl, k.mod & sdl.KMOD_SHIFT != {})
	after_edit(s, w)
	return true
}

@(private = "file")
text_input :: proc(s: ^Text_Edit_System, w: ^Widget, text: string) {
	te := w.text_edit
	if te.read_only {
		return
	}
	if !te.editing {
		begin_session(s, w)
	}
	text_edit_state_insert(&te.draft, text)
	clear(&te.preedit)
	after_edit(s, w)
}

@(private = "file")
text_editing :: proc(s: ^Text_Edit_System, w: ^Widget, text: string) {
	te := w.text_edit
	if te.read_only || (!te.editing && len(text) == 0) {
		return
	}
	if !te.editing {
		begin_session(s, w)
	}
	clear(&te.preedit)
	append_string(&te.preedit, text)
	after_edit(s, w)
}

// The text index nearest to the window `x`; outside the content it lies in
// the hidden text, so that the caret scrolls into view.
@(private = "file")
index_at :: proc(s: ^Text_Edit_System, w: ^Widget, x: f32) -> int {
	te := w.text_edit
	content := widget_content_area(w)
	text_edit_layout_caret(te, s.ui.window.renderer, content.width)
	left := widget_window_rect(w).x + content.x + w.content_offset.x
	return caret_offsets_index(&te.offsets, x - left + te.scroll_x)
}

@(private = "file")
mouse_down :: proc(
	s: ^Text_Edit_System,
	w: ^Widget,
	m: Mouse_Button_Data,
	focused_now: bool,
) {
	te := w.text_edit
	// the press which focuses keeps everything selected
	if focused_now && te.select_on_focus {
		s.drag = w.handle
		s.drag_mode = u8(Drag_Mode.All)
		return
	}
	if !te.editing {
		begin_session(s, w)
	}
	index := index_at(s, w, m.x)
	s.drag = w.handle
	switch {
	case m.clicks >= 3:
		text_edit_state_select_all(&te.draft)
		s.drag_mode = u8(Drag_Mode.All)
	case m.clicks == 2:
		text_edit_state_select_word(&te.draft, index)
		s.word = {te.draft.anchor, te.draft.cursor}
		s.drag_mode = u8(Drag_Mode.Words)
	case:
		extend := s.key_mods & sdl.KMOD_SHIFT != {}
		text_edit_state_move_to(&te.draft, index, extend)
		s.drag_mode = u8(Drag_Mode.Chars)
	}
	after_edit(s, w)
}

// True while dragging.
@(private = "file")
mouse_motion :: proc(s: ^Text_Edit_System, m: Mouse_Motion_Data) -> bool {
	if s.drag == {} {
		return false
	}
	w := focused_edit(s)
	if w == nil || s.drag != s.focused || .LEFT not_in m.state {
		// focus moved, the edit got disabled or the release was missed
		end_drag(s)
		return false
	}
	te := w.text_edit
	mode := Drag_Mode(s.drag_mode)
	if !te.editing || mode == .All {
		return true
	}
	index := index_at(s, w, m.x)
	if mode == .Words {
		word := text_word_range(text_edit_state_text(&te.draft), index)
		// whole words from the double clicked one
		anchor, cursor := s.word.start, s.word.end
		if word.start < s.word.start {
			anchor, cursor = s.word.end, word.start
		} else if word.end > s.word.end {
			cursor = word.end
		}
		te.draft.anchor, te.draft.cursor = anchor, cursor
	} else {
		text_edit_state_move_to(&te.draft, index, true)
	}
	after_edit(s, w)
	return true
}

@(private = "file")
end_drag :: proc(s: ^Text_Edit_System) {
	s.drag = {}
}

@(private = "file", rodata)
TEXT_EDIT_PROCS := Widget_System_Procs {
	handle_capture_event = proc(
		sys: ^Widget_System,
		ev: App_Event,
		ctx: ^System_Context,
	) -> (
		result: System_Event_Result,
	) {
		s := (^Text_Edit_System)(sys.data)
		poll_focus(s)
		k, is_key := ev.data.(Key_Data)
		if is_key {
			s.key_mods = k.mod
		}
		w := focused_edit(s)
		if w == nil {
			return
		}
		if is_key && k.down {
			action := clipboard_action(k)
			scope := focus_scope_root(ctx.root)
			in_scope :=
				ctx.root == nil ||
				(scope != nil && (w == scope || widget_is_child_of(w, scope)))
			if action != .None && in_scope {
				// a repeat is consumed without doing anything
				if !k.repeat {
					result.request_pipeline_pass = text_edit_apply_clipboard(
						w,
						action,
					)
				}
				result.consumed = true
				return
			}
		}
		before := snapshot(s)
		#partial switch v in ev.data {
		case Key_Data:
			if v.down {
				result.consumed =
					key_down(s, w, v) || captures_key(v, w.text_edit.editing)
			}
		case Text_Input_Data:
			text_input(s, w, v.text)
			result.consumed = true
		case Text_Editing_Data:
			text_editing(s, w, v.text)
			result.consumed = true
		}
		if result.consumed {
			publish_caret_change(s, before)
		}
		return
	},
	handle_event = proc(
		sys: ^Widget_System,
		ev: App_Event,
		ctx: ^System_Context,
	) -> (
		result: System_Event_Result,
	) {
		s := (^Text_Edit_System)(sys.data)
		// the focus system has just focused the hit edit
		focused_now := poll_focus(s)
		before := snapshot(s)
		#partial switch v in ev.data {
		case Mouse_Button_Data:
			if v.button != 1 {
				return
			}
			if !v.down {
				result.consumed = s.drag != {}
				end_drag(s)
				break
			}
			// the focus system has focused the hit edit already
			i := visible_widgets_hit_test(ctx.visible, {v.x, v.y})
			w := focused_edit(s)
			if i >= 0 && w != nil && ctx.visible[i].widget == w {
				mouse_down(s, w, v, focused_now)
				result.consumed = true
			}
		case Mouse_Motion_Data:
			result.consumed = mouse_motion(s, v)
		}
		if result.consumed {
			publish_caret_change(s, before)
		}
		return
	},
	handle_system_event = proc(
		sys: ^Widget_System,
		data: System_Data,
		ctx: ^System_Context,
	) -> (
		result: System_Event_Result,
	) {
		s := (^Text_Edit_System)(sys.data)
		if len(s.sent) > 0 {
			delete(s.sent[0], s.allocator)
			ordered_remove(&s.sent, 0)
		}
		return
	},
	on_models_changed = proc(
		sys: ^Widget_System,
		ctx: ^System_Context,
	) -> bool {
		s := (^Text_Edit_System)(sys.data)
		if w := focused_edit(s); w != nil {
			sync_model(s, w)
		}
		for e in s.watched {
			w := ui_widget(s.ui, e.widget)
			if e.widget != s.focused && w != nil && w.text_edit != nil {
				sync_model(s, w)
			}
		}
		return false
	},
	pre_layout = proc(sys: ^Widget_System, ctx: ^System_Context) {
		s := (^Text_Edit_System)(sys.data)
		poll_focus(s)
		if w := focused_edit(s); w != nil {
			watch_widget(s, w)
			sync_model(s, w)
		}
		for v in ctx.unclipped {
			w := v.widget
			if w.text_edit != nil && w.handle != s.focused {
				watch_widget(s, w)
				sync_model(s, w)
			}
		}
	},
	on_timer = proc(
		sys: ^Widget_System,
		ctx: ^System_Context,
		id: Timer_Id,
		dt: f32,
	) {
		s := (^Text_Edit_System)(sys.data)
		if id != s.blink {
			return
		}
		w := focused_edit(s)
		if w == nil || !w.text_edit.editing {
			system_stop_timer(s, &s.blink)
			return
		}
		w.text_edit.caret_on = !w.text_edit.caret_on
		widget_update(w, .Visuals)
	},
	on_widget_released = proc(sys: ^Widget_System, w: ^Widget) {
		s := (^Text_Edit_System)(sys.data)
		unwatch_widget(s, w.handle)
		if s.drag == w.handle {
			end_drag(s)
		}
		if s.focused != w.handle {
			return
		}
		// no event for a released widget
		if te := w.text_edit; te != nil {
			te.editing = false
			te.has_focus = false
			clear(&te.preedit)
		}
		s.focused = {}
		system_stop_timer(s, &s.blink)
		stop_text_input(s)
	},
	on_window_closed = proc(sys: ^Widget_System, window: ^Window) {
		s := (^Text_Edit_System)(sys.data)
		stop_text_input(s)
		end_drag(s)
	},
	on_unregister = proc(sys: ^Widget_System) {
		stop_text_input((^Text_Edit_System)(sys.data))
	},
	destroy = proc(sys: ^Widget_System) {
		s := (^Text_Edit_System)(sys.data)
		for text in s.sent {
			delete(text, s.allocator)
		}
		delete(s.sent)
		delete(s.watched)
		system_free(s)
	},
}
