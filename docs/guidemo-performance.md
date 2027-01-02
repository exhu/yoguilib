# guidemo: D original against the Odin port

Measured 2027-01-01/02. D is `yvidtrim` at `29aabf1`, Odin is `yoguilib` at
`c494d89`.

## Summary

- **Build:** Odin is far quicker. A clean debug build takes 0.48 s against
  7.7 s, a clean release build 9.8 s against 23.3 s. After a one line edit
  the debug figures are 0.48 s against 2.0 s, but for release D is ahead:
  6.5 s against 9.8 s, as Odin rebuilds everything.
- **Binary:** the Odin release is 1.47 MB, the D one 4.88 MB, or 2.99 MB
  built for size.
- **CPU, release:** close. Odin uses 1 to 4 % less CPU than stock D while
  animating (0.07 to 0.2 points of one core), and about 13 % less to start.
- **CPU, debug:** D uses 3 to 10 % less than Odin while animating, and about
  11 % less to start.
- **Memory:** close, set mostly by Mesa. Odin has 5 to 8 MiB more resident,
  except on the video page, where D has about 6 to 7 MiB more.

## Setup

| Item     | Value                                                  |
|----------|--------------------------------------------------------|
| CPU      | AMD Ryzen AI 7 350, 4 fast + 4 compact cores, 16 CPUs  |
| GPU      | Radeon 860M, Mesa 26.1.6                               |
| OS       | TUXEDO OS, Linux 7.0.0, on mains power                 |
| SDL      | SDL3 3.4.10, SDL3_ttf 3.2.2, SDL3_image 3.4.4          |
| D        | LDC 1.42.0 (LLVM 21.1.8), DUB 1.41.0, GCC 13.3         |
| Odin     | `dev-2026-12:4a2547a34`                                |

The machine was in normal desktop use (load average 3.5 to 6.5).

## Builds compared

| Name      | Command or flags                                          |
|-----------|-----------------------------------------------------------|
| D debug   | `dub build :guidemo --build=debug`                        |
| D release | `dub build :guidemo --build=release` (`-O3 -release`)     |
| D size    | `-Oz -release`, section GC, stripped, packed relocations  |
| Odin debug   | `make debug-guidemo` flags                             |
| Odin release | `make release-guidemo` flags (`-o:size`, stripped)     |

- "D release" is what the D project calls release. It optimizes for speed,
  while the Odin release optimizes for size. "D size" is the like for like
  build. Its C wrappers are still Meson `release`, not `minsize`.
- The debug builds are not equal in what they check. D adds `MemTelemetry`
  and `FrameTelemetry`, Odin adds the tracking allocator.
- The release builds differ in safety checks, as the projects do: D
  `-release` drops asserts and most bounds checks, Odin keeps both.

## Build time

Medians of 5 runs. The spread was within 4 % of the median (6 % for Odin
debug).

| Wall time, s                   | D debug | D release | D size | Odin debug | Odin release |
|--------------------------------|--------:|----------:|-------:|-----------:|-------------:|
| clean, everything              |    7.66 |     23.30 |  17.61 |       0.48 |         9.83 |
| clean, C wrappers already built|    7.18 |     22.56 |  17.14 |       0.48 |         9.83 |
| after a one line edit          |    2.03 |      6.48 |   4.74 |       0.48 |         9.83 |
| nothing changed                |    2.04 |      6.44 |   4.76 |       0.48 |         9.83 |
| of which final link            |    0.31 |      0.21 |   0.22 |       0.08 |         0.06 |

| Clean build         | D debug | D release | D size | Odin debug | Odin release |
|---------------------|--------:|----------:|-------:|-----------:|-------------:|
| CPU time, s         |    8.43 |     24.46 |  18.35 |       4.84 |        10.74 |
| peak RSS, MiB       |   1,290 |     1,181 |  1,163 |        799 |          659 |

- Odin has no build cache, so each build is a full one. Its three lower rows
  repeat the clean figure.
- "Clean" for D means empty `_build`, `_clibs` and DUB cache. The C wrapper
  build includes ffmpeg wrappers and C tests which guidemo does not use.
- DUB recompiles the guidemo package even when nothing changed. The edit was
  one comment line in `source/guidemo/common.d`; a change in `yguilib` would
  also rebuild the library and was not measured.
- D "final link" is the last `ldc2 -of` command run alone. Odin's is the
  `ld-link` line of `-show-timings`.
- Peak RSS is that of the largest single process.

Odin `-show-timings`, medians in ms:

| Phase          | debug | release |
|----------------|------:|--------:|
| parse files    |    25 |      25 |
| type check     |    64 |      59 |
| LLVM code gen  |   286 |   9,676 |
| link           |    78 |      55 |
| total          |   458 |   9,815 |

