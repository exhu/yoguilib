package utils

// Keyboard stepped UI scaling in percent, on top of the display scaling:
// Ctrl+= (or Ctrl++) enlarges, Ctrl+- shrinks and Ctrl+0 resets. Saving the
// setting is up to the application.

import "base:runtime"

import yg ".."
import "../commands"

DEFAULT_UI_SCALE :: 100
MIN_UI_SCALE :: 50
MAX_UI_SCALE :: 400

// The command set, registered with the prefix "yguilib.uiscale".
Ui_Scale_Commands :: struct {
	up, down, reset: commands.Command,
}

Ui_Scale_Controller :: struct {
	using controller: yg.Controller,
	commands:         Ui_Scale_Commands,
	percent:          int,
	// Called after each change; may be nil.
	on_change:        proc(data: rawptr, percent: int),
	on_change_data:   rawptr,
}

ui_scale_clamp :: proc(percent: int) -> int {
	return clamp(percent, MIN_UI_SCALE, MAX_UI_SCALE)
}

// The step next to `percent`, larger for a positive `direction`.
ui_scale_step :: proc(percent, direction: int) -> int {
	steps := [?]int {
		MIN_UI_SCALE,
		67,
		75,
		80,
		90,
		DEFAULT_UI_SCALE,
		110,
		125,
		150,
		175,
		200,
		250,
		300,
		MAX_UI_SCALE,
	}
	if direction > 0 {
		for step in steps {
			if step > percent {
				return step
			}
		}
		return MAX_UI_SCALE
	}
	#reverse for step in steps {
		if step < percent {
			return step
		}
	}
	return MIN_UI_SCALE
}

// Registers the commands and, while none has a binding, their default keys.
// For using the commands before the controller is pushed; again is harmless.
ui_scale_register_commands :: proc(
	ui: ^yg.Ui,
	loc := #caller_location,
) -> (
	set: Ui_Scale_Commands,
) {
	reg := commands.registry_of(ui, loc)
	commands.register_set(
		reg,
		&set,
		"yguilib.uiscale",
		{
			{field = "up", label = "Enlarge UI"},
			{field = "down", label = "Shrink UI"},
			{field = "reset", label = "Reset UI scale"},
		},
		loc,
	)
	if len(commands.bindings(reg, set.up.id)) == 0 &&
	   len(commands.bindings(reg, set.down.id)) == 0 &&
	   len(commands.bindings(reg, set.reset.id)) == 0 {
		// not `bind_defaults`: that links the JSON parser into every program
		bind_default_keys(reg, set, loc)
	}
	return
}

@(private = "file")
bind_default_keys :: proc(
	reg: ^commands.Registry,
	set: Ui_Scale_Commands,
	loc: runtime.Source_Code_Location,
) {
	// as the JSON form of the bindings writes them
	keys := [?]struct {
		command: commands.Command,
		name:    string,
		repeat:  bool,
	} {
		{set.up, "Ctrl+=", true},
		{set.up, "Ctrl+Shift+=", true},
		{set.up, "Ctrl++", true},
		{set.up, "Ctrl+Keypad +", true},
		{set.down, "Ctrl+-", true},
		{set.down, "Ctrl+Keypad -", true},
		{set.reset, "Ctrl+0", false},
		{set.reset, "Ctrl+Keypad 0", false},
	}
	for k in keys {
		chord, ok := yg.key_chord_from_name(k.name)
		assert(ok, "invalid default key binding", loc)
		commands.bind(
			reg,
			{
				trigger = chord,
				command = k.command.id,
				context_name = yg.GLOBAL_INPUT_CONTEXT,
				repeat = k.repeat,
			},
			loc,
		)
	}
}

// Applies `percent` (0 is the default) and pushes the controller, which the
// `Ui` owns; push one only.
ui_scale_controller_push :: proc(
	ui: ^yg.Ui,
	percent := 0,
	on_change: proc(data: rawptr, percent: int) = nil,
	on_change_data: rawptr = nil,
	loc := #caller_location,
) -> ^Ui_Scale_Controller {
	c := new(Ui_Scale_Controller, ui.allocator, loc)
	c.procs = &UI_SCALE_PROCS
	c.data = c
	c.commands = ui_scale_register_commands(ui, loc)
	c.percent = ui_scale_clamp(percent if percent != 0 else DEFAULT_UI_SCALE)
	c.on_change = on_change
	c.on_change_data = on_change_data
	yg.ui_set_units_scaling(ui, f32(c.percent) / 100)
	yg.ui_push_controller(ui, c, loc)
	return c
}

ui_scale_set :: proc(c: ^Ui_Scale_Controller, percent: int) {
	clamped := ui_scale_clamp(percent)
	if c.percent == clamped {
		return
	}
	c.percent = clamped
	yg.ui_set_units_scaling(c.ui, f32(clamped) / 100)
	if c.on_change != nil {
		c.on_change(c.on_change_data, clamped)
	}
}

@(private = "file", rodata)
UI_SCALE_PROCS := yg.Controller_Procs {
	handle_event = proc(c: ^yg.Controller, ev: yg.App_Event) -> bool {
		self := (^Ui_Scale_Controller)(c.data)
		set := self.commands
		percent: int
		switch {
		case is_press(set.up, ev):
			percent = ui_scale_step(self.percent, 1)
		case is_press(set.down, ev):
			percent = ui_scale_step(self.percent, -1)
		case is_press(set.reset, ev):
			percent = DEFAULT_UI_SCALE
		case:
			return false
		}
		ui_scale_set(self, percent)
		return true
	},
	destroy = proc(c: ^yg.Controller) {
		free(c.data, c.ui.allocator)
	},
}
