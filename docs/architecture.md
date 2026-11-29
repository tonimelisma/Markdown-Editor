# Architecture

The authoritative current engineering architecture. It describes how the application is allowed
to work today. Production code, tests, this document, the design docs, and the current
requirements must agree. This document is the system overview: the drivers, the system's shape,
who owns each fact, the quality scenarios and invariants, and the glossary. Each module's design is
in its own doc under [design/](design/), listed in §4–12.

This is not a history or a proposal. Historical alternatives and experiments belong in
`research/`, decisions in [the ADRs](adr/), and work not yet done in GitHub issues. Git retains
history. Section numbers (§1–§17) and `ARC-###` invariant IDs are stable: code and tests cite them
(`Verifies: ARC-###`).

## 1. Architecture drivers

In priority order:

1. **Source fidelity:** untouched bytes and unfamiliar syntax survive.
2. **Edit integrity:** accepted input is applied exactly once at the visible selection.
3. **Native behavior:** TextKit/AppKit document, input, selection, IME, undo, spelling, Find, and
   accessibility semantics remain intact.
4. **Interoperability:** formal GFM is the only generated Markdown dialect.
5. **Deterministic failure:** ambiguity refuses atomically; no clamping, guessing, or partial edit.
6. **Responsiveness:** no user-initiated interaction blocks the main actor beyond the interactive
   budget, whichever thread the work executes on. Stated this way since COR-86: the earlier
   phrasing ("parsing and image work remains off-main") constrained *where work runs*, and was
   satisfied in full by a semantic command that dispatched a whole-document parse off-main and
   then blocked the main actor waiting for it.
7. **Maintainability:** one owner, one representation boundary, and one mutation route per concern.

These priorities resolve trade-offs. A design that is faster but can misapply input is invalid.
A design that preserves content by silently creating a second canonical representation is invalid.

## 2. System shape

The app is a native Swift 6 macOS document application:

- `NSDocument` owns each open Markdown document.
- SwiftUI owns document-content composition. A window-scoped native AppKit command surface owns
  the menu and `NSToolbar` presentation.
- Narrow AppKit adapters host two persistent TextKit 1 `NSTextView` editors.
- Source mode uses literal Markdown plus an independent incremental lexical highlighter
  ([source editor](design/source-editor.md)).
- WYSIWYG uses attributed rendered content compiled from pinned direct cmark-gfm semantics and
  exact concrete-source coordinates.
- Image placement is one editor-neutral transaction used by paste, drag-and-drop, and Add Image.
- Parser, source-index, projection compilation, image inspection, and image decoding run
  from immutable snapshots away from the main actor.
- `AppUpdater` is the only owner of Sparkle and of the application's only network access, the
  update check (REQ-030, REQ-033; [app shell](design/app-shell.md)).

TextKit 2, hidden-delimiter storage, an AST or rich text as canonical state, whole-document rich
serialization, web contenteditable, and duplicate image pipelines are not part of the architecture.

## 3. Authority and state

Every mutable fact has exactly one owner.

| State | Kind | Sole owner | Persistence |
| --- | --- | --- | --- |
| Markdown bytes/text | canonical | `MarkdownDocument` | file |
| Source revision | canonical ordering token | `MarkdownDocument` | process lifetime |
| File URL/location generation | canonical document identity | `MarkdownDocument` | document session |
| Undo/redo history and typing groups | canonical history | `MarkdownDocument` | document session |
| Active mode | window state | `EditorSession` | window lifetime |
| Source selection/affinity/scroll | mode state | `EditorSession.SourceModeState` | window lifetime |
| WYSIWYG selection/affinity/scroll | mode state | `EditorSession.WYSIWYGModeState` | window lifetime |
| Presented WYSIWYG text, attributes, coordinate map, revision | derived presentation snapshot | `EditorSession` | replaceable |
| Authoritative parse tree/projection | derived reconciliation result | `EditorSession` | replaceable |
| Marked text/IME composition | transient native input | active `NSTextView`, coordinated by session | one composition |
| Image-placement selection | immutable operation intent | placement operation | one operation |
| Decoded image cache | derived bounded cache | `ImageDisplayService` / `ImageDisplayCache` | replaceable |
| Diagnostic run record | derived append-only evidence | `DiagnosticLog` | one file per application run |
| Asset files | external ordinary files | user/filesystem | persistent outside app state |

Rules:

- Canonical, derived, provisional, and transient state are distinct types or fields.
- `EditorSession` owns mode state directly. There is no second view-state owner, type alias, raw
  domain enum, or compatibility selection model.
