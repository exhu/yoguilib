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
