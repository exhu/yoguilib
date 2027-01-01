package yoguilib

// Debug builds: the widget tree as JSON.

import "core:encoding/json"

import "render"

// used in debug builds only
_ :: json
_ :: render

when ODIN_DEBUG {

	@(private = "file")
	Widget_Dump :: struct {
		name:           string,
		rect:           render.Rect,
		visible:        bool,
		handle_input:   bool,
		input_enabled:  bool,
		dirty:          bool,
		layout_dirty:   bool,
		size:           Maybe(Size) `json:",omitempty"`,
		flex:           Maybe(Flex_Container) `json:",omitempty"`,
		anchor:         Maybe(Anchor) `json:",omitempty"`,
		attach_id:      Maybe(Attach_Id) `json:",omitempty"`,
		attached_to:    Maybe(Attached_To) `json:",omitempty"`,
		background:     Maybe(Background) `json:",omitempty"`,
		border:         Maybe(Border) `json:",omitempty"`,
		text:           Maybe(Text_Label) `json:",omitempty"`,
		access_key:     Maybe(Access_Key) `json:",omitempty"`,
		icon:           Maybe(Icon) `json:",omitempty"`,
		mouse_event:    Maybe(Mouse_Event) `json:",omitempty"`,
		custom_draw:    bool,
		children:       []Widget_Dump `json:",omitempty"`,
	}

	// The widget (and its subtree) as pretty JSON; empty on failure.
	widget_dump :: proc(
		w: ^Widget,
		with_children := true,
		allocator := context.allocator,
		loc := #caller_location,
	) -> string {
		dump := dump_make(w, with_children)
		data, err := json.marshal(
			dump,
			{pretty = true, use_enum_names = true},
			allocator,
			loc,
		)
		return string(data) if err == nil else ""
	}

	// In the temporary allocator.
	@(private = "file")
	dump_make :: proc(w: ^Widget, with_children: bool) -> Widget_Dump {
		of :: proc(p: ^$T) -> Maybe(T) {
			if p == nil {
				return nil
			}
			return p^
		}
		d := Widget_Dump {
			name          = w.name,
			rect          = w.rect,
			visible       = !w.hidden,
			handle_input  = w.handle_input,
			input_enabled = !w.input_disabled,
			dirty         = w.dirty,
			layout_dirty  = w.layout_dirty,
			size          = of(w.size),
			flex          = of(w.flex),
			anchor        = of(w.anchor),
			attach_id     = of(w.attach_id),
			attached_to   = of(w.attached_to),
			background    = of(w.background),
			border        = of(w.border),
			text          = of(w.text),
			access_key    = of(w.access_key),
			icon          = of(w.icon),
			mouse_event   = of(w.mouse_event),
			custom_draw   = w.custom_draw != nil,
		}
		if with_children {
			children := make(
				[]Widget_Dump,
				len(w.children),
				context.temp_allocator,
			)
			for child, i in w.children {
				children[i] = dump_make(child, true)
			}
			d.children = children
		}
		return d
	}
}