- The document never stores projection-domain selections.
- A view may report native state; it does not become the authoritative owner of session state.
- Ownership and publication are separate concerns. Session state is published to SwiftUI only
  when a view body renders it. Selection, affinity, scroll offset, the authoritative tree, and
  the one-shot selection instruction are session-owned and unpublished; mode, presentation
  snapshot, and resolved images are session-owned and published.
- Publishing state that no view renders is forbidden: it invalidates the view graph for a fact
  the graph does not consume.
- A parser result is never canonical and may be discarded without data loss.
- Presented WYSIWYG text and its coordinate map are one indivisible snapshot with one revision.

## 4–12. Design docs

Each module's design lives in its own doc under [design/](design/). Its first line under the title,
`GOVERNS:`, lists the source paths it owns; `script/design-check` fails unless every file under
`Markdown Editor/` and `Scripts/` is governed by exactly one design doc. Section numbers §4–§12 are
kept inside the doc that holds them.

| Design doc | Sections | What it owns |
| --- | --- | --- |
| [Document, persistence and undo](design/document.md) | §9, §9b, §10 | `MarkdownDocument`: load, save, external file changes, undo grouping |
| [Parsing and the source index](design/parsing.md) | | cmark-gfm confinement, the AST, source spans, parse scheduling |
| [Projection model and coordinates](design/projection.md) | §4, §6 | source and projection coordinates, revisions, projection atoms, the oracle |
| [WYSIWYG editing and the transaction kernel](design/editing.md) | §5, §9a | edit transactions, literal typing, Return and Backspace, selection classification, semantic planning |
| [Editor session and native integration](design/native-editors.md) | §8 | `EditorSession`, the TextKit adapters, origins, IME, scroll state |
| [Source editor and highlighting](design/source-editor.md) | | Source mode and its incremental lexical highlighter |
| [Typography and presentation](design/presentation.md) | §7 | typography tokens, attributed presentation, storage patches |
| [Commands, menus and toolbar](design/commands.md) | | the window-scoped command model, menu bar, `NSToolbar`, link sheet |
| [Image placement and display](design/image-placement.md) | §11 | the placement transaction, `assets/`, image display |
| [Instrumentation and diagnostics](design/diagnostics.md) | §12 | the run log, watchdog, performance sampling, benchmark |
| [App shell and updates](design/app-shell.md) | | the app, its delegate, `Info.plist`, `AppUpdater` |
| [Process-level verification](design/verification.md) | | the gate, smoke run, screenshots, leak run, agent drive |
| [Release](design/release.md) | | building, signing and publishing an update |

## 13. Quality scenarios

| ID | Scenario and measure |
| --- | --- |
| ARC-Q01 | Given a current editable WYSIWYG snapshot, 100 consecutive accepted insertions appear exactly once and in order; zero are refused merely because authoritative parsing is pending. |
| ARC-Q02 | A WYSIWYG edit either advances source and presentation together before return or changes neither. No observable state contains new source with an editable old projection. |
| ARC-Q03 | A stale parse, projection, image decode, load, or placement result performs zero state applications. |
| ARC-Q04 | Opening and saving without edits preserves the byte fixtures exactly, including empty, BOM, CRLF, and Unicode cases; invalid UTF-8 refuses. |
| ARC-Q05 | On the approved 100,000 UTF-16 corpus in Release: complete native-input callback p95 <8 ms, complete mode transition p95 <16 ms, and off-main parse/index/semantic-projection p95 <100 ms; every gate proves a nonzero sample count. |
| ARC-Q06 | Parser, source-index, projection compilation, image inspection/decode, exact-copy hashing, and file I/O do not execute on the main actor. |
| ARC-Q07 | Every supported presentation atom satisfies the oracle; every unsupported, cross-cell, mixed-domain, or unprovable selection refuses without mutation. |
| ARC-Q08 | Mode changes preserve each mode's logical selection/affinity/scroll and never change source. |
| ARC-Q09 | File-backed PNG/JPEG/GIF/HEIC/HEIF fixtures retain exact bytes and metadata; display decoding creates no intermediate JPEG or PNG. |
| ARC-Q10 | Instrumentation proves routing, revision, result, refusal class, and timing, and cannot represent document content, selected content, URLs, descriptions, filenames, or paths. |
| ARC-Q11 | Opening a document and leaving the window idle performs a bounded number of editor-host view updates and settles; sustained reconciliation without user input is a reported fault. |
| ARC-Q12 | Launching the built application on a fixture document produces a parseable run log whose host-update count is bounded, contains no fault, and ends with a clean-exit record. |
| ARC-Q13 | Launching the built application on a rich fixture, capturing exactly one screenshot of only its own on-screen window, and closing it produces the same clean, bounded run log as ARC-Q12, plus one image containing no on-screen content outside that window. |
| ARC-Q14 | Constructed attributed presentation proves the approved body, heading, paragraph, list, quote, code, table, thematic-break, image, and raw-HTML semantic styles in Light and Dark appearance without changing the rendered string or source. |
| ARC-Q15 | At narrow, default, and wide constructed TextKit container widths, the reading measure/insets, hanging list indentation, nested depth, block spacing, and image bounds satisfy the approved typography tokens without clipped content. |
| ARC-Q16 | One ordinary accepted WYSIWYG insertion performs one bounded attributed-storage edit and no full-storage replacement; initial load and recovery are the only full-replacement routes. (A third route for an explicit typography change was declared here and had no caller — user-selectable typography is post-MVP — so it was deleted rather than left as an invariant describing something that could not happen.) |
| ARC-Q17 | Releasing or detaching 100 editor sessions leaves zero live sampler timers; a main-actor stall writes its threshold record before recovery; terminal close completes without waiting on a main-actor hop. |
| ARC-Q18 | Given many revisions while one parse holds the parser lock, only the running revision and newest pending revision may enter parsing; all older pending revisions are discarded before source copy/cmark work. |
| ARC-Q19 | A referenced regular image above 256 MiB is rejected before full read, mapping, hashing, or decode, while accepted images retain the 64 MiB decoded-cache bound. |
| ARC-Q20 | Every semantic formatting action has one window-scoped command route, matching menu and toolbar presentation, shared validation, and no application-modal formatting dialog. |

