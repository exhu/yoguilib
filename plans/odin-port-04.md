# Phase 04: Canvas and Paths

Part of [odin-port](odin-port.md).

## Goal

The HTML-canvas-like API over `Path2d`, including text, patterns and
shadows.

## In Scope

- Paths, flattening, stroking, stencil fills, clips, gradients, patterns,
  shadows, images, canvas text, SVG path strings.

## Out of Scope

- The `Custom_Draw` widget component and icons (phase 06).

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

- From phases 02 and 03: `Renderer`, render targets, text runs, atlas.
- Stencil bit 7 is the clip, bits 0 to 6 are per-call work. Renderer `draw_*`
  ignore the canvas clip and transform; scissor clips limit both.

## D Sources

- `LIB/render/canvas.d`, `canvas_types.d`, `path2d.d`
- `LIB/render/internal/`: `path_flatten.d`, `path_stroker.d`,
  `stencil_ops.d`, `svg_path_parser.d`, `offscreen.d` (shadow use)
- Tests: `LIB/render/canvas_test.d`, unit tests in the files above

## Tasks

1. `path2d.odin`: commands in dynamic arrays, `path_destroy`, bounds,
   versioning for caches. SVG parser with error values, no panics.
2. `path_flatten.odin`, `path_stroker.odin`: pure CPU code writing to reused
   buffers; caps, joins, miter limit, dashes.
3. `stencil_ops.odin`: non-zero and even-odd; one convex contour without a
   clip skips the stencil.
4. `canvas.odin`: state stack, transforms, styles, clip replay on restore,
   clear, images, shadows with downscaled blur, pattern and gradient paints.
   Keep the state small; copy it by value.
5. Canvas text: align, baseline, max width, stroke through outlines; solid
   fills go to the text batch, others through masks.
6. State is saved per render-target depth by swapping buffers, not copying.
7. Gradient stops and dash arrays: fixed capacity as in D, no allocation in
   draw calls.

## Step Boundaries

Large phase. Order: paths and CPU code; fills, strokes and clips; paints and
images; shadows; text. If context runs short, finish the current step with
passing checks and report which steps are done; the coordinator resumes from
there.

## Tests

- Port the canvas pixel tests and all CPU tests of flattening, stroking and
  SVG parsing (the latter in a GL-free package so they run in parallel).
- A frame that repeats the same canvas calls allocates nothing after warm-up
  (assert with a tracking allocator).

## Verification

```bash
make check lines80
make test
make test-asan
```

Pass: no compiler, vet or line-length reports; all tests pass; no leaks, bad
frees or ASan reports; no window appeared on the desktop.
