# TODO

- Debug check for views that write to shared models. Odin has no `const`
  pointers, so a view can change a field through `Model_Reader` by mistake;
  the assert against commits during presentation does not see this, and the
  UI silently shows stale values. Idea: under `when ODIN_DEBUG`, compare the
  contents of registered models before and after the view callbacks of a step
  and assert with the model's type name. Strings, slices and maps need more
  than a byte comparison. Context: model store and present phase,
  phase 05 of plan `odin-port`. Postponed: not needed for the port, and
  it requires the model store first.
- Canvas re-uploads gradient stop uniforms on every draw
  (`yoguilib/render/paint_pipeline.odin`); D cached them. Postponed until a
  benchmark shows it matters.
- fontconfig stays loaded for the whole run (`yoguilib/render/fontconfig.odin`);
  D freed its configuration at quit. Only matters for leak checkers.
- `ui_run` disposes all models, including `ui.settings` and
  `ui.window_metrics`, so a second `ui_run` on the same `Ui` runs without
  them (`yoguilib/ui.odin`). Postponed: one run per `Ui` is the normal use.
- Untested: gamepad open and close, finger events (needs a touch device),
  SDL events injected through `ui_run`, the Wayland/X11 pinch branch.
- Input behaviour edge cases from the D tests have no Odin test: theme switch
  during a state look fade, attach and scroll edge cases, focus ring drawing,
  screenshot name collisions (`tests/gl/input_test.odin`). Postponed: the
  main behaviour of each system is covered.
- Cursor capture, lock, warp and system cursors only ran offscreen; check
  them against a real pointer.
- The installed `odinfmt` rewrites many committed files and leaves lines over
  80 columns, so `make fmt` is unsafe to run on the whole tree. Check
  `odinfmt.json` against the tool version.
- Caret measurement is quadratic in the text length
  (`yoguilib/text_edit.odin`), as in D. Fine for single-line fields; revisit
  with multiline edit.
- The update checker and `widget_dump` do not cover the text edit and text
  view components (debug builds only).
- A tooltip timer firing before the next render hit-tests the previous
  frame's visible list, so a newly covering widget lets the tooltip show
  briefly and fade out (`yoguilib/tooltip_system.odin`).
- An open popup menu does not follow command state changes, as in D
  (`yoguilib/controls/popup_menu.odin`).
- Ctrl+C with no selection in a focused selectable text can fall through to
  an unfocused scrollable textbox's copy.
- Check the other views' `destroy` procs for reads of widget-owned models,
  which are already disposed then; ASan did not catch the one found in the
  file dialog.
- File dialog tests not covered: leaving captured mode, an `any_key` binding
  in a dialog, nested blocking contexts, hiding the preview by the resize
  grip, most access keys. Filter globs do not support `{a,b}` braces.
- A video stream whose views are all released and then shown again while
  paused stays blank until a seek or resume, as in D: the texture is freed
  but the generation stays marked as seen (`yoguilib/video_stream.odin`).
- `widget_dump` does not list the video component, and the update checker's
  `.Video` group has no test.
- Under `-sanitize:thread`, running all video tests together makes 4 timing
  assertions fail (thread joins take about 12 s); cause unknown. One race is
  reported inside SDL3's own hashtable.
- `Widget` has no slot for user components, so a custom system keeps its own
  list keyed by `Widget_Handle` (see `examples/guidemo/shimmer_system.odin`).
- Unfocused key bindings cannot be tested headless.
- `scrollbar_model_set` commits by itself, so calling it inside an open
  `model_edit` asserts.
- `-disable-assert` crashes the Odin compiler (`dev-2026-12`) when building
  guidemo; retry with a newer compiler.
- textbench RSS grows more than D's in two scenarios (cjk-mix at end +13.0 vs
  +9.6 MiB, thrash after the first frame +9.1 vs +3.7 MiB), though the peak
  is lower. Not investigated.
- The guidemo file preview thumbnails (`filedialog_preview.odin`) have no
  test or screenshot.
