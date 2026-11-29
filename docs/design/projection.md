# Projection model and coordinates

GOVERNS: `Markdown Editor/ProjectionCompiler.swift`, `Markdown Editor/ProjectionAtom.swift`, `Markdown Editor/ProjectionSegment.swift`, `Markdown Editor/ProjectionCoordinateMap.swift`, `Markdown Editor/ProjectionOracle.swift`, `Markdown Editor/MarkdownProjectionModel.swift`, `Markdown Editor/PresentationBlock.swift`, `Markdown Editor/PresentationInlineStyle.swift`, `Markdown Editor/PresentationSnapshot.swift`, `Markdown Editor/EditorCoordinates.swift`

How canonical source becomes the delimiter-free WYSIWYG projection, and how its coordinates
relate to source coordinates.

## 4. Coordinates and revisions

Source and projection coordinates are different domains and must be unmixable in production APIs.

- `SourceRevision` identifies canonical document content.
- `ProjectionRevision` identifies one exact presented WYSIWYG snapshot.
- `SourceSelection` contains a source UTF-16 range and affinity.
- `ProjectionSelection` contains a projection UTF-16 range, affinity, and projection revision.
- Conversion returns either an exact typed result or a typed refusal.
- Coordinates are never clamped, proportionally distributed, inferred from repeated text, or
  accepted merely because two numeric revisions happen to match.
- cmark reports a node whose content ends exactly at a line boundary — a loose list item followed
  by a blank line, for example — with `end_line` set to the next line and `end_column` 0. The
  source index maps that to the previous line's terminator as an **inclusive** last byte, matching
  every other column, so the shared inclusive→exclusive conversion lands the span exactly after
  that terminator and never one byte into the following line. It is a legitimate cmark convention,
  not an ambiguous or clamped coordinate.

A presentation snapshot identity covers all content needed to edit it: source revision, rendered
string, semantic inline and block spans, resolved attributes/attachments, segment map, structural
metadata, typography identity, and relevant location generation. A snapshot is always complete.
The TextKit adapter may apply a validated local `PresentationPatch`; it may never treat that patch
as an independently authoritative partial snapshot.

## 6. Projection model

Projection compilation uses pinned cmark-gfm semantics plus the original source.

Every presented atom is one of:

1. **Identity:** visible UTF-16 corresponds exactly to source UTF-16.
2. **Atomic source representation:** visible content differs from source spelling, but a concrete
   decoder and inverse encoder prove the transformation.
3. **Synthetic:** presentation does not correspond to source text and has an explicit insertion
   boundary policy.
4. **Uneditable:** rendering is safe but an exact inverse mutation is not proven.

Entity and escape decoding follows the pinned cmark/CommonMark rules, not an application-specific
table or fallback. List/task markers and other editable synthetic controls carry their exact
source representation. Tables use escape-aware concrete cell coordinates and one presentation paragraph per cell, so native table blocks have the paragraph geometry they require. A normalized inline or
fenced-code representation is editable only when its inverse is proven. Fenced and indented code line breaks that normalise `\r\n`→`\n` in the cmark literal are §6's approved case 2: each `\r\n` inside code is one `.normalizedCodeBlock` atomic with decoder `\r\n→\n` and encoder `\n→\r\n` (`ProjectionAtom.concreteAtoms` per-line, `StructuralSourceSpans.fencedCodeBody` allowing the filtered identity).

`ProjectionOracle` validates:

- rendered content and attributes;
- complete, ordered, non-overlapping segment coverage;
- legal zero-length boundaries and affinity;
- exact round-trip mappings where promised;
- source postconditions after semantic edits; and
- refusal for every unsupported or mixed case.
