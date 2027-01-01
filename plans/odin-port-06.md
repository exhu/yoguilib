# Phase 06: Widgets, Layout, Painting and helloworld

Part of [odin-port](odin-port.md).

## Goal

The retained widget tree lays out and paints; `examples/helloworld` matches
the D example.

## In Scope

- Layout and drawing components, layout system, painter, text layout, theme,
  style, render passes, debug dump and update checker, UI screenshots.
- A provisional mouse-down to event path for helloworld.

## Out of Scope

- Full input, focus and press behaviour (phase 07), controls (phase 09 on).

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

- From phases 02 to 04: renderer, text, canvas. From phase 05: `Ui`,
  `Widget`, `Widget_System`, models, event loop.
- Hot paths must not allocate per frame after warm-up.
- Left over from phase 05: `ui_run` destroys the window before `ui_destroy`
  frees the widgets, so widgets' GPU resources must be released when the
  window closes (or change the teardown). `on_theme_changed` is not ported.
  `pipeline_update_and_render` is minimal and `Widget.auto_sized` stands in
  until `Size` exists.

## D Sources

- `LIB/widgets/`: `widget.d`, `layout_comp.d`, `drawing_comp.d`,
  `icon_comp.d`, `data_comp.d`, `visible.d`, `widget_sync.d`,
  `update_checker.d`, `test_fixture.d`, `builder.d` (only for defaults)
- `LIB/widgets/internal/`: `layout_*.d`, `collect_visible.d`, `graphemes.d`,
  `text_label_cache.d`, `widget_painter.d`, `system_pipeline.d`
- `LIB/style.d`, `theme.d`, `internal/common.d`
- `LIB/internal/serhelpers.d` (what the debug dump shows)
- `../yvidtrim/yguilib/examples/helloworld/`

## Tasks

1. Components as structs with zero-value defaults that match the D defaults;
   where D's default is not zero, rename or invert the field. `widget_add`
   style procs allocate a component; `widget_destroy` frees it. Text setters
   clone and return whether the text changed.
2. `widget_make(ui, parent, Widget_Desc)` replaces `WidgetBuilder`: name,
   size, flex, anchor, background, border, text, mouse event.
3. Layout: port flex (with wrap), axes, fractions, min and max, anchors,
   content size and overflow with the exact arithmetic of D, including
   rounding. Scratch arrays come from the temp allocator.
4. Text layout: wrapping, ellipsis, access key underline position; graphemes
   through `core:unicode/utf8`.
5. Theme: `Theme_Color` resolved when painting; dark, light and high-contrast
   palettes; flat and relief looks.
6. Painter: background, shadow, relief, border, icon, text, custom draw in
   canvas save, translate and restore.
7. Pipeline: pre-layout, layout, post-layout and render passes, priorities,
   swap at most once per step, `ui_request_screenshot`.
8. Debug only: JSON dump through `core:encoding/json`, missed-update checker,
   fixed-color finder.
9. helloworld as model, view and controller with the descriptor API.

## Step Boundaries

Large phase. Order: components, theme and style; layout; text layout; painter
and passes; helloworld. If context runs short, finish the current step with
passing checks and report which steps are done; the coordinator resumes from
there.

## Tests

- Port all layout tests and the painter, theme, update checker, text layout,
  grapheme and helloworld tests.
- GL tests read pixels of a small painted tree.
- A second identical frame allocates nothing.

## Verification

```bash
make check lines80
make test
make test-asan
make smoke smoke-asan
make release size
```

Pass: no compiler, vet or line-length reports; all tests pass; no leaks, bad
frees or ASan reports; no window appeared on the desktop.

Also: a screenshot of helloworld taken offscreen shows centered text and a
button; the release size is recorded as the baseline for later phases.
