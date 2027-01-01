package main

import yg "../../yoguilib"

// Cycles the text color when the button is pressed.
Hello_Controller :: struct {
	using controller: yg.Controller,
	view:             ^Hello_View,
	model:            yg.Model_Handle(Hello_Model),
}

hello_controller_init :: proc(
	c: ^Hello_Controller,
	view: ^Hello_View,
	model: yg.Model_Handle(Hello_Model),
) {
	c.procs = &HELLO_PROCS
	c.data = c
	c.view = view
	c.model = model
}

@(private = "file", rodata)
HELLO_PROCS := yg.Controller_Procs {
	handle_event = proc(c: ^yg.Controller, ev: yg.App_Event) -> bool {
		self := (^Hello_Controller)(c.data)
		data, ok := ev.data.(yg.View_Data)
		if !ok || data.id != self.view.events.cycle_color {
			return false
		}
		m := yg.handle_edit(self.model)
		m.color_index = (m.color_index + 1) % len(HELLO_TEXT_PALETTE)
		yg.handle_commit(self.model)
		return true
	},
}
