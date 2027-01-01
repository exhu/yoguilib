package yoguilib

// The stack of input contexts which scopes key bindings, and the model of
// the input mode. Main thread only.

// Evaluated last and never blocked; must not be pushed.
GLOBAL_INPUT_CONTEXT :: "global"
// At the bottom of every stack.
MAIN_INPUT_CONTEXT :: "main"
// While a modal dialog is open.
DIALOG_INPUT_CONTEXT :: "dialog"
// While a viewport has captured the input.
CAPTURED_INPUT_CONTEXT :: "captured"

MAX_INPUT_CONTEXTS :: 16

Input_Context :: struct {
	// Borrowed.
	name:         string,
	// The contexts below are inactive.
	blocks_lower: bool,
}

// Bottom to top; entry 0 is `MAIN_INPUT_CONTEXT` once initialized.
Input_Contexts :: struct {
	entries: [MAX_INPUT_CONTEXTS]Input_Context,
	count:   int,
}

Input_Mode :: enum u8 {
	Normal,
	Widget_Focus,
	Modal_Dialog,
	Captured_Viewport,
}

// A system model of the `Ui` (`ui.input_state`).
Input_State_Model :: struct {
	using model: Model,
	state:       Input_State,
}

Input_State :: struct {
	mode:         Input_Mode,
	contexts:     Input_Contexts,
	has_blocking: bool,
	captured:     bool,
	has_focus:    bool,
}

input_contexts_init :: proc(s: ^Input_Contexts) {
	s^ = {}
	s.entries[0] = {
		name = MAIN_INPUT_CONTEXT,
	}
	s.count = 1
}

input_contexts_push :: proc(
	s: ^Input_Contexts,
	name: string,
	blocks_lower: bool,
	loc := #caller_location,
) {
	assert(name != "", "input context name must not be empty", loc)
	assert(name != GLOBAL_INPUT_CONTEXT, "the global one is implicit", loc)
	assert(s.count < MAX_INPUT_CONTEXTS, "too many input contexts", loc)
	s.entries[s.count] = {name, blocks_lower}
	s.count += 1
}

// Removes the topmost entry of `name`; the base one stays.
input_contexts_pop :: proc(s: ^Input_Contexts, name: string) -> bool {
	#reverse for e, i in s.entries[:s.count] {
		if e.name == name {
			if i == 0 {
				return false
			}
			copy(s.entries[i:], s.entries[i + 1:s.count])
			s.count -= 1
			s.entries[s.count] = {}
			return true
		}
	}
	return false
}

// `name` is on the stack, or global.
input_contexts_has :: proc(s: ^Input_Contexts, name: string) -> bool {
	for e in s.entries[:s.count] {
		if e.name == name {
			return true
		}
	}
	return name == GLOBAL_INPUT_CONTEXT
}

// The active context names, highest priority first, without duplicates and
// ending with the global one, in `out`.
input_contexts_active :: proc(
	s: ^Input_Contexts,
	out: ^[MAX_INPUT_CONTEXTS + 1]string,
) -> []string {
	n := 0
	add :: proc(out: []string, n: ^int, name: string) {
		for other in out[:n^] {
			if other == name {
				return
			}
		}
		out[n^] = name
		n^ += 1
	}
	#reverse for e in s.entries[:s.count] {
		add(out[:], &n, e.name)
		if e.blocks_lower {
			break
		}
	}
	add(out[:], &n, GLOBAL_INPUT_CONTEXT)
	return out[:n]
}

ui_push_input_context :: proc(
	ui: ^Ui,
	name: string,
	blocks_lower := false,
	loc := #caller_location,
) {
	input_contexts_push(&ui.input_contexts, name, blocks_lower, loc)
	ui_sync_input_state(ui)
}

ui_pop_input_context :: proc(ui: ^Ui, name: string) -> bool {
	popped := input_contexts_pop(&ui.input_contexts, name)
	ui_sync_input_state(ui)
	return popped
}

// Commits `ui.input_state` if it changed.
ui_sync_input_state :: proc(ui: ^Ui) {
	if ui.models.in_present {
		return
	}
	state := Input_State {
		contexts  = ui.input_contexts,
		captured  = ui_widget(ui, ui.captured) != nil,
		has_focus = ui_widget(ui, ui.focused) != nil,
	}
	for e in state.contexts.entries[:state.contexts.count] {
		state.has_blocking |= e.blocks_lower
	}
	switch {
	case state.captured:
		state.mode = .Captured_Viewport
	case input_contexts_has(&ui.input_contexts, DIALOG_INPUT_CONTEXT):
		state.mode = .Modal_Dialog
	case state.has_focus:
		state.mode = .Widget_Focus
	}
	if ui.input_state.state == state {
		return
	}
	model_edit(&ui.input_state)
	ui.input_state.state = state
	model_commit(&ui.input_state)
}