## 14. Architectural invariants and proof

| ID | Invariant | Required proof |
| --- | --- | --- |
| ARC-001 | One canonical source, revision, URL generation, and undo owner: `MarkdownDocument`; all editor inputs cross `EditorTransactionKernel` before the document commit. | type/API inspection; `EditorTransactionKernelTests`; document transaction tests |
| ARC-002 | One session-owned typed state per editor mode; no parallel compatibility state. | compiler types; documentation/source conformance check |
| ARC-003 | Presented string, attributes, structure, coordinate map, and revision form one snapshot. | snapshot construction API; oracle |
| ARC-004 | Editable WYSIWYG always matches current canonical source/location identity. | state-machine tests and traces; `EditorTransactionKernelTests` |
| ARC-005 | Accepted WYSIWYG edits advance source and presentation synchronously and exactly once. | `acceptedEditAdvancesSourcePresentationSelectionAndUndoOnce`; `LocalTransitionDomainTests`; rapid-input property tests; concrete Release corpus |
| ARC-006 | Background reconciliation cannot overwrite newer state. | adversarial generation tests and traces |
| ARC-007 | Coordinate conversion is exact or refused; never guessed or clamped. | typed APIs; projection oracle; generated fixtures |
| ARC-008 | Literal typing and semantic formatting are separate commands. | punctuation/context fixtures; toolbar tests |
| ARC-009 | Content mutation (insertText/deleteBackward/replaceTableCell) that is unsupported, mixed, cross-cell, or unprovable refuses atomically; `reshapesWholeLine` block identification is total via enclosing `PresentationBlock` (`caretLocation ∈ projectionRange`; `tableCell` stays exact). | exhaustive selection-classification tests + block-identification totality tests |
| ARC-010 | All text changes and history use one document-owned source mutation path behind the transaction kernel. | `everyInputRouteUsesEditorTransactionKernel`; API restriction; history tests |
| ARC-011 | Mutable document/AppKit state remains main-actor-owned; background work uses immutable values. | Swift 6 complete-concurrency clean build |
| ARC-012 | Image entry points share one exact-copy, contained, non-destructive transaction. | route tests; filesystem adversarial suite |
| ARC-013 | Programmatic view updates cannot masquerade as user input or alter undo grouping. | explicit origin type; callback tests |
| ARC-014 | No production or verification claim depends on manual or UI testing. | target/source conformance check |
| ARC-015 | Editor-host view reconciliation publishes no session change and captures no live AppKit state; unrendered session state is never published. | reconciliation re-entrancy counter; zero-mutation and zero-publication host update tests |
| ARC-016 | Diagnostic payloads cannot represent document content, URLs, descriptions, filenames, or paths. | closed payload value type without a string case; encoder tests |
| ARC-017 | Every user-visible failure or warning alert has a corresponding diagnostic record. | `alert` is `private(set)`; `presentAlert(_:reason:)` is its only assignment route (compiler-enforced); structural conformance test |
| ARC-018 | Typography is derived from semantic inline/block presentation plus immutable tokens and never changes canonical source, history, or coordinate meaning. | attributed-presentation semantic tests; source-before/after equality |
| ARC-019 | An ordinary accepted WYSIWYG edit applies one validated attributed patch and performs no full-storage replacement. | instrumented `NSTextStorage` component test; `TextStorageApplierTests`; `PerformanceBoundaryTests`; concrete Release corpus |
| ARC-020 | Performance samples are lifetime-owned, bounded, honestly named, and include every synchronous operation claimed by their boundary. | sampler lifetime tests; nonzero Release evidence; boundary-spy tests |
| ARC-026 | One explicit sendable intent identity owns all downstream work across actor, task, GCD, parser, presentation, and terminal lifecycle boundaries; late or cancelled work is typed and durably emitted. | `COR69IntentMeasurementTests/editorSessionRouteRetainsIntentThroughParse()`; `asyncAndGCDWorkRetainTheExplicitIntent()`; `presentationLeaseDefersTerminalLedger()`; `lateWorkAfterFinishIsTypedOrphan()`; process smoke diagnostics |
| ARC-021 | A main-actor stall can be made durable without scheduling the report onto the main actor, and terminal durability never waits on a main-actor hop. | blocked-main component test; bounded terminal-close test |
| ARC-022 | Superseded pending parses do not enter source-copy/cmark work after the parser lock becomes available. | deterministic scheduler/lock test with controlled generations |
| ARC-023 | `ImageDisplayService` derives references from the canonical parse tree, establishes metadata identity before bulk I/O, includes destination, revision, location generation, pixel target, backing scale, and appearance in its request/cache contract, coalesces identical in-flight work, and rejects over-limit encoded files before bulk read/hash/decode. | `ImageDisplayServiceTests`; production-route cache telemetry; over-limit sparse-file and file-operation-spy tests; scanner deletion gate |
| ARC-024 | Menu and native toolbar are presentations of one window-scoped command model with shared validation. | command-router tests; menu/toolbar construction inspection |

