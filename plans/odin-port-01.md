# Phase 01: Scaffold, Window and GL Context

Part of [odin-port](odin-port.md).

## Goal

A Makefile-driven Odin project with a window and GLES context, memory checks,
offscreen tests, and a measured size baseline.

## In Scope

- Package directories, `Makefile`, `odinfmt.json`, `ols.json`, `.gitignore`.
- Memory check helper, assets, window and GL context creation.
- A temporary `examples/helloworld` that clears the window.
- First `ARCHITECTURE.md` text, returned in the report.

## Out of Scope

- Drawing beyond a clear, event conversion, `Ui`, widgets.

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

- `../ovisiotui/Makefile`, `memcheck.odin`, `odinfmt.json` and `ols.json` are
  the user's own conventions; reuse their structure.
- `vendor:OpenGL` has `load_gles_up_to`, which asks only for GLES names.
- The Odin test runner runs tests on pool threads, by default one per core.

## D Sources

- `LIB/window.d` (creation, vsync, sizes, destroy), `LIB/app.d`
- `LIB/internal/logger.d`, `LIB/internal/assets.d`
- `../yvidtrim/yguilib/yguilib-clibs/yguilib_sdl3.c`: lines 505-560 (GL
  attributes, retry without MSAA, show and sync the window)
- `LIB/render/internal/gl_test_util.d` (`GlTestWindow`, `readAt`)

## Tasks

1. Create the layout. Copy `assets/yguilib/` (fonts with `OFL.txt` and
   `README.txt`, shaders) to `yoguilib/assets/`. Embed with `#load`; build
   the shared shader preludes (`vertPrelude`, `roundBoxFragPrelude`, `MASK`
   variant) without run-time `fmt`.
2. `yoguilib/memcheck.odin`: port from ovisiotui; enabled with
   `-define:YOGUILIB_TRACK_MEMORY=true`.
3. `yoguilib/window.odin`: `Window` struct, `window_init`, `window_destroy`,
   `window_swap`, sizes in logic units and pixels, refresh rate, vsync. GLES
   3.0 profile, 8-bit stencil, MSAA 4x with a retry without it.
4. Makefile targets, each for all programs and as `<target>-<prog>`:
   - `debug` (default): `-debug`, memory tracking.
   - `release`: `-o:size`, stripped, `--gc-sections`; flags in `SMALL`.
   - `asan`: debug plus `-sanitize:address`, run with `detect_leaks=0`.
   - `test`, `test-asan`: `odin test` with
     `-define:ODIN_TEST_FAIL_ON_BAD_MEMORY=true`; GL tests are a separate
     package run with `-define:ODIN_TEST_THREADS=1`.
   - `smoke`, `smoke-asan`: run each program for a few frames.
   - `check` (`-vet -strict-style`), `fmt`, `lines80`, `size`, `clean`,
     `help`, and `run-<prog>` variants as in ovisiotui.
5. Offscreen: `test*`, `smoke*` and benchmark targets export
   `SDL_VIDEO_DRIVER=offscreen` unless the user overrides it on the make
   command line, and run under `timeout`. An inherited environment value must
   not switch them to the desktop.
6. `tests/gl/fixture.odin`: port `GlTestWindow` and the pixel helpers. Before
   `sdl3.Init` it sets `HINT_VIDEO_DRIVER` to `offscreen` when the variable
   is unset, and fails with a clear message if there is no GLES context.
   Check that SDL accepts video calls from the single test thread; if not,
   build the GL tests as a program that runs them on the main thread.
7. Programs take `--quit-after <ms>` for smoke runs.
8. Measure release size of helloworld with and without `-lto`,
   `-disable-assert`, `-no-bounds-check`. Keep bounds checks on by default.
   Store results in `build/size.txt` for `make size` to compare against, and
   give the table in the report.

## Tests

- GL: the context is ES 3.x with stencil 8; a cleared window reads back the
  clear color.
- A deliberate leak makes the memory check fail (verify once by hand).

## Verification

```bash
make check lines80
make test
make test-asan
make smoke smoke-asan
make debug asan release size
```

Pass: no compiler, vet or line-length reports; all tests pass; no leaks, bad
frees or ASan reports; no window appeared on the desktop.

Also: `make -n test` shows the offscreen driver being set, and
`SDL_VIDEO_DRIVER=wayland make test` still runs offscreen.
