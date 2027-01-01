package tests

import "core:log"
import "core:testing"
import sdl "vendor:sdl3"

import yg "../yoguilib"

@(test)
test_logger_sdl :: proc(t: ^testing.T) {
	testing.expect_value(
		t,
		yg.logger_sdl_priority(.Debug),
		sdl.LogPriority.DEBUG,
	)
	testing.expect_value(
		t,
		yg.logger_sdl_priority(.Info),
		sdl.LogPriority.INFO,
	)
	testing.expect_value(
		t,
		yg.logger_sdl_priority(.Warning),
		sdl.LogPriority.WARN,
	)
	testing.expect_value(
		t,
		yg.logger_sdl_priority(.Error),
		sdl.LogPriority.ERROR,
	)
	testing.expect_value(
		t,
		yg.logger_sdl_priority(.Fatal),
		sdl.LogPriority.CRITICAL,
	)

	context.logger = yg.logger_sdl()
	log.info("testing core:log through SDL_Log (info)")
	log.warn("testing core:log through SDL_Log (warning)")
}