**Reserved identifiers — approved but not yet true, and therefore not invariants of this
architecture.** They are recorded here so no later increment reassigns them:

| Identifier | Reserved by | Becomes an invariant when |
| --- | --- | --- |
| `ARC-025` | COR-81 (accessibility semantics) | that increment lands |
| `ARC-Q21` | COR-81 (accessibility semantics) | that increment lands |
| `ARC-Q22` | COR-68 (proof architecture v2) | every retained `Done` claim has an observed production mutation that turns its cited behavior proof red |
| `ARC-Q23` | COR-81 (contrast conformance) | that increment lands |
| `ARC-Q24` | DISC-08 / REQ-140 (text-scaling boundary) | only after a new documented third-party platform API or separately approved in-app scaling requirement; currently Deferred |
| `ARC-Q25` | COR-81 (reduced motion/transparency/increase contrast) | that increment lands |
| `ARC-Q26` | COR-83 (process lifecycle) | a Stage 0-selected deterministic tool proves zero process leaks |

### ARC-028 — one undo vocabulary for both editors

Every user-visible undo action name comes from `UndoActionName`. Source mode and WYSIWYG mode plan
edits through separate domains, and the same operation must read the same way in the Edit menu
from either; before COR-92 these were literals at nineteen sites across seven files with nothing
tying the two domains' copies together. A new undoable operation names itself in that enum.

### ARC-027 — the document is the only filesystem observer

External file events reach the application through `MarkdownDocument`'s `NSFilePresenter`
callbacks and nowhere else. `ExternalChangeDomain` classifies them without touching the
filesystem, and no editor adapter, session, or view observes files. One owner, one route.

## 15. Architecture change gate

An implementation plan may conform to this architecture; it may not silently redefine it.

Changing an `ARC-###` invariant requires, before production code:

1. a reproduced counterexample or new constraint;
2. fresh research, including real API probes when platform behavior matters;
3. credible options compared against the architecture drivers and quality scenarios;
4. a decision recorded in [the ADRs](adr/) by `../CLAUDE.md` §7's method — criteria, alternatives,
   ranking, choice, and where the choice is worse than a rejected option;
5. an atomic update to this document or the design doc that governs the code, and to the affected
   requirements;
6. a new or changed executable proof that would fail under the old behavior; and
7. deletion of the displaced production path in the same build.

