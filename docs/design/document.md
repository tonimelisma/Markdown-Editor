# Document, persistence and undo

GOVERNS: `Markdown Editor/MarkdownDocument.swift`, `Markdown Editor/MarkdownDocumentData.swift`, `Markdown Editor/DocumentActionInterface.swift`, `Markdown Editor/DocumentSaveBridge.swift`, `Markdown Editor/ExternalChangeDomain.swift`, `Markdown Editor/HistoryPatch.swift`, `Markdown Editor/UndoActionName.swift`, `Markdown Editor/SourceMutation.swift`, `Markdown Editor/SourceTransactions.swift`

`MarkdownDocument`, an `NSDocument`, owns each open file's canonical source, its revision, its
location generation and its undo history ([architecture](../architecture.md) §3). This doc says
how it loads, saves, observes its file and groups undo.

## 9. Document and concurrency model

- `MarkdownDocument` is main-actor-owned mutable state.
- Reads use AppKit's default serialized `NSDocument` behavior. The app keeps no long-lived second
  text mirror and no asynchronous load gate.
- Swift imports the data-read override as `nonisolated`, but AppKit performs background document
  opening only when the subclass opts into concurrent reads. The override asserts the main thread
  under the retained default and enters `MainActor.assumeIsolated` for the canonical load.
- Saves write asynchronously (`canAsynchronouslyWrite`).
- A File command, Save included, ends the front document's typing group before it starts, and
  when that ends a group the command starts on the next turn of the main queue. So does a close's
  review (`canClose`), which ⌘W, the close button and Quit's review of unsaved documents reach. AppKit counts the
  ended group in an activity of the document's own, queued on the main queue; a command started
  in the same turn waited synchronously for it, holding the main thread it needed. `save(to:ofType:for:completionHandler:)`
  takes the bytes to write on the main actor before AppKit starts, and keeps them until the next
  save replaces them: AppKit completes a save stopped for the conflict alert, then writes on Save
  Anyway without a second `save(to:…)`. On AppKit's background thread, `writeSafely` releases the
  main thread at once (`unblockUserInteraction`), and `data(ofType:)` returns those bytes. It never
  reads the document there, and throws if it has no snapshot. On the main thread, `data(ofType:)`
  reads the document itself, so a write there, such as a duplicate's, is never an earlier save's. Serialized writes held the main thread for
  every autosave, 133–413 ms on a runner, while the person typed ([ADR 0023](../adr/0023-saves-write-in-the-background-from-bytes-taken-as-the-save.md)).
- A failed executor assertion is an architecture counterexample, not permission to restore a
  long-lived mirrored source.
- `save(to:ofType:for:completionHandler:)` is the AppKit override every save that determines a
  destination routes through — manual Save, Save As, autosave-in-place, and the delegate-based
  `DocumentSaveBridge` this app's own operation-scoped `saveDocument()` uses — verified
  empirically rather than assumed, and confirmed to run on the main actor. It is where save
  outcome (REQ-100) is recorded for that case. `saveDocument()` separately detects and records
  a save that never reaches it at all — the user cancelling the Save panel for an untitled
  document through this app's own bridge — by comparing a sequence counter before/after.
- **Known gap:** the stock, unoverridden `save(_:)` selector Cmd+S invokes decides whether to
  show a Save panel and calls `runModalSavePanel(for:delegate:didSave:contextInfo:)` before ever
  reaching `save(to:ofType:for:completionHandler:)`. Cancelling that panel for an untitled
  document through the plain Cmd+S/File-menu path (as opposed to this app's own `saveDocument()`
  bridge) is therefore not currently recorded. Closing this fully would mean overriding
  `runModalSavePanel` itself — deeper, unresearched AppKit surface than this increment's
  approved scope covers, and a heavier proof burden. This is a narrower gap than it may sound:
  a cancelled save is a deliberate user choice, not a failure needing a diagnostic.
- Reading a URL that itself cannot be read — file removed, unreadable, permission denied — is
  recorded by the URL-based `read(from:ofType:)` override, distinct from the Data-based
  override's invalid-UTF-8 content failure; a private flag distinguishes the two so a content
  failure (which the Data-based override already records) is never double-recorded.
