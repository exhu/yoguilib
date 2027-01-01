# Phase 02: Renderer, Images and Render Targets

Part of [odin-port](odin-port.md).

## Goal

Package `render`: shapes, clipping, images, offscreen targets and readback,
without text and canvas.

## In Scope

- GL state tracking, pipelines, clip stack, rectangles, rounded rectangles,
  dashes, relief, textures, render targets, YUV pipeline, PNG and BMP.
- Optional package `image_ext`.

## Out of Scope

- Text (phase 03), canvas and paths (phase 04), widgets, video playback.

## Rules for Every Phase

- D sources: `../yvidtrim` (relative to the repo root), commit `05d4fe9`.
  Read only; never edit, build or run anything inside it. `LIB` below means
  `../yvidtrim/yguilib/source/yguilib`, `DEMO` means
  `../yvidtrim/source/guidemo`.
- Behaviour follows the D code unless this file or `ARCHITECTURE.md` says
  otherwise. Port comments that explain why; drop D-specific ones.
- Style: `AGENTS.md`, `.editorconfig`; `Ada_Case` types, `snake_case` procs
  prefixed by their type (`widget_update`), 80 columns, tabs.
- No C code. Use `core:`, `base:` and `vendor:` before writing a helper.
- Binary size: no `fmt` and no formatted logging in library code outside
  `when ODIN_DEBUG`; generic procs are thin wrappers over untyped ones; zero
  value means default.
- Ownership: every allocating proc takes or stores an allocator and passes
  on `loc := #caller_location`. Per-step scratch is `context.temp_allocator`.
- **Offscreen only:** tests and checks must not open windows on the desktop.
  Run them through the Makefile, which sets `SDL_VIDEO_DRIVER=offscreen`; set
  it yourself for any program you start directly. Never use `make run-*`.
  A failing offscreen GL context is a test failure, not a skip. Always use a
  timeout.
- Port the behavioural tests (`unittest` blocks and `*_test.d`) of the listed
  sources. Skip tests of GC, invariants, D builders and containers.
- If an assumption here is wrong or a design conflict appears, stop and
  report `blocked`. Report `ARCHITECTURE.md` impact; the coordinator edits
  it. Do not commit.

## Context and Prerequisites

- From phase 01: `Window`, shader assets, GL fixture, Makefile.
- `render` must not import `yoguilib`. `Window` creates and owns the
  `Renderer`.
- `render` imports `video` only for the frame type: create
  `yoguilib/video/frame.odin` here from `LIB/video/frame.d`.

## D Sources

- `LIB/render/renderer.d`, `render_types.d`, `image.d`, `texture.d`,
  `render_target.d`, `video_texture.d`
- `LIB/render/internal/`: `gl_util.d`, `pipelines.d`, `relief_pipeline.d`,
  `yuv_pipeline.d`, `clip_stack.d`, `offscreen.d`
- `LIB/internal/frame_stats.d`, `memstats.d` (debug telemetry)
- `LIB/video/frame.d`
- Tests: `LIB/render/renderer_test.d`, `video_test.d`

## Tasks

1. `types.odin`: points, rectangles, `Color`, scaling and conversion helpers.
   Use array programming (`[4]f32`) where it replaces D operators.
2. `gl_state.odin`: program tracker with uniform epochs, tracked framebuffer,
   viewport and scissor. No GL queries outside debug checks.
3. Pipelines: one untyped pipeline struct with uniform locations from a name
   table, not one generated type per shader.
4. `Renderer` with the draw, clip, scaling and target procs of the D class;
   the nested target stack saves and restores all state.
5. Images: `Image` is CPU RGBA8 with straight alpha. Load through
   `LoadSurface_IO` (PNG, BMP), convert to RGBA32, save with `SavePNG`.
6. `image_ext`: `load_file` and `load_memory` returning `render.Image`, over
   `vendor:sdl3/image`. Nothing else may import it.
7. Keep a hook for the text batch: `renderer_flush` must run on state,
   target and scissor changes (used in phase 03).
8. Telemetry counters under `when ODIN_DEBUG`, in `telemetry.odin`.

## Tests

- Port the pixel tests of shapes, clips, dashes, relief, nested targets,
  resize, readback, premultiplied blending, image regions and YUV matrices.
- PNG round trip; `image_ext` decodes a small JPEG (generate it in the test
  or keep a tiny file under `tests/data`).

## Verification

```bash
make check lines80
make test
make test-asan
make release size
```

Pass: no compiler, vet or line-length reports; all tests pass; no leaks, bad
frees or ASan reports; no window appeared on the desktop.

Also: `ldd build/release/helloworld` does not list SDL3_image.
