# Phase 15: guidemo: Remaining Pages

Part of [odin-port](odin-port.md).

## Goal

guidemo has all 18 pages of the D version and is compared with it.

## In Scope

- The pages listed below and the visual comparison.
- Command line options `--page` and `--screenshot` in the D guidemo.

## Out of Scope

- New demo features. Audio and real video files.

## Rules for Every Phase

- D sources: `../yvidtrim` (relative to the repo root), commit `05d4fe9`.
  Read only, except for task 3 of this phase. `LIB` below means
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

- From all earlier phases: the full library. `examples/guidemo` imports only
  public procs; if it needs something private, report it.
- guidemo opens on the page given by `--page <name>` (default: video, as in
  D; until phase 15, layout). `--screenshot <png>` saves the first settled
  frame and quits. `--quit-after <ms>` quits.
- From phase 14: page table, shell, smoke runs.
- From phase 14: only 10 page keys and commands exist (`page1`..`page10`), so
  check what D does for the other pages. Release GPU resources in the page
  controller's `on_pop`. Call `widget_switcher_sync` after filling a switcher.
- Defects seen in the phase 14 screenshots, to settle in the comparison (fix
  those D does not have): truncated header tabs and captions ("Fixed (120...",
  "Reset..."); push button captions above vertical center; on the layout page
  Box E overflows its card and the OUT-OF-FLOW badge overlaps the flex title;
  canvas "maxWidth 60 squeezed" is unreadably small.

## D Sources

- `DEMO/pages/`: `virtlist_page.d`, `virtlist_controller.d`,
  `virtlist_items.d`, `virtlist_providers.d`; `gamepad_*.d`;
  `video_page.d`, `video_controller.d`, `video_producer.d`,
  `video_transport.d`; `textedit_*.d`; `popupmenu_*.d`; `dialogs_*.d`;
  `input_modes_*.d`; `messagebox_*.d`; `filedialog_page.d`,
  `filedialog_controller.d`, `filedialog_preview.d`

## Tasks

1. Port the pages. The file dialog preview uses `image_ext`, so only guidemo
   links SDL3_image.
2. Make the video page the default start page, as in D.
3. Add the same options to the D guidemo, in `../yvidtrim`:
   - `--page <name>` opens that page; without it, video as now.
   - `--screenshot <png>` saves the first settled frame through
     `UiSystem.requestScreenshot` and quits. Exit status is not 0 for an
     unknown page or option, or if the file was not written.
   - Page names are the same in both programs. Without options nothing
     changes.
   - Edit only `source/guidemo/` (mainly `guidemoapp.d`), its tests, and the
     documentation of its options. Follow `../yvidtrim/AGENTS.md` and
     `codestyle.md`.
   - First check `git status` there; if the user has uncommitted changes in
     those files, report `blocked`. Leave the change uncommitted:
     the coordinator asks the user before committing in that repository.
   - Build with `dub build :guidemo --compiler=ldc2`, run its tests, and use
     `SDL_VIDEO_DRIVER=offscreen` for everything that is run.
4. Take a screenshot of every page with both programs, offscreen and at the
   same window size. Compare the pairs by eye (layout, colors, text
   position). List each difference as intended, fixed or open.

## Step Boundaries

Large phase. Order: list and text edit; menus, dialogs and message box; file
dialog; input modes and gamepad; video; options of the D guidemo; comparison.
If context runs short, finish the current step with passing checks and report
which steps are done; the coordinator resumes from there.

## Tests

- Port the page and controller tests that check behaviour.
- Scripted: open and close every dialog, menu and message box; rebind a key
  and export and import the JSON; play, seek and stop the video.

## Verification

```bash
make check lines80
make test
make test-asan
make smoke smoke-asan
```

Pass: no compiler, vet or line-length reports; all tests pass; no leaks, bad
frees or ASan reports; no window appeared on the desktop.

Also: all 18 pages have a screenshot pair and an entry in the comparison
list.
