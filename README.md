# yoguilib

A GUI library in Odin on SDL3 and OpenGL ES 3.0, with no C code of its own.
It is a port of the D library yguilib. Experimental.

## Requirements

- Linux; other systems are untried.
- [Odin](https://odin-lang.org), built with `dev-2026-12`.
- SDL3 3.4 or newer and SDL3_ttf, found with `pkg-config`.
- A GLES 3.0 capable driver.
- SDL3_image for guidemo, and for programs importing `yoguilib/image_ext`
  (PNG and BMP are built in).
- Optional: `libfontconfig.so.1`, for system fallback fonts.
- Release builds need glibc 2.36 or newer to run, and binutils 2.38 or newer
  to link (packed relocations).

## Make targets

| Target                     | Does                                        |
|----------------------------|---------------------------------------------|
| `make`, `make debug`       | debug builds with memory tracking           |
| `make release`             | builds optimized for size, stripped         |
| `make asan`                | debug builds with AddressSanitizer          |
| `make test`, `test-asan`   | tests, offscreen                            |
| `make smoke`, `smoke-asan` | run each example offscreen for a moment     |
| `make check lines80`       | vet all packages; list lines over 80        |
| `make bench`               | the text benchmark, offscreen               |
| `make size`                | release sizes against `build/size.txt`      |
| `make run-<program>`       | build and run on the desktop                |

Programs are `helloworld`, `guidemo` and `textbench`; `make help` lists the
per program targets. Outputs go to `build/`.

## Example

A centered button, as a program in `examples/<name>/`:

```odin
package main

import yg "../../yoguilib"
import "../../yoguilib/controls"

main :: proc() {
	ui: yg.Ui
	yg.ui_init(&ui, "Example", 320, 200)
	defer yg.ui_destroy(&ui)

	root := yg.widget_make(
		&ui,
		nil,
		{flex = yg.Flex_Container{justify = .Center, align = .Center}},
	)
	controls.button(&ui, root, {text = "OK"})
	yg.ui_set_root(&ui, root)
	yg.ui_run(&ui)
}
```

A press sends an event to the controllers; see `examples/helloworld` for a
model, a view and a controller, and `examples/guidemo` for every control.
`ARCHITECTURE.md` describes the design.

## Offscreen testing

Tests, smoke runs and the benchmark use `SDL_VIDEO_DRIVER=offscreen`, which
gives a real GLES context and opens no window. Set it yourself when starting a
program directly:

```bash
SDL_VIDEO_DRIVER=offscreen build/debug/guidemo \
	--page canvas --screenshot /tmp/canvas.png
```

guidemo takes `--page <name>`, `--screenshot <png>` and `--quit-after <ms>`.
It exits with 2 for a rejected command line and with 1 if it could not run or
write the screenshot.

Under the offscreen driver SDL cannot block while waiting for events and polls
every millisecond, so an idle program shows about 0.4 % of one core there.
On the desktop (Wayland and XWayland) an idle helloworld uses no measurable
CPU: 0 ticks of 10 ms and 5 context switches in 10 s.

## Size and speed

Measured on 2027-01-01: AMD Ryzen AI 7 350 with Radeon 860M, Mesa 26.1.6,
TUXEDO OS (Linux 7.0), SDL 3.4.10, Odin `dev-2026-12`, LDC 1.42.0. Both
libraries ran offscreen against the same SDL libraries.

- Odin: `make release` (`-o:size`, asserts and bounds checks on).
- D: `ldc2 -Oz -release`, section garbage collection, stripped, C wrappers
  built with Meson `minsize`.
- Both link with packed relocations (`-z pack-relative-relocs`).

### Binary size in bytes

| Program    |      Odin |         D | D without packing |
|------------|----------:|----------:|------------------:|
| helloworld |   371,008 | 2,051,512 |         2,326,032 |
| guidemo    | 1,462,144 | 2,978,672 |         3,335,432 |
| textbench  |   395,928 | 2,102,808 |         2,373,808 |

The D programs also load SDL3_image and fontconfig at start, the Odin ones do
not (guidemo loads SDL3_image).

`-source-code-locations:none` would save another 9 % (helloworld, guidemo) at
the price of file and line in crash messages; it is not used.

### Memory

Resident set of the release helloworld on the desktop (Wayland), in KB, from
`/proc/<pid>/smaps`. PSS splits shared pages between the processes using them.
Totals differ by a few MB between sessions.

| Part                                  |    RSS |    PSS |
|---------------------------------------|-------:|-------:|
| libLLVM, loaded by Mesa               | 51,408 | 11,635 |
| Mesa gallium driver                   | 15,656 |  3,455 |
| heap, mostly not yoguilib             | 13,496 | 13,496 |
| anonymous maps and stack              |  3,104 |  3,104 |
| other dependencies of Mesa and LLVM   |  3,412 |    422 |
| GL dispatch, X11, Wayland, drm        |  3,756 |  1,023 |
| C runtime, loader, locale             |  2,900 |     83 |
| SDL3 and what it loads at run time    |  3,500 |  1,350 |
| SDL3_ttf, FreeType, their libraries   |  1,180 |    175 |
| shader cache index, other             |    840 |    266 |
| helloworld itself, with font, shaders |    348 |    348 |
| total                                 | 99,600 | 35,357 |

- About 86 MB is resident before the renderer is created, most of it Mesa and
  LLVM, loaded with the window.
- Odin allocations peak at 1.2 MB, about 1 MiB of it a short lived buffer
  which clears the glyph atlas.
- `/usr/bin/time` does not count GPU buffers. `/proc/<pid>/fdinfo` showed
  136 MiB of GTT and 7 MiB of VRAM resident on the desktop.

### textbench

Wall time of a frame ending in `glFinish`, in ms; medians of 8 alternating
runs on a desktop with other load (load average about 6).

| Scenario   | Labels | Odin avg |  D avg | Odin p95 |  D p95 |
|------------|-------:|---------:|-------:|---------:|-------:|
| static     |    200 |     0.31 |   0.34 |     0.37 |   0.43 |
| churn      |    100 |     0.37 |   0.41 |     0.55 |   0.73 |
| many       |  1,500 |     1.58 |   1.93 |     1.98 |   2.50 |
| thrash     |  5,000 |    19.64 |  20.08 |    22.40 |  22.88 |
| multicolor |    200 |     0.30 |   0.34 |     0.36 |   0.43 |
| cjk-mix    |    100 |     0.54 |   0.57 |     0.77 |   0.82 |
| cjk-many   |  1,500 |     1.54 |   2.24 |     1.71 |   2.89 |

| Whole run           |  Odin |     D |
|---------------------|------:|------:|
| Peak RSS, MiB       | 115.4 | 136.1 |
| CPU time, s         |  1.27 |  1.66 |
| Elapsed time, s     |  1.91 |  2.10 |

GL texture memory is the same: one glyph atlas of 1 MiB, 4 MiB in `cjk-many`.
