package main

// Popup menus opened by the right mouse button, with a checkable command
// mirrored by a checkbox, a button and a menu item.

import "core:fmt"

import yg "../../yoguilib"
import "../../yoguilib/commands"
import "../../yoguilib/controls"
import "../../yoguilib/render"

Popupmenu_Model :: struct {
	using model:        yg.Model,
	// Borrowed from the page.
	last_event:         string,
	activations:        int,
	// A simulated clipboard; the Paste item follows it.
	clipboard_has_text: bool,
	// State of the checkable command.
	word_wrap:          bool,
}

// Registered with the prefix "guidemo.popupMenu".
Popupmenu_Events :: struct {
	edit_area_down, file_area_down: yg.Event_Id,
	clipboard_toggle:               yg.Event_Id,
	edit_action, file_action:       yg.View_Event(controls.Menu_Action),
	edit_closed, file_closed:       yg.Event_Id,
}

// Registered with the prefix "guidemo.popupMenuCmd".
Popupmenu_Commands :: struct {
	word_wrap: commands.Command,
}

Popupmenu_Page :: struct {
	using base:           Page_Base,
	events:               Popupmenu_Events,
	commands:             Popupmenu_Commands,
	model:                yg.Model_Handle(Popupmenu_Model),
	size_box:             yg.Model_Handle(controls.Combobox_Model),
	edit_area, file_area: ^yg.Widget,
	log_label:            ^yg.Widget,
	// Owned.
	last_event:           string,
	acted_since_open:     bool,
}

@(private = "file", rodata)
EDIT_IDS := [7]string {
	"cut",
	"copy",
	"paste",
	"",
	"selectAll",
	"",
	"wordWrap",
}

@(private = "file", rodata)
FILE_IDS := [6]string{"new", "open", "save", "saveAs", "", "close"}

@(private = "file")
SIZE_ITEMS := [3]string{"Small", "Medium", "Large"}

MENU_BUTTON :: 3

popupmenu_page_build :: proc(
	demo: ^Demo,
	index: int,
	root: ^yg.Widget,
) -> rawptr {
	p := page_new(Popupmenu_Page, demo, index)
	ui := demo.ui
	yg.event_set_register(ui, &p.events, "guidemo.popupMenu")
	registry := commands.registry_of(ui)
	commands.register_set(
		registry,
		&p.commands,
		"guidemo.popupMenuCmd",
		{{field = "word_wrap", label = "Word wrap", checkable = true}},
	)
	p.model = yg.model_create_shared(&ui.models, Popupmenu_Model)
	p.model.model.last_event = "none"
	p.model.model.clipboard_has_text = true
	// registers the events of the menu
	controls.popup_menu_events(ui)

	edit := section_card(
		root,
		"popupMenuEditCard",
		"popupMenuEditCardTitle",
		{20, 68, 605, 260},
		"1. Edit menu (Paste follows the clipboard)",
	)
	p.edit_area = menu_area(
		edit,
		"popupMenuEditArea",
		"popupMenuEditAreaCaption",
		{16, 40, 570, 150},
		"Right-click here for the Edit menu",
		p.events.edit_area_down,
	)
	action_button(
		edit,
		"popupMenuClipboardBtn",
		"Toggle clipboard",
		{16, 206, 170, 34},
		p.events.clipboard_toggle,
	)
	controls.checkbox(
		ui,
		edit,
		{
			name = "popupMenuWordWrapCb",
			command = p.commands.word_wrap.id,
			rect = {204, 209, 130, 28},
			size = yg.size_fixed(130, 28),
		},
	)
	controls.button(
		ui,
		edit,
		{
			name = "popupMenuWordWrapBtn",
			text = "Word wrap",
			command = p.commands.word_wrap.id,
			rect = {350, 206, 120, 34},
		},
	)
	p.size_box = yg.model_create_shared(&ui.models, controls.Combobox_Model)
	p.size_box.model.items = SIZE_ITEMS[:]
	controls.combobox(
		ui,
		edit,
		{
			name = "popupMenuComboBox",
			model = p.size_box.model,
			rect = {485, 208, 100, 30},
		},
	)

	file := section_card(
		root,
		"popupMenuFileCard",
		"popupMenuFileCardTitle",
		{655, 68, 605, 538},
		"2. File menu (clamped near the window edges)",
	)
	p.file_area = menu_area(
		file,
		"popupMenuFileArea",
		"popupMenuFileAreaCaption",
		{16, 40, 570, 480},
		"Right-click here for the File menu (try the corners)",
		p.events.file_area_down,
	)

	log := section_card(
		root,
		"popupMenuLogCard",
		"popupMenuLogCardTitle",
		{20, 342, 605, 264},
		"Events",
	)
	p.log_label = info_label(
		log,
		"popupMenuLogLabel",
		{16, 38, 570, 60},
		popupmenu_log(p),
	)
	info_label(
		log,
		"popupMenuHint",
		{16, 110, 570, 140},
		"- Right-click an area to open its menu at the cursor.\n" +
		"- Up/Down move over enabled items (wrapping), Home/End jump to\n" +
		"  the first/last one, Enter activates, Esc closes.\n" +
		"- Click an item to activate it; click outside to close.\n" +
		"- While a menu is open it takes every key (Esc does not quit).",
	)

	slot := p.model.model.slot
	page_watch(demo, root, popupmenu_update, p, slot)
	page_push(p, &POPUPMENU_PROCS, slot)
	popupmenu_status(p)
	return p
}

