package yoguilib

// A `context.logger` that writes to the SDL log, so that the SDL_LOGGING
// environment variable filters it (for example `SDL_LOGGING=app=trace`).
//
//	context.logger = yg.logger_sdl()

import "base:runtime"
import sdl "vendor:sdl3"

logger_sdl :: proc(lowest := runtime.Logger_Level.Debug) -> runtime.Logger {
	return {procedure = logger_sdl_write, lowest_level = lowest}
}

logger_sdl_priority :: proc(level: runtime.Logger_Level) -> sdl.LogPriority {
	switch level {
	case .Debug:
		return .DEBUG
	case .Info:
		return .INFO
	case .Warning:
		return .WARN
	case .Error:
		return .ERROR
	case .Fatal:
		return .CRITICAL
	}
	return .DEBUG
}

@(private = "file")
logger_sdl_write :: proc(
	data: rawptr,
	level: runtime.Logger_Level,
	text: string,
	options: runtime.Logger_Options,
	location := #caller_location,
) {
	// SDL adds no location, so name the calling procedure. `%.*s` takes the
	// Odin strings as they are, without a NUL terminated copy.
	sdl.LogMessage(
		i32(sdl.LogCategory.APPLICATION),
		logger_sdl_priority(level),
		"[%.*s] %.*s",
		i32(len(location.procedure)),
		raw_data(location.procedure),
		i32(len(text)),
		raw_data(text),
	)
}
