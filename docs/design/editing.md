# WYSIWYG editing and the transaction kernel

GOVERNS: `Markdown Editor/EditorTransactionKernel.swift`, `Markdown Editor/LocalTransitionDomain.swift`, `Markdown Editor/PresentationTransition.swift`, `Markdown Editor/ProjectionSelectionClassifier.swift`, `Markdown Editor/BlockBoundaryPlanner.swift`, `Markdown Editor/EmptyParagraphLayout.swift`, `Markdown Editor/MarkdownLiteralEncoder.swift`, `Markdown Editor/CompositionState.swift`, `Markdown Editor/SemanticEditEngine.swift`, `Markdown Editor/SemanticEditPlanners.swift`, `Markdown Editor/WYSIWYGPlanningDomain.swift`, `Markdown Editor/SourcePlanningDomain.swift`, `Markdown Editor/EditorSemanticWorker.swift`

Every editor input crosses `EditorTransactionKernel` before the document commits it (ARC-001,
ARC-010). This doc says how source and WYSIWYG edits, literal typing, structural keys and
semantic commands are planned, validated and applied.

## 5. Edit transaction

### Source edit

1. The source `NSTextView` asks its delegate whether a native replacement may occur.
2. The adapter captures the native source selection into the session-owned mode state, forms an
   exact `SourceMutation`, and submits a typed `EditorInput`.
3. `EditorTransactionKernel.reduce` validates the immutable source/session snapshot and returns
   one accepted transaction or one typed refusal.
4. The main-actor document commit applies one `SourceMutation`, advances once, and registers undo.
5. Native source storage and the session's source selection are updated with explicit
   programmatic origin.
6. Asynchronous parse/projection reconciliation is scheduled.

### WYSIWYG edit

An accepted WYSIWYG edit is a synchronous atomic transition:

1. The view captures its current `ProjectionSelection` into session-owned mode state and submits
   an immutable native replacement.
2. The session captures an `EditorStateSnapshot`; the transaction kernel classifies the entire
   submitted selection against the exact presented snapshot and never replaces that snapshot with
   input-provided identity.
3. The session plans the request off-main with the originating `IntentID`, then supplies that
   immutable outcome to the pure kernel. The kernel validates and returns either:
   - `AcceptedEdit { sourceMutation, presentationTransition, selectionAfter }`, or
   - a typed refusal with no mutation.
4. For an accepted edit, the document commits the source mutation once.
5. Before the input callback returns, the session derives and applies the matching attributed
   `PresentationPatch`, advances the complete presentation snapshot, and restores selection. The
   next keystroke therefore targets the new source and presentation revisions.
6. An off-main authoritative parse/projection is scheduled, once for the revision. The deferred
   document-change parse that the same commit's `objectWillChange` queues is dropped. It would
   parse the revision a second time.
7. Reconciliation may replace the provisional snapshot only if its complete input identity still
   matches current state. If the authoritative snapshot's content differs from a provisional
   snapshot of the same revision and location generation, the local transition was wrong. That is a
   recorded fault (`presentationRecovered`, reason `disagreedOn…` naming the first part of the
   content that differed; COR-71): WYSIWYG stops accepting
   input until the authoritative snapshot is installed, and the caret, read through the provisional
   snapshot the user was looking at, is carried into it so typing goes on. The comparison is by content
   (`PresentationSnapshot.hasSameContent`), never by snapshot identity, which always differs. It
   applies only to a snapshot installed as provisional, not to a re-parse of an authoritative one.

It is forbidden to commit source and leave the old projection editable while waiting for parsing.