popupmenu_page_destroy :: proc(demo: ^Demo, state: rawptr) {
	p := (^Popupmenu_Page)(state)
	delete(p.last_event, demo.allocator)
	free(p, demo.allocator)
}

@(private = "file")
menu_area :: proc(
	card: ^yg.Widget,
	name, caption_name: string,
	rect: render.Rect,
	caption: string,
	down: yg.Event_Id,
) -> ^yg.Widget {
	area := yg.widget_make(
		card.ui,
		card,
		{
			name = name,
			rect = rect,
			flex = yg.Flex_Container {
				direction = .Column,
				justify = .Center,
				align = .Center,
			},
			background = round_bg(NOTE_BG, 6),
			border = yg.Border {
				color = FRAME_BORDER,
				style = .Round_Dashed,
				width = 1,
				corner_radius = 6,
			},
			mouse = {mouse_down = down},
		},
	)
	yg.widget_make(
		card.ui,
		area,
		{
			name = caption_name,
			size = yg.Size{},
			text = txt(caption, HINT_TEXT, 14),
		},
	)
	return area
}

@(private = "file")
popupmenu_log :: proc(p: ^Popupmenu_Page) -> string {
	m := yg.handle_get(p.model)
	return fmt.tprintf(
		"Last event: %s\nActivations: %d\nClipboard: %s",
		m.last_event,
		m.activations,
		"has text (Paste enabled)" if m.clipboard_has_text \
		else "empty (Paste disabled)",
	)
}

@(private = "file")
popupmenu_update :: proc(data: rawptr) {
	p := (^Popupmenu_Page)(data)
	yg.widget_update_caption(p.log_label, popupmenu_log(p))
}

@(private = "file")
popupmenu_status :: proc(p: ^Popupmenu_Page) {
	m := yg.handle_get(p.model)
	demo_page_status(
		p.demo,
		p.index,
		fmt.tprintf(
			"Activations: %d | Last: %s",
			m.activations,
			m.last_event,
		),
	)
}

// Sets the last event to `a: b`, without `: b` for an empty `b`.
@(private = "file")
log_event :: proc(p: ^Popupmenu_Page, a, b: string, activation: bool) {
	owned_set(
		&p.last_event,
		fmt.tprintf("%s: %s", a, b) if b != "" else a,
		p.demo.allocator,
	)
	m := yg.handle_edit(p.model)
	m.last_event = p.last_event
	if activation {
		m.activations += 1
	}
	yg.handle_commit(p.model)
}

