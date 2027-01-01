package main

// The shell: header tabs, page switcher, status bar, global commands and the
// debug tools.

import "base:runtime"
import "core:fmt"
import sdl "vendor:sdl3"

import yg "../../yoguilib"
import "../../yoguilib/commands"
import "../../yoguilib/controls"
import "../../yoguilib/utils"

// Shared global state.
Demo_Model :: struct {
	using model: yg.Model,
	// Index in `PAGES`.
	page:        int,
	// Debug draw mode, cycled with Alt+F12; a literal.
	debug_label: string,
	quit:        bool,
	status:      [256]u8,
	status_len:  int,
}

demo_status :: proc(m: ^Demo_Model) -> string {
	return string(m.status[:m.status_len])
}

// Registered with the prefix "guidemo.shell".
Demo_Events :: struct {
	header_tab: yg.View_Event(controls.Tab_Index),
}

// Registered with the prefix "guidemo.cmd".
Demo_Commands :: struct {
	quit:         commands.Command,
	toggle_theme: commands.Command,
	toggle_look:  commands.Command,
	// The keys 1 to 9 and 0, see `demo_page_command`.
	page1, page2, page3, page4, page5:  commands.Command,
	page6, page7, page8, page9, page10: commands.Command,
}

PAGE_KEY_COUNT :: 10

demo_page_command :: proc(c: ^Demo_Commands, index: int) -> commands.Command {
	assert(index >= 0 && index < PAGE_KEY_COUNT)
	return ([^]commands.Command)(&c.page1)[index]
}

// The built demo. Must not be moved; destroy it after the `Ui`.
Demo :: struct {
	using controller: yg.Controller,
	allocator:        runtime.Allocator,
	events:           Demo_Events,
	commands:         Demo_Commands,
	model:            yg.Model_Handle(Demo_Model),
	tabs:             yg.Model_Handle(controls.Tabs_Model),
	switcher:         yg.Model_Handle(yg.Switcher_Model),
	root, content:    ^yg.Widget,
	header, pages:    ^yg.Widget,
	tab_control:      ^yg.Widget,
	status_label:     ^yg.Widget,
	hint_label:       ^yg.Widget,
	page_roots:       [PAGE_COUNT]^yg.Widget,
	page_states:      [PAGE_COUNT]rawptr,
	// Borrowed by the header tabs.
	tab_items:        [PAGE_COUNT]controls.Tab,
	hover:            Hover_Buttons,
	shimmer:          ^Shimmer_System,
}

// Builds the shell and all pages in `ui`, showing page `start`, and pushes
// the controllers. The root widget of `ui` is set.
demo_init :: proc(d: ^Demo, ui: ^yg.Ui, start: int) {
	d.allocator = ui.allocator
	// the shell and the pages use it before the push
	d.ui = ui
	d.shimmer = shimmer_system_register(ui)
	hover_buttons_push(&d.hover, ui)
	// commands and their keys come before the views which show them
	register_commands(d, ui)

	d.model = yg.model_create_shared(&ui.models, Demo_Model)
	d.model.model.page = start
	d.model.model.debug_label = "off"
	d.tabs = yg.model_create_shared(&ui.models, controls.Tabs_Model)
	for page, i in PAGES {
		d.tab_items[i].label = fmt.aprintf(
			"[%d] %s",
			i + 1,
			page.tab,
			allocator = d.allocator,
		)
	}
	d.tabs.model.tabs = d.tab_items[:]
	d.tabs.model.active = start
	d.switcher = yg.model_create_shared(&ui.models, yg.Switcher_Model)
	d.switcher.model.active_index = start

	build_shell(d, ui)
	d.procs = &DEMO_PROCS
	d.data = d
	yg.ui_push_controller(ui, d)
	yg.model_watch_controller(&ui.models, d.model.slot, d)

	for page, i in PAGES {
		root := yg.widget_make(
			ui,
			d.pages,
			{name = page.root_name, rect = {0, 0, 1280, 720}},
		)
		focus_group(root, "content")
		d.page_roots[i] = root
		d.page_states[i] = page.build(d, i, root)
	}
	yg.widget_switcher_sync(d.pages)
	yg.ui_set_root(ui, d.root)
	push_debug_controllers(d, ui)
}