The synchronous planning boundary is deliberately closed and conservative. `LocalTransitionDomain`
classifies the complete selection into identity text, atomic text, synthetic insertion, one table
cell, task-marker, uneditable, mixed, cross-cell, or ambiguous input. Identity/atomic/synthetic
identity/atomic edits and synthetic insertions proven to occur at source boundaries use the exact
local encoder/decoder transition; table-cell edits use the declared enclosing-block bounded
transition; source-location synthetic edits, task-marker edits, mixed, cross-cell, ambiguous, and
every unassigned class remain on their semantic/refusal routes without mutation in the parser-free
path. So does an edit with a run or block boundary at or inside it
(`LocalTransitionDomain.touchesNoBoundary`): the local transition shifts runs and blocks by projection
position alone, and whether text typed at a boundary joins what precedes it, what follows it or neither
depends on source markup only a parse sees. A character typed at the start of a heading was shifted out
of it, and COR-71 recovered every such keystroke. On the semantic route the exact next presentation is
built, and installed wherever the shifted one would differ from it. A completed IME transaction is the one explicit exception: when its synthetic block-end
anchor maps exactly to a zero-length source range, the captured composition route treats that
range as identity text and uses the same local transition. The local and bounded proof paths construct the complete next
`PresentationSnapshot` from the accepted source mutation, then apply one exact or bounded patch.
They do not invoke synchronous whole-document cmark parsing, source indexing, or projection
compilation. Task-marker commands remain on their existing semantic route; they are not silently
classified as parser-free typing. Full cmark remains the asynchronous authority and may replace the provisional
snapshot only after source revision, location generation, projection identity, and active-session
checks. Storage drift is generation-tracked; an externally committed composition is accepted only
when the concrete storage matches the expected rendered snapshot.

### Literal WYSIWYG typing

Typing inserts visible content; it is not a formatting command. `MarkdownLiteralEncoder` derives
the minimum source spelling needed for the intended literal content in its exact CommonMark/GFM
context. It may escape or encode Markdown punctuation in source, but the WYSIWYG presentation
shows the literal character without exposing the protective source syntax.

Formatting is performed by semantic toolbar/menu commands. If literal encoding cannot be proven,
the edit refuses before source mutation.

### Return and Backspace at block boundaries

A line break typed as text is a soft break in Markdown, not a new paragraph, so Return is not
typing. The native callback turns Return into `insertParagraphBreak`, and Backspace whose previous
character is a paragraph break, an empty paragraph, or a list marker or task box into
`joinBlockBackward` (`WYSIWYGEditor.Coordinator.command(replacing:…)`). `BlockBoundaryPlanner` plans
both from the source and its parse, as a writer of Markdown would edit it, and the exact next
presentation is built from the result (`planAuthoritativeTransition`), so the kernel checks them as
structural edits.

- Return: in a code block, a line break with the line's indentation; in a table, refused; in a list
  item, the next item (same marker, a number one higher, an unchecked box for a task), and in an
  empty item, the end of the list; before a paragraph's or heading's text, an empty paragraph above
  it; anywhere else, quotes included, two line breaks. A quote is left, not continued: a second
  paragraph inside a quote has no empty-line presentation to put the caret in.
- Backspace: in an empty paragraph, or at the start of the block after one, that empty paragraph
  goes; at a list item's text the marker goes; at a heading's text the heading becomes a paragraph;
  at a paragraph's start it joins the paragraph or heading before it, or the rule before it goes.
  Anything else at a block's start is refused.

AppKit asks to delete the character before the caret (or the word, or the character after it),
never the caret itself. The callback accepts such a deletion when it touches the owner's collapsed
caret; any range other than the single character before it becomes the owner's selection first.

The projection gives these edits somewhere to put the caret:

- a paragraph's or heading's trailing blanks are identity text, which cmark trims from its content;
- `EmptyParagraphLayout` lays out empty paragraphs between, before and after top-level blocks, from
  the blank lines in each gap (between two blocks `blank / 2`, at either end `(blank + 1) / 2`, in a
  document with no block `blank / 2`), each a synthetic line break whose insertion point is the
  start of its middle blank line or the end of the file. Return writes two line breaks, which adds
  exactly one;
- a list item with no text ends its line with a synthetic break, and one whose only text is a task
  box (`- [ ]` and a space: no task to cmark-gfm until text follows the box) is shown as the empty task it is
  about to be;
- a task's box and the space after it anchor at the item's start, so a caret at the end of the
  task's text maps after them.

Return in an empty item replaces the item, and the blank lines before it, with the two line
breaks of a new paragraph, so a tight and a loose list end alike.

A keystroke that the exact route plans is checked twice. First, the candidate proof requires the
built page to read as typed, with the same visible styling: runs in order, neighbours with the same
styling taken as one. A trailing space, or a letter typed into an empty paragraph, changes run
boundaries but not what the page shows. Second, the kernel compares the page with the typed text,
line breaks aside, since the first letter in an empty document starts a paragraph.