- A document's own history of "has `read(from:ofType:)` ever run on this instance" cannot
  distinguish an initial load from a revert in one specific case: a document saved for the
  first time while still untouched (Save never advances `sourceVersion`) and then reverted is,
  from that instance's own perspective, its first-ever read too. `revert(toContentsOf:ofType:)`
  is NSDocument's dedicated entry point for "Revert to Saved" — distinct from the initial-open
  path — and is overridden solely to flag that an in-flight read is a revert regardless of
  instance history. Unlike the `nonisolated` read/data overrides, this one is main-actor-isolated
  in the current SDK; it needs no `MainActor.assumeIsolated` hop.
- Background work receives immutable `Sendable` value snapshots only.
- Background work never captures a mutable document or AppKit object.
- Results publish on the main actor only after complete source revision, location generation, and
  operation identity checks.
- Identity checks remain the correctness boundary. Cancellation and coalescing are additionally
  required to prevent obsolete work from consuming unbounded time ahead of the latest revision.
- Swift 6 complete concurrency warnings are failures, including warnings in tests.

## 9b. External file changes

The product's first objective is trustworthy files, and its whole thesis is that there is no
library: the user runs `git checkout`, edits in another editor, and syncs the folder. Until COR-87
no requirement described what happens then, and `MarkdownDocument` overrode thirteen `NSDocument`
members without one file-presenter callback among them. The behaviour was whatever AppKit
inherited, and nobody had observed it.

**Ownership.** `MarkdownDocument` is the only component that observes the filesystem for the
document; no editor adapter does (`ARC-027`). `ExternalChangeDomain` is a pure, filesystem-free
classifier, so the matrix is decided without I/O.

**The matrix.** `ExternalChangeDomain.outcome(for:local:)` is total over
`ExternalFileEvent × LocalEditState`:

| | contents changed | deleted | moved |
| --- | --- | --- | --- |
| **clean** | reload, restoring the caret clamped into the new text | retain content, mark unsaved | follow, re-resolve asset base |
| **dirty** | retain local edits, mark conflicted | retain content, mark unsaved | follow, re-resolve asset base |

No cell discards unsaved content, and `reloadPreservingSelection` — the only outcome that replaces
the buffer — is unreachable while anything is unsaved. That is asserted, not merely arranged.

**Conflict is a state, not a resolution.** `hasUnresolvedExternalChange` records that the file and
the buffer disagree. Nothing resolves it automatically: a save resolves it in favour of the buffer
and a revert in favour of the file, and both are the user's action. Choosing a winner
automatically would discard someone's work, which the objective ordering forbids.

**Movement re-resolves assets.** `fileURL` already advances `locationGeneration` on change, and
that generation is what invalidates cached image resolution — so following a move re-resolves
`assets/…` against the new parent without a second mechanism.

**Proof boundary, stated plainly.** `MarkdownDocument.autosavesInPlace` is `false` under XCTest
(AppKit autosave races Swift 6 isolation in the test host), and the file-presenter machinery
depends on it. A test that wrote through `NSFileCoordinator` would therefore observe a
configuration that never ships and would pass regardless of the production behaviour. The
presenter overrides are consequently one line each over `applyExternalChange`, which is what the
tests drive. **That AppKit delivers those callbacks in the shipping configuration is not covered
by an automated proof** — the same class of documented gap as the Save-panel cancellation in §9.

## 10. Undo and selection

- All source changes use one document-owned mutation route.
- Typing coalesces until a real boundary: user selection change, mode change, focus/action
  boundary, or discrete command.
- Programmatic selection notifications do not create boundaries.
- Toolbar actions, task toggles, link edits, image insertion, and table edits are discrete unless
  explicitly defined as typing.
- History stores source-domain before/after selections with the patch.
- Undo and redo validate current content, apply exactly once, and publish one one-shot selection
  restoration.
- Asset files are not part of text undo.
- AppKit counts a change only when an undo group closes, and a typing group stays open while
  typing goes on. A typing group holding edits therefore makes the document edited
  (`isDocumentEdited`), for external writes and the close prompt alike.
- An undo group is never ended inside one of NSDocument's activities (close, revert, the write of
  a save). Ending one posts the did-close-group notification. NSDocument answers by updating its
  change count with synchronous waiting, which, inside its own activity, waits forever: closing a
  window after typing hung the app. Save and Save As end the typing group at their entry, before
  the activity starts. Close and load drop it, since its history is dropped or cleared.