// Frees what the `Ui` does not own; call after `ui_destroy`.
demo_destroy :: proc(d: ^Demo) {
	for page, i in PAGES {
		if d.page_states[i] != nil {
			page.destroy(d, d.page_states[i])
		}
		delete(d.tab_items[i].label, d.allocator)
	}
	hover_buttons_destroy(&d.hover)
}

// Goes to page `index`.
demo_select_page :: proc(d: ^Demo, index: int) {
	if index < 0 || index >= PAGE_COUNT {
		return
	}
	m := yg.handle_get(d.model)
	if m.page == index {
		return
	}
	yg.model_edit(m)
	m.page = index
	yg.model_commit(m)
}

// "Page n: title | details" on the status bar, while page `index` is shown.
demo_page_status :: proc(d: ^Demo, index: int, details: string) {
	m := yg.handle_get(d.model)
	if m.page != index {
		return
	}
	buf: [256]u8
	text := fmt.bprintf(
		buf[:],
		"Page %d: %s%s%s",
		index + 1,
		PAGES[index].title,
		" | " if details != "" else "",
		details,
	)
	if text == demo_status(m) {
		return
	}
	yg.model_edit(m)
	m.status_len = copy(m.status[:], text)
	yg.model_commit(m)
}

// The dimmer second status line with the global keys.
demo_hints :: proc(debug_label: string) -> string {
	return fmt.tprintf(
		"[Ctrl+Tab/1-%d] Page | [Tab/F6] Focus | [Ctrl+(Shift+)T] " +
		"Theme/Style | [Alt+F12] Debug draw: %s | [F12] Screenshot | " +
		"[Q/Esc] Quit",
		min(PAGE_COUNT, PAGE_KEY_COUNT) % 10,
		debug_label,
	)
}

@(private = "file")
register_commands :: proc(d: ^Demo, ui: ^yg.Ui) {
	r := commands.registry_of(ui)
	commands.register_set(
		r,
		&d.commands,
		"guidemo.cmd",
		{
			{field = "quit", label = "Quit"},
			{field = "toggle_theme", label = "Next theme"},
			{field = "toggle_look", label = "Switch relief/flat controls"},
			{field = "page1", label = "Page 1"},
			{field = "page2", label = "Page 2"},
			{field = "page3", label = "Page 3"},
			{field = "page4", label = "Page 4"},
			{field = "page5", label = "Page 5"},
			{field = "page6", label = "Page 6"},
			{field = "page7", label = "Page 7"},
			{field = "page8", label = "Page 8"},
			{field = "page9", label = "Page 9"},
			{field = "page10", label = "Page 10"},
		},
	)
	bind :: proc(
		r: ^commands.Registry,
		command: commands.Command,
		key: sdl.Keycode,
		scancode: sdl.Scancode,
		mods := sdl.Keymod{},
		context_name := "",
	) {
		commands.bind(
			r,
			{
				trigger = yg.Key_Chord{key, scancode, mods},
				command = command.id,
				context_name = context_name,
			},
		)
	}
	c := &d.commands
	bind(r, c.quit, sdl.K_Q, .Q)
	bind(r, c.quit, sdl.K_ESCAPE, .ESCAPE)
	// global: also works in a dialog, a text edit and a captured viewport
	global :: yg.GLOBAL_INPUT_CONTEXT
	bind(r, c.toggle_theme, sdl.K_T, .T, sdl.KMOD_CTRL, global)
	look_mods := sdl.KMOD_CTRL + sdl.KMOD_SHIFT
	bind(r, c.toggle_look, sdl.K_T, .T, look_mods, global)
	keys := [PAGE_KEY_COUNT]sdl.Keycode {
		sdl.K_1,
		sdl.K_2,
		sdl.K_3,
		sdl.K_4,
		sdl.K_5,
		sdl.K_6,
		sdl.K_7,
		sdl.K_8,
		sdl.K_9,
		sdl.K_0,
	}
	scancodes := [PAGE_KEY_COUNT]sdl.Scancode {
		._1,
		._2,
		._3,
		._4,
		._5,
		._6,
		._7,
		._8,
		._9,
		._0,
	}
	for key, i in keys {
		bind(r, demo_page_command(c, i), key, scancodes[i])
	}
}

