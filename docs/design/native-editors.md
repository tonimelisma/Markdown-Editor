# Editor session and native integration

GOVERNS: `Markdown Editor/EditorSession.swift`, `Markdown Editor/EditorModeState.swift`, `Markdown Editor/EditorUpdateOrigin.swift`, `Markdown Editor/EditorHost.swift`, `Markdown Editor/ContentView.swift`, `Markdown Editor/WindowAccessor.swift`, `Markdown Editor/WYSIWYGEditor.swift`, `Markdown Editor/PastePolicy.swift`, `Markdown Editor/TextStats.swift`

`EditorSession` owns a window's mode, each mode's selection and scroll, and the presented
snapshot ([architecture](../architecture.md) §3). SwiftUI composes the window's content
(`ContentView`, [ADR 0029](../adr/0029-a-document-window-s-content-stays-swiftui.md)), and
`EditorHost` hosts the two persistent TextKit 1 editors.

## 8. Native editor integration

- Both TextKit 1 editors exist for the window lifetime. Mode changes alter visibility and focus;
  they do not recreate views or rewrite source.
- View reconciliation is a pure reader of session state. `updateNSView` rebinds references,
  applies a newer presentation snapshot, restores a pending one-shot selection, and applies a
  mode change. It publishes nothing and captures no live AppKit state.
- Applying a mode is driven by an actual mode change, not by reconciliation. Reconciling an
  unchanged mode performs no work and mutates no session state.
- Live native selection, affinity, and scroll offset enter the session only from real AppKit
  event callbacks — selection-change and bounds-change notifications — and only under
  `nativeUserInput` origin. Programmatic restoration never writes back.
- WYSIWYG is enabled only when its presentation snapshot matches current source/location state.
  Otherwise it is visibly unavailable until a current snapshot exists; stale rich content is
  never editable.
- `EditorUpdateOrigin` distinguishes native user input, programmatic projection application,
  selection restoration, mode restoration, undo/redo, and composition handling.
- Programmatic `setSelectedRange` notifications must not close typing groups or masquerade as user
  selection changes.
- Selection restoration is a one-shot session instruction consumed by the relevant adapter.
- `NSTextView` owns marked text. Canonical source receives one completed composition transaction;
  projection replacement never occurs through active marked text.
- Marked-text arrival crosses the kernel as a transient `.markedText(.update)` transaction. The
  main-actor document owns the short-lived undo group around the native mutation because AppKit
  registers marked-text edits on the document undo manager, while the WYSIWYG adapter only applies
  the accepted/refused result. The completed composition is a separate source transaction.
- Native plain-text paste, spelling, Find, keyboard input, selection, and accessibility remain
  available. There are no UI-test dependencies.
- A key is never lost to timing. A formatting command's snapshot reaches the page on SwiftUI's next
  update. A key that arrives first finds the page behind the session. The page is then brought
  current and the key replayed once, at the caret the command left. A collapsed insertion where
  AppKit shows the caret somewhere other than the owner's selection goes where the person sees the
  caret.
- A window with a sheet attached takes no typing. Keys meant for the sheet must not edit the
  document behind it.

## Scroll state

**Scroll state is document-relative (REQ-086; COR-93).** `SourceModeState.scrollOffset` and
`WYSIWYGModeState.scrollOffset` are offsets from the top of the document, not raw `NSClipView`
bounds origins. AppKit parks a scroll view's document view wherever it likes inside its clip
view, and it does so for the Source editor because that editor is laid out while hidden —
measured at `documentView.frame.origin.y == -1044` for an 861-point clip over a 2122-point
document. Under the raw-bounds reading, a stored offset of zero scrolled 1044 points into the
file, so the first switch into Source opened halfway down while every piece of state involved
reported zero. Neither `NSScrollView.tile()` nor laying out the clip view resets that placement;
`EditorHostView.HostCoordinator.scrollOffset(in:)` and `restoreScrollOffset(_:in:)` measure and
restore against it, and are the only readers and writers of either offset.
