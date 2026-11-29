# The first window's cost on a Mac

- **Authority:** evidence only. It answers whether opening a window on a Mac people use needs
  work; it decides nothing beyond that.
- **First researched:** 2026-11-28
- **Last verified:** 2026-11-28
- **Environment:** an Apple M1 Pro Mac, macOS 27.0.1, Xcode 27.2 (27B52), main at
  7bc480e. The machine was busy with other builds throughout: load averages of 16 to 75 on 8 cores.
  Every number below is therefore an upper bound for an idle Mac.
- **Method:** a temporary probe, since removed, timed `MarkdownDocument.makeWindowControllers()`
  and, separately, `showWindows()` followed by `displayIfNeeded()` on the first window (its first
  layout and first draw, which otherwise run on the next turn of the run loop), with
  `DispatchTime.now().uptimeNanoseconds`, and appended each to a file. The bundle was the
  hardened Release app, built and signed as `repeat-smoke.yml` builds it (`xcodebuild -configuration
  Release` with `Scripts/lib/build-settings.sh`, then `Scripts/adhoc-harden.sh`), launched by
  `SMOKE_APP=… Scripts/smoke-test.sh` on `smoke-basic.md`, the same launch a runner's numbers come
  from. A smoke launch skips restoring a saved window frame, so that first layout lands in
  `showWindows`, not in `makeWindowControllers`. For later windows, the probe asked
  `NSDocumentController` for three new documents 0.7 s apart after the first window opened.
- **Refresh triggers:** a change to how a window is built (`MarkdownDocument.makeWindowControllers`,
  `ContentView`, the toolbar, either editor's construction), a new macOS major version, or a
  report of a slow window from someone using the app.

## Findings

| Launch | `makeWindowControllers` | `showWindows` + first draw | Window on screen |
| --- | --- | --- | --- |
| First launch after the build (2 runs) | 155 ms, 110 ms | 214 ms (1 run) | about 0.3 s |
| Later launches, first window (19 runs) | 65–77 ms, median 71 ms | 138–149 ms (7 runs) | about 0.21 s |
| Second to fourth window in one process (9 windows) | 9–12 ms | 73–82 ms | under 0.1 s |

For comparison, on GitHub's `xcode-27` runner the same call took 240–280 ms on a warm launch and
2.9 s on the first launch after a boot (ADR 0014; repeat-smoke 45924758118). This Mac, under load,
is about 3.5 times faster on a warm launch, and its first launch after a build costs 1.5 to 2 times
a warm one, not ten. The runner's first-launch stall is the runner's cold, throttled disk, as ADR
0014 concluded; a Mac in use does not show it.

Every launch's smoke verdict passed; the multi-window runs failed the smoke verdict only because
the probe opened documents the smoke run does not expect.

## Recommendation

Nothing worth doing. A first window is on screen in about a fifth of a second after the app asks
for it, and every later one in under a tenth, on a loaded machine. What is left is SwiftUI's first
layout of the window's content, with no hotspot (ADR 0027), which the product keeps (ADR 0029); the
largest remaining idea, building the Source editor lazily, was worth 10–20 ms on a runner (ADR
0016), a few milliseconds here.