@(private = "file")
build_shell :: proc(d: ^Demo, ui: ^yg.Ui) {
	yg.event_set_register(ui, &d.events, "guidemo.shell")
	layers := controls.ui_layers(
		ui,
		{
			root_name = "demoRoot",
			width = 1280,
			height = 720,
			content_bg = yg.Color_Role.Window_Bg,
			tooltip = {name = "demoTooltipLayer"},
		},
	)
	d.root = layers.root
	d.content = layers.content
	d.content.name = "demoContent"
	build_header(d, ui)
	build_footer(d, ui)
	d.pages = yg.widget_make(
		ui,
		d.content,
		{
			name = "pagesContainer",
			rect = {0, 0, 1280, 720},
			anchor = yg.Anchor{0, 0, 0, 0},
		},
	)
	yg.widget_add_switcher(d.pages, d.switcher.model)
}

@(private = "file")
build_header :: proc(d: ^Demo, ui: ^yg.Ui) {
	d.header = yg.widget_make(
		ui,
		d.content,
		{
			name = "header",
			rect = {20, 12, 1240, 48},
			size = yg.Size {
				width = {1240, .Fixed},
				height = {48, .Fixed},
				padding = yg.insets_vh(0, 14),
			},
			flex = yg.Flex_Container{gap = 12, align = .Center},
			background = round_bg(CARD_BG, 6),
			border = edge(CARD_BORDER),
		},
	)
	focus_group(d.header, "pages")

	title := yg.widget_make(
		ui,
		d.header,
		{
			name = "headerTitleBox",
			size = yg.Size{},
			flex = yg.Flex_Container {
				direction = .Column,
				gap = 2,
				justify = .Center,
				align = .Start,
			},
		},
	)
	yg.widget_make(
		ui,
		title,
		{
			name = "headerTitle",
			size = yg.Size{},
			text = txt(
				"yoguilib GUI Feature Demo & Showcase (guidemo)",
				BODY_TEXT,
				16,
			),
		},
	)
	yg.widget_make(
		ui,
		title,
		{
			name = "headerSubtitle",
			size = yg.Size{},
			text = txt(
				"Verification of painting, layout and input components",
				HINT_TEXT,
			),
		},
	)

	d.tab_control = controls.tab_control(
		ui,
		d.header,
		{
			name = "headerTabControl",
			model = d.tabs.model,
			switcher = d.switcher.model,
			event = d.events.header_tab.id,
			ctrl_tab = true,
			width = yg.Dimension{1, .Fraction},
		},
	)
	header_button(d, "themeButton", "Theme", d.commands.toggle_theme)
	header_button(d, "styleButton", "Style", d.commands.toggle_look)
}

@(private = "file")
header_button :: proc(
	d: ^Demo,
	name, caption: string,
	command: commands.Command,
) {
	controls.button(
		d.header.ui,
		d.header,
		{
			name = name,
			text = caption,
			size = yg.size_fixed(64, 30),
			rect = {0, 0, 64, 30},
			shape = controls.Button_Shape{4, 1, 13, {5, 8, 5, 8}},
			command = command.id,
		},
	)
}