Debug code generation runs in parallel over modules. Release code generation
is essentially single threaded, which is nearly all of the 9.8 s.

## Binary size

| Bytes                   |    D debug | D release |    D size | Odin debug | Odin release |
|-------------------------|-----------:|----------:|----------:|-----------:|-------------:|
| as built                | 19,858,032 | 4,879,184 | 2,990,896 |  6,366,360 |    1,466,240 |
| stripped                |  4,890,352 | 3,486,424 | 2,990,896 |  3,540,456 |    1,466,240 |
| libraries loaded (`ldd`)|         18 |        18 |        18 |         13 |           13 |

## Runtime CPU

CPU time of the guidemo process as percent of one core, over 15 s after 5 s
of settling. Median of 7 runs, the apps pinned to the 4 fast cores (8 CPUs).
The compositor and the GPU are not counted.

| Scenario           | D debug | D release | D size | Odin debug | Odin release |
|--------------------|--------:|----------:|-------:|-----------:|-------------:|
| layout (animated)  |    6.77 |      5.74 |   5.76 |       7.03 |         5.67 |
| virtlist (pulses)  |    8.89 |      7.40 |   7.47 |       9.77 |         7.30 |
| canvas (animated)  |    8.15 |      6.71 |   6.96 |       8.42 |         6.53 |
| video playing      |    6.87 |      5.57 |   5.66 |       7.58 |         5.38 |
| textedit (idle)    |    0.00 |      0.00 |   0.00 |       0.00 |         0.00 |

- The middle 5 of the 7 runs lie within 0.25 points of each other.
- Without pinning, the same build varied by up to 2 times between runs, which
  hid every difference. The textedit row is from the unpinned run (3 runs).
- An idle page costs nothing in both: no CPU and no context switches.

### Startup

`--page <name> --screenshot <png>`, which draws the page, saves it after
500 ms and quits. Mean over all 18 pages of the medians of 5 runs, not
pinned.

|                  | D debug | D release | D size | Odin debug | Odin release |
|------------------|--------:|----------:|-------:|-----------:|-------------:|
| CPU time, s      |   0.171 |     0.151 |  0.156 |      0.192 |        0.132 |
| peak RSS, MiB    |   113.7 |     112.5 |  112.0 |      118.4 |        115.0 |
| wall time, s     |    0.58 |      0.57 |   0.57 |       0.61 |         0.57 |

Wall time is mostly the fixed 500 ms delay.

## Runtime memory

Resident set in MiB from `smaps_rollup`, medians.

| RSS                | D debug | D release | D size | Odin debug | Odin release |
|--------------------|--------:|----------:|-------:|-----------:|-------------:|
| layout             |   107.5 |     106.3 |  105.8 |      115.0 |        111.9 |
| virtlist           |   106.6 |     105.5 |  105.0 |      114.8 |        112.0 |
| canvas             |   108.8 |     107.5 |  106.9 |      116.2 |        112.9 |
| video playing      |   122.4 |     121.1 |  120.6 |      116.8 |        113.8 |
| textedit           |   112.8 |     111.6 |  111.2 |      121.1 |        118.1 |

Release builds, D release against Odin release:

| MiB                   | layout      | canvas      | video       |
|-----------------------|------------:|------------:|------------:|
| PSS                   | 45.7 / 51.4 | 46.6 / 52.3 | 60.5 / 53.2 |
| private dirty         | 35.5 / 41.2 | 36.3 / 42.0 | 50.2 / 43.0 |
| GPU buffers (fdinfo)  |     80 / 80 |     88 / 86 |     80 / 82 |

## Threads and wakeups

- The D process has 31 or 32 threads, the Odin one 16 or 17. The 15 extra
  threads are unnamed. Disabling D's parallel GC marking
  (`DRT_GCOPT=parallel:0`) removed only one, and their origin was not found.
- In the animated scenarios both release builds switch context 420 to 950
  times a second, within a few percent of each other. The Odin debug build
  switches 25 to 60 % less often than the D debug build.

## Method

- Runtime figures come from a private headless sway (GPU rendering, a 60 Hz
  1920x1080 output, 1280x720 window, SDL's Wayland driver). Nothing ran on
  the desktop session.
- Video playback was started by a click on "Play" through a virtual pointer.
- Screenshots of the canvas, virtlist and video pages showed the same content
  in both programs, apart from language specific wording.
- CPU time is from `/proc/<pid>/task/*/schedstat`.
- Builds ran on copies of both repositories, so neither tree was changed.
- The measurement scripts were temporary and are not in the repository.

## Not covered

- Input latency, frame times and dropped frames. For frame times of text
  drawing see the textbench table in `README.md`.
- Interaction such as scrolling, typing, page switching or resizing.
- Long runs, leaks and memory growth.
- Instruction counts: `perf` is not permitted on this system.
