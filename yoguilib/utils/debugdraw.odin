package utils

// Keyboard cycled debug draw overlays: off, then each target without and with
// hidden widgets. Alt+F12 by default. Draws only in debug builds.

import "core:slice"
import sdl "vendor:sdl3"

import yg ".."
import "../commands"

// The command set, registered with the prefix "yguilib.debugdraw".
Debug_Draw_Commands :: struct {
	cycle: commands.Command,
}

Debug_Target :: struct {
	// Borrowed.
	name:    string,
	// May return nil, meaning nothing to draw now.
	resolve: proc(data: rawptr) -> ^yg.Widget,
	data:    rawptr,
}

Debug_Draw_State :: struct {
	active:      bool,
	target:      int,
	draw_hidden: bool,
	// Empty when not `active`.
	name:        string,
}

// The zero value is Alt+F12 and the root widget as the only target, "all".
Debug_Draw_Options :: struct {
	// Only read by `debug_draw_controller_push`.
	shortcuts: []yg.Key_Chord,
	// Cloned.
	targets:   []Debug_Target,
	// Commits of these models resolve the targets again.
	watch:     []yg.Model_Slot_Id,
	// Called after each shortcut; may be nil.
	on_change: proc(data: rawptr, state: Debug_Draw_State),
	data:      rawptr,
}

Debug_Draw_Controller :: struct {
	using controller: yg.Controller,
	commands:         Debug_Draw_Commands,
	options:          Debug_Draw_Options,
	// 0 is off; `2i + 1` is target i, `2i + 2` is target i with hidden.
	mode:             int,
	// Widget with the overlay.
	applied:          yg.Widget_Handle,
	applied_hidden:   bool,
}

// The `Ui` owns the controller; push one only.
debug_draw_controller_push :: proc(
	ui: ^yg.Ui,
	options := Debug_Draw_Options{},
	loc := #caller_location,
) -> ^Debug_Draw_Controller {
	c := new(Debug_Draw_Controller, ui.allocator, loc)
	c.procs = &DEBUG_PROCS
	c.data = c
	c.options = options
	c.options.targets = slice.clone(options.targets, ui.allocator, loc)
	c.options.shortcuts = nil
	c.options.watch = nil
	reg := commands.registry_of(ui, loc)
	commands.register_set(
		reg,
		&c.commands,
		"yguilib.debugdraw",
		{{field = "cycle", label = "Cycle debug draw"}},
		loc,
	)
	bind_shortcuts(
		reg,
		c.commands.cycle.id,
		options.shortcuts,
		{key = sdl.K_F12, scancode = .F12, mods = sdl.KMOD_LALT},
	)
	yg.ui_push_controller(ui, c, loc)
	for slot in options.watch {
		yg.model_watch_controller(&ui.models, slot, c)
	}
	return c
}

debug_draw_state :: proc(c: ^Debug_Draw_Controller) -> Debug_Draw_State {
	if c.mode == 0 {
		return {}
	}
	i := (c.mode - 1) / 2
	name := "all"
	if len(c.options.targets) > 0 {
		name = c.options.targets[i].name
	}
	return {true, i, (c.mode - 1) % 2 == 1, name}
}

// Moves the overlay to the widget of the current target.
debug_draw_sync :: proc(c: ^Debug_Draw_Controller) {
	state := debug_draw_state(c)
	target: ^yg.Widget
	if state.active {
		if len(c.options.targets) == 0 {
			target = yg.ui_root(c.ui)
		} else {
			t := c.options.targets[state.target]
			target = t.resolve(t.data)
		}
	}
	if target != nil && target.releasing {
		target = nil
	}
	handle := target.handle if target != nil else yg.Widget_Handle{}
	if handle == c.applied &&
	   (target == nil || c.applied_hidden == state.draw_hidden) {
		return
	}
	if old := yg.ui_widget(c.ui, c.applied); old != nil {
		yg.widget_set_debug_draw(old, nil)
	}
	c.applied = handle
	c.applied_hidden = state.draw_hidden
	if target != nil {
		yg.widget_set_debug_draw(
			target,
			yg.Debug_Draw{recursive = true, draw_hidden = state.draw_hidden},
		)
	}
}

@(private = "file", rodata)
DEBUG_PROCS := yg.Controller_Procs {
	handle_event = proc(c: ^yg.Controller, ev: yg.App_Event) -> bool {
		self := (^Debug_Draw_Controller)(c.data)
		if !is_press(self.commands.cycle, ev) {
			return false
		}
		count := max(len(self.options.targets), 1)
		self.mode = (self.mode + 1) % (count * 2 + 1)
		when !ODIN_DEBUG {
			sdl.Log("yoguilib: debug draw needs a debug build")
		}
		if self.options.on_change != nil {
			self.options.on_change(self.options.data, debug_draw_state(self))
		}
		debug_draw_sync(self)
		return true
	},
	on_models_changed = proc(c: ^yg.Controller) {
		debug_draw_sync((^Debug_Draw_Controller)(c.data))
	},
	destroy = proc(c: ^yg.Controller) {
		self := (^Debug_Draw_Controller)(c.data)
		delete(self.options.targets, c.ui.allocator)
		free(c.data, c.ui.allocator)
	},
}