@(private = "file")
build_footer :: proc(d: ^Demo, ui: ^yg.Ui) {
	footer := yg.widget_make(
		ui,
		d.content,
		{
			name = "footer",
			rect = {20, 656, 1240, 52},
			background = round_bg(CARD_BG, 6),
			border = edge(CARD_BORDER),
		},
	)
	d.status_label = label(
		footer,
		"statusLabel",
		{14, 6, 1210, 20},
		demo_status(d.model.model),
		HIGHLIGHT_TEXT,
	)
	d.hint_label = label(
		footer,
		"hintLabel",
		{14, 27, 1210, 20},
		demo_hints(d.model.model.debug_label),
		HINT_TEXT,
	)
	page_watch(d, d.root, proc(data: rawptr) {
			d := (^Demo)(data)
			m := yg.handle_get(d.model)
			yg.widget_update_caption(d.status_label, demo_status(m))
			yg.widget_update_caption(
				d.hint_label,
				demo_hints(m.debug_label),
			)
		}, d, d.model.slot)
}

@(private = "file")
push_debug_controllers :: proc(d: ^Demo, ui: ^yg.Ui) {
	// pushed last, so that they see keys before the page controllers
	utils.ui_scale_controller_push(ui)
	utils.screenshot_controller_push(ui)
	utils.debug_draw_controller_push(
		ui,
		{
			targets = {
				{
					"all",
					proc(data: rawptr) -> ^yg.Widget {
						return (^Demo)(data).root
					},
					d,
				},
				{
					"page",
					proc(data: rawptr) -> ^yg.Widget {
						d := (^Demo)(data)
						return d.page_roots[yg.handle_get(d.model).page]
					},
					d,
				},
			},
			watch = {d.model.slot},
			on_change = proc(data: rawptr, state: utils.Debug_Draw_State) {
				d := (^Demo)(data)
				labels := [2][2]string {
					{"all", "all+hidden"},
					{"page", "page+hidden"},
				}
				m := yg.handle_edit(d.model)
				m.debug_label = "off"
				if state.active {
					m.debug_label =
						labels[state.target][int(state.draw_hidden)]
				}
				yg.handle_commit(d.model)
			},
			data = d,
		},
	)
}

// Applies the demo model to the tabs and quits when asked to.
@(private = "file")
demo_models_changed :: proc(c: ^yg.Controller) {
	d := (^Demo)(c.data)
	m := yg.handle_get(d.model)
	if m.quit {
		yg.ui_request_quit(d.ui)
		return
	}
	tabs := yg.handle_get(d.tabs)
	if tabs.active != m.page {
		yg.model_edit(tabs)
		tabs.active = m.page
		yg.model_commit(tabs)
	}
	s := yg.handle_get(d.switcher)
	if s.active_index != m.page || s.select_none || s.active_name != "" {
		yg.model_edit(s)
		s.active_index = m.page
		s.select_none = false
		s.active_name = ""
		yg.model_commit(s)
	}
}

@(private = "file", rodata)
DEMO_PROCS := yg.Controller_Procs {
	handle_event = proc(c: ^yg.Controller, ev: yg.App_Event) -> bool {
		d := (^Demo)(c.data)
		data, ok := ev.data.(yg.View_Data)
		if !ok {
			return false
		}
		if data.id == d.events.header_tab.id {
			tab := yg.view_event_payload(d.events.header_tab, ev)
			demo_select_page(d, tab.index)
			return true
		}
		cmds := &d.commands
		switch data.id {
		case cmds.quit.id:
			m := yg.handle_edit(d.model)
			m.quit = true
			yg.handle_commit(d.model)
			yg.ui_request_quit(d.ui)
			return true
		case cmds.toggle_theme.id:
			kind := (int(d.ui.theme.kind) + 1) % len(yg.Theme_Kind)
			yg.theme_set_kind(&d.ui.theme, yg.Theme_Kind(kind))
			return true
		case cmds.toggle_look.id:
			yg.theme_set_look(
				&d.ui.theme,
				.Flat if d.ui.theme.look == .Relief else .Relief,
			)
			return true
		}
		for i in 0 ..< min(PAGE_COUNT, PAGE_KEY_COUNT) {
			if data.id == demo_page_command(cmds, i).id {
				demo_select_page(d, i)
				return true
			}
		}
		return false
	},
	on_models_changed = demo_models_changed,
}