@(private = "file")
open_menu :: proc(p: ^Popupmenu_Page, edit: bool, pos: render.Point) {
	paste := yg.handle_get(p.model).clipboard_has_text
	edit_items := [7]controls.Menu_Item {
		{label = "Cut", shortcut = "Ctrl+X"},
		{label = "Copy", shortcut = "Ctrl+C"},
		{label = "Paste", shortcut = "Ctrl+V", disabled = !paste},
		{separator = true},
		{label = "Select All", shortcut = "Ctrl+A"},
		{separator = true},
		{command = p.commands.word_wrap.id},
	}
	file_items := [6]controls.Menu_Item {
		{label = "New", shortcut = "Ctrl+N"},
		{label = "Open...", shortcut = "Ctrl+O"},
		{label = "Save", shortcut = "Ctrl+S", disabled = true},
		{label = "Save As...", shortcut = "Ctrl+Shift+S"},
		{separator = true},
		{label = "Close", shortcut = "Ctrl+W"},
	}
	e := &p.events
	controls.popup_menu_open(
		p.demo.ui,
		pos,
		{
			name = "popupMenuEditMenu" if edit else "popupMenuFileMenu",
			items = edit_items[:] if edit else file_items[:],
			owner = p.edit_area if edit else p.file_area,
			action = e.edit_action.id if edit else e.file_action.id,
			closed = e.edit_closed if edit else e.file_closed,
		},
	)
}

@(private = "file", rodata)
POPUPMENU_PROCS := yg.Controller_Procs {
	handle_event = proc(c: ^yg.Controller, ev: yg.App_Event) -> bool {
		p := (^Popupmenu_Page)(c.data)
		data, ok := ev.data.(yg.View_Data)
		if !ok {
			return false
		}
		e := &p.events
		switch data.id {
		case e.edit_area_down, e.file_area_down:
			mouse, has := yg.payload_get(
				data.payload,
				yg.Mouse_Event_Value,
			)
			if has && mouse.button == MENU_BUTTON {
				edit := data.id == e.edit_area_down
				open_menu(p, edit, mouse.window)
				p.acted_since_open = false
				log_event(p, "edit" if edit else "file", "opened", false)
			}
		case e.edit_action.id:
			i := yg.view_event_payload(e.edit_action, ev).index
			p.acted_since_open = true
			log_event(p, "edit", EDIT_IDS[i], true)
		case e.file_action.id:
			i := yg.view_event_payload(e.file_action, ev).index
			p.acted_since_open = true
			log_event(p, "file", FILE_IDS[i], true)
		case e.edit_closed, e.file_closed:
			if p.acted_since_open {
				p.acted_since_open = false
			} else {
				menu := "edit" if data.id == e.edit_closed else "file"
				log_event(p, menu, "closed", false)
			}
		case e.clipboard_toggle:
			m := yg.handle_edit(p.model)
			m.clipboard_has_text = !m.clipboard_has_text
			has := m.clipboard_has_text
			yg.handle_commit(p.model)
			log_event(
				p,
				"clipboard",
				"has text" if has else "empty",
				false,
			)
		case p.commands.word_wrap.id:
			m := yg.handle_edit(p.model)
			m.word_wrap = !m.word_wrap
			on := m.word_wrap
			yg.handle_commit(p.model)
			commands.set_checked(
				commands.registry_of(p.demo.ui),
				p.commands.word_wrap.id,
				on,
			)
			log_event(p, "wordWrap", "ON" if on else "OFF", true)
			p.acted_since_open = true
		case:
			return false
		}
		return true
	},
	on_models_changed = proc(c: ^yg.Controller) {
		p := (^Popupmenu_Page)(c.data)
		owner := controls.popup_menu_owner(p.demo.ui)
		ours := owner == p.edit_area || owner == p.file_area
		if !page_is_active(p) && owner != nil && ours {
			controls.popup_menu_close(p.demo.ui)
		}
		popupmenu_status(p)
	},
}
