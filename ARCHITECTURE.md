# Architecture

yoguilib is an Odin port of the D library yguilib: SDL3 windows and OpenGL
ES 3.0, no C code of its own.

## Layout

- `yoguilib/`: the library package; `assets/` holds fonts and shaders,
  embedded with `#load` (`assets.odin`).
- `tests/`: tests without GL; `tests/gl/`: tests needing a GL context, run on
  one thread.
- `examples/<name>/`: programs, each taking `--quit-after <ms>`.

## Window

- `Window` is a plain struct; a zeroed one is safe to destroy. It initializes
  the SDL video subsystem itself and calls `SDL_Quit` when the last
  subsystem is gone.
- GLES 3.0, 8-bit stencil, MSAA 4x with a retry without it (which may
  recreate the SDL window, so read the window id after the context).
- Logic units = pixels / (display scaling * units scaling), truncated.

## Conventions and caveats

- Binary size: no `fmt` or formatted logging in library code outside
  `when ODIN_DEBUG`; zero value means default.
- Memory: `memcheck_begin` (`-define:YOGUILIB_TRACK_MEMORY=true`) sees Odin
  allocations only. ASan runs use `detect_leaks=0` because SDL and the GL
  driver keep memory.
- Tests and smoke runs are offscreen: the Makefile overrides an inherited
  `SDL_VIDEO_DRIVER`, and the GL fixture selects offscreen when it is unset.
- The Makefile takes the SDL3 link flags from `pkg-config`. Odin takes one
  `-extra-linker-flags`, so all linker options share that string.