### Selection classification

The whole selected range is classified before an edit:

- identity text;
- atomic source representation with a proven decoder/encoder;
- synthetic presentation with an explicit insertion policy;
- one editable table cell;
- unsupported/uneditable content; or
- mixed/ambiguous content.

Cross-cell table edits, mixed structural domains, unsupported normalized source, and any
unprovable edit refuse atomically for content mutation (`ARC-009`). For `reshapesWholeLine` block rewrites
(setParagraph/setHeading/toggleOrderedList/UnorderedList/TaskList/BlockQuote/CodeBlock) the system
identifies the enclosing `PresentationBlock` by `caretLocation ∈ projectionRange` (total when
`caret ∈ renderedString`; `tableCell` stays exactly classified) and `SourceMutation.exact` on that
block's `sourceRange` — the weaker total rule for block identification. Partial selection mutation is forbidden.

## 9a. The synchronous semantic boundary

`EditorSemanticWorker` is the only component in the application that blocks the main actor. It is
documented here because for a long time it was not, and an undescribed blocking boundary is how
driver 6 came to be phrased about thread placement rather than about waiting.

**What it is.** A serial `DispatchQueue` at `.userInitiated`, plus `sync(intent:_:)`, which
enqueues work and waits on a `DispatchSemaphore`. Re-entrant calls (a planner gate already running
on the worker) execute inline rather than deadlocking on the serial queue.

**Who uses it.** Discrete semantic commands that need an exact answer before the transaction can
be accepted: `SemanticEditEngine`, `SemanticEditPlanners`, `WYSIWYGPlanningDomain`, and
`AuthoritativePresentationBuilder`. **Ordinary typing never uses it** — that is `LocalTransitionDomain`,
which is closed, conservative, and parser-free (§5).

**Why it blocks rather than defers.** An accepted edit must carry a complete, oracle-validated
presentation transition at the moment source is committed. Committing source and leaving the old
projection editable while parsing runs is forbidden (§5). Deferring the answer therefore requires
either a weaker acceptance rule or a visible editor freeze; blocking is the current, deliberate
choice.

**One parse per command.** `MarkdownParser.parse` memoises its last successful tree on
`(source, sourceVersion)`. `SemanticEditPlanners.replaceValidated` parses the candidate text to
check a postcondition and the authoritative build parsed the same text again; only successes are
stored, because a failure carries a reason that can depend on cancellation, which is not part of
the key.

**One rebuild per command.** `AuthoritativePresentationBuilder` memoises its last result, keyed by
source, source revision, snapshot ID and location generation. Before COR-89 a single command built
the whole document three times: once in the planner, then twice in
`EditorTransactionKernel.validateAcceptedEdit` — reached from the kernel reduction and again from
`MarkdownDocument.commitEditorTransaction` — each rebuilding to compare against the snapshot the
planner had just produced. **Neither validation was removed.** `build` is a pure function of its
key, so returning the memoised value is indistinguishable from recomputing it: a forged snapshot
was never stored under the key, misses, and is rebuilt and rejected exactly as before.
`AuthoritativeRebuildCountTests` asserts the count is one and reddens at three.

**What it costs, and how that is bounded.** The wait is a whole-document index, parse, projection
build and oracle validation. Measured worst case in Release over the approved corpus at 100,000
UTF-16 units, after COR-89: 2.2 ms (degenerateParagraph) to 34.7 ms (heavyLists) — see
`../research/2026-08-22-semantic-command-main-actor-cost.md`. Four of the six corpora meet the 16 ms
budget; the two that do not are declared stress shapes (`PerformanceCorpus.isStressShape`), are
dominated by the single remaining rebuild, and would need bounded reparse rather than further
deduplication — see [ADR 0006](../adr/0006-the-interactive-budget-binds-on-real-document-shapes-not-on.md). `PerformanceSampler.Metric.semanticCommand`
budgets the complete main-actor command path at 16 ms, and `WorkLedger.mainThreadBlockedNanos`
records the worker's share of it. **REQ-143 is `Correction`:** the boundary is measured and
declared, and does not yet meet its bound.