There are no architectural compatibility shims, indefinite migrations, exceptions, or
supersession documents. The working tree states current truth; Git records history.

## 16. Current risks

- Concrete inverse mapping remains the hardest part of delimiter-free WYSIWYG editing.
- AppKit delegate callbacks are reentrant and include programmatic selection notifications.
- `@Published` invalidates on assignment, not on change. A write to observed session state from
  inside view reconciliation is self-sustaining and presents as sustained CPU use rather than a
  hang; only the re-entrancy counter and host-update instrumentation make it visible.
- Tables combine presentation structure with escape-sensitive source spelling.
- cmark semantic literals may normalize source spelling; source positions plus a concrete decoder
  are required before claiming editability.
- Full projection compilation is fast enough off-main but not an acceptable dependency between
  consecutive keystrokes. Complete attributed-storage replacement is likewise forbidden on the
  ordinary local-edit path.
- Ordinary WYSIWYG planning still reaches a synchronous full-document parse/compile route before
  the pure kernel reduction. COR-70 creates the transaction seam and preserves the originating
  intent through that plan; COR-71 then replaces the full-document work with a bounded local
  transition plus identity-checked asynchronous authority.
- Source highlighting uses a cached UTF-16 line index and per-line lexical state. COR-72 propagates
  fence and multiline-strikethrough state only until the cached tail is lexically stable; the
  production route never performs whole-source tokenization for an ordinary edit. Initial cache
  seeding batches line-local Markdown rules under one `MarkdownHighlighter` actor hop, while
  ordinary edits still lex only invalidated lines.
- Native `NSTextTable` currently keeps the WYSIWYG editor on the TextKit 1 compatibility path. A
  TextKit 2 migration requires a separate table, attachment, selection, IME, and performance POC.
- Dense semantic typography makes patch boundaries more demanding: a local source edit can change
  paragraph or list structure beyond the replaced characters, so the patch planner must expand
  to the smallest complete affected semantic blocks and otherwise choose explicit recovery.
- Image placement interacts with external files and asynchronous providers; containment and
  identity-pinned rollback remain mandatory.
- Display cache identity must be established before bulk I/O. Full SHA-256 is correct for exact-copy
  asset collision naming but not as a display-cache lookup precondition; sampled digests and MD5 are
  not correctness identities. COR-73 creates the single display owner.
- COR-69 is current architecture: one explicit sendable intent identity is retained through parser,
  presentation, actor, task, and GCD boundaries; presentation leases defer terminal ledger closure
  until downstream work finishes; late or cancelled work is typed and durably emitted; frame
  acknowledgements are generation-safe; and the benchmark matrix and provenance-bound baseline are
  structurally and operationally verified. The cited tests were observed passing before ARC-026 and
  REQ-123/125/128 were promoted to current truth.
- macOS's Accessibility ▸ Display ▸ Text Size preference has no documented, observable third-party
  API (`docs/research/2026-08-11-disc-08-macos-text-scaling.md`); the approved fixed typography default
  ([§7](design/presentation.md)) has no platform-provided route to user scaling. REQ-140 therefore remains `Deferred` rather
  than pretending structural absence is a delivered feature. Any future animation or translucent view must gate on
  `NSWorkspace.shared.accessibilityDisplayShouldReduceMotion` /
  `...ShouldReduceTransparency`; COR-81 makes that policy executable and closes the semantic,
  keyboard, contrast, and display-preference matrices together.

## 17. Glossary

- **Accepted edit:** a fully validated operation whose source mutation commits.
- **Authoritative reconciliation:** a full parse/index/projection built from canonical source and
  applied only after complete identity checks.
- **Canonical:** state whose loss or replacement changes the document's meaning.
- **Derived:** state rebuildable from canonical source.
- **Presentation snapshot:** the indivisible WYSIWYG rendered content, attributes, structure,
  coordinate map, and revision.
- **Presentation transition:** a synchronous exact update that keeps WYSIWYG editable immediately
  after an accepted edit.
- **Presentation patch:** a validated attributed replacement derived from two complete snapshots;
  it is an application instruction, never partial authority.
- **Semantic block:** a projection-level paragraph, heading, list item, quote, code block, table,
  thematic break, image block, or literal fallback carrying layout meaning but no AppKit objects.
- **Projection:** delimiter-free rendered representation derived from Markdown source.
- **Refusal:** a typed no-mutation outcome returned before any partial source or view change.
- **Source mutation:** one exact, versioned UTF-16 replacement owned by the document.
- **Transient:** native interaction state such as marked text that is not serialized.
