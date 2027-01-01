# Architecture

yoguilib is an Odin port of the D library yguilib: SDL3 windows and OpenGL
ES 3.0, no C code of its own.

## Layout

- `yoguilib/`: the library package.
- `yoguilib/render/`: the renderer; does not import `yoguilib`. It embeds the
  fonts and shaders of `../assets` with `#load` (`render/assets.odin`).
- `yoguilib/video/`: the video frame type.
- `yoguilib/image_ext/`: the only importer of SDL3_image.
- `tests/`: tests without GL; `tests/gl/`: tests needing a GL context, run on
  one thread.
- `examples/<name>/`: programs, each taking `--quit-after <ms>`.

## Renderer

- `Window` creates and owns the `^render.Renderer`. The context must be
  current, on the main thread.
- Framebuffer, viewport, clear color, scissor and program are tracked and
  never queried, so change them only through the renderer (debug builds
  verify this at target begin and end).
- Batches are submitted by `renderer_flush` before any state change.
- Render target textures are premultiplied, bottom-up and borrowed; image
  textures are straight alpha and top-down.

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
