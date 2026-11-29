# Research

Research preserves expensive, still-valid evidence: standards analysis, platform investigation,
benchmarks, and throwaway POC results. It is **evidence, not architecture or authorization**.
Current product truth is in `../vision.md`; current architecture is in `../architecture.md`.

A research document remains only while its facts are useful and its assumptions still hold. It
must state:

- evidence authority;
- first-researched and last-verified dates;
- environment and pinned revisions where relevant;
- reproducible method;
- findings separated from recommendations; and
- explicit refresh triggers.

When a dependency, SDK, requirement, or architectural assumption invalidates material findings,
the document is refreshed in full or deleted. Warning banners do not make stale facts acceptable.

Current evidence:

- [2026-11-28-first-window-on-a-mac.md](2026-11-28-first-window-on-a-mac.md): what opening the
  first and later windows costs on a Mac, against the runner's numbers. Refresh when how a window
  is built changes, on a new macOS, or on a report of a slow window.
- [2026-11-26-cloud-first-development.md](2026-11-26-cloud-first-development.md): cloud
  sessions, GitHub's macOS runners, CLAUDE.md guidance, Sparkle releases, and what latchkey and
  Otos do. Refresh when Sparkle, the `xcode-27` image or the cloud environment changes, or when
  the repository goes private again.

- [Architecture specification practices](2026-07-25-architecture-specification-practices.md)
- [macOS editor platform](2026-07-22-macos-editor-platform.md)
- [Markdown projection and compatibility](2026-07-22-markdown-projection-and-compatibility.md)
- [Image portability and safety](2026-07-22-image-portability-and-safety.md)
- [Native Markdown typography](2026-07-30-native-markdown-typography.md)
- [DISC-01 — Semantic selection anchor vs scoped ARC-009](2026-08-06-disc-01-semantic-selection-anchor.md)
- [DISC-08 — Does AppKit's Dynamic Type route reach this app's editor content?](2026-08-11-disc-08-macos-text-scaling.md)
- [COR-71 — Stage 0 local-transition probe](2026-08-20-cor-71-stage0-local-transition-probe.md)
- [COR-71 — Release performance evidence](2026-08-20-cor-71-release-performance.md)
- [Performance baseline](2026-08-21-performance-baseline.md)
- [COR-80 — Incremental/full lexer parity divergences](2026-08-22-cor-80-incremental-lexer-parity.md)
- [COR-81 — WCAG contrast conformance of the approved appearance](2026-08-22-cor-81-contrast-conformance.md)
- [COR-83 — Stage 0 process leak tooling decision](2026-08-22-cor-83-leak-tooling.md)
