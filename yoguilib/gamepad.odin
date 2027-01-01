package yoguilib

// Gamepad button and axis names.

import "core:strings"
import sdl "vendor:sdl3"

// Number of buttons and axes which have names here.
GAMEPAD_NAMED_BUTTONS :: int(sdl.GamepadButton.DPAD_RIGHT) + 1
GAMEPAD_AXES :: int(sdl.GamepadAxis.RIGHT_TRIGGER) + 1

// "" for unknown values.
gamepad_button_name :: proc(button: sdl.GamepadButton) -> string {
	#partial switch button {
	case .SOUTH:
		return "Pad A"
	case .EAST:
		return "Pad B"
	case .WEST:
		return "Pad X"
	case .NORTH:
		return "Pad Y"
	case .BACK:
		return "Pad Back"
	case .GUIDE:
		return "Pad Guide"
	case .START:
		return "Pad Start"
	case .LEFT_STICK:
		return "Pad LS"
	case .RIGHT_STICK:
		return "Pad RS"
	case .LEFT_SHOULDER:
		return "Pad LB"
	case .RIGHT_SHOULDER:
		return "Pad RB"
	case .DPAD_UP:
		return "Pad D-Up"
	case .DPAD_DOWN:
		return "Pad D-Down"
	case .DPAD_LEFT:
		return "Pad D-Left"
	case .DPAD_RIGHT:
		return "Pad D-Right"
	}
	return ""
}

// Case insensitive; `INVALID` when unknown.
gamepad_button_from_name :: proc(name: string) -> sdl.GamepadButton {
	if len(name) != 0 {
		for i in 0 ..< GAMEPAD_NAMED_BUTTONS {
			button := sdl.GamepadButton(i)
			if strings.equal_fold(name, gamepad_button_name(button)) {
				return button
			}
		}
	}
	return .INVALID
}

// "" for unknown values.
gamepad_axis_name :: proc(axis: sdl.GamepadAxis) -> string {
	#partial switch axis {
	case .LEFTX:
		return "Pad Left X"
	case .LEFTY:
		return "Pad Left Y"
	case .RIGHTX:
		return "Pad Right X"
	case .RIGHTY:
		return "Pad Right Y"
	case .LEFT_TRIGGER:
		return "Pad LT"
	case .RIGHT_TRIGGER:
		return "Pad RT"
	}
	return ""
}

// A raw axis value in -1..1.
normalize_gamepad_axis :: proc(raw: i16) -> f32 {
	return max(f32(raw) / 32767, -1)
}
