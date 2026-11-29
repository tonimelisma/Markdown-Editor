# Typography and presentation

GOVERNS: `Markdown Editor/AttributedPresentation.swift`, `Markdown Editor/AttributedPresentationBuilder.swift`, `Markdown Editor/AuthoritativePresentationBuilder.swift`, `Markdown Editor/MarkdownTypography.swift`, `Markdown Editor/EditorColorCatalog.swift`, `Markdown Editor/TextStorageApplier.swift`, `Markdown Editor/PresentationPatch.swift`, `Markdown Editor/MarkdownAccessibilityModel.swift`

How a semantic projection becomes attributed TextKit storage, and how that storage is changed.

## 7. Typography and block presentation

`ProjectionCompiler` emits Markdown semantics and exact coordinates; it does not choose AppKit
fonts, colors, paragraph styles, or geometry. `AttributedPresentationBuilder` combines one
complete semantic presentation with immutable `MarkdownTypography` tokens on the main actor.
`TextStorageApplier` applies either an initial complete presentation or one validated
`PresentationPatch`.

The default `MarkdownTypography` is:

| Token | Default |
| --- | --- |
| Body | system font, 15 pt, regular |
| Body line height | approximately 1.35× |
| Reading measure | maximum 720 pt, centered when wider |
| Content inset | minimum 28 pt horizontal and 20 pt vertical |
| Paragraph spacing | 0.7 em after an ordinary paragraph |
| H1 | 30 pt semibold; 1.0 em before and 0.35 em after |
| H2 | 24 pt semibold; 0.9 em before and 0.3 em after |
| H3 | 20 pt semibold; 0.8 em before and 0.3 em after |
| H4 | 17 pt semibold; 0.7 em before and 0.25 em after |
| H5 | 15 pt semibold; 0.6 em before and 0.25 em after |
| H6 | 13 pt semibold, secondary label color; 0.5 em before and 0.25 em after |
| List nesting | 24 pt per level with a hanging marker |
| Blockquote | `NSTextBlock` with a 3 pt adaptive leading border and 14 pt padding — 17 pt content inset |
| Inline code | monospaced at approximately 0.93 em with adaptive subtle background |
| Code block | `NSTextBlock` with 12 pt padding and an adaptive background; monospaced |
| Thematic break | one-pixel separator across the available reading measure |

Heading spacing is expressed in em of the *body* size, is always larger before than after, and is
the same mechanism at every level. Block decoration that cannot be an ordinary text attribute —
the quote rule, the code-block container — is a native `NSTextBlock`, so AppKit performs its
layout and drawing and a component test can assert on `NSParagraphStyle.textBlocks` without
rendering. Blocks nested inside a decorated block inherit its geometry instead of replacing it.

Rules:

- A cmark `softBreak` emits a presentation space in the same paragraph. A cmark `lineBreak` emits
  a distinct hard-line-break atom and a visible newline. A paragraph boundary remains a semantic
  block boundary and receives paragraph spacing.
- Paragraph spacing and heading spacing are `NSParagraphStyle` attributes. Synthetic extra
  newline characters are not inserted merely to create visual spacing.
- **Spacing belongs to a semantic boundary, not to a newline character.** TextKit ends a
  paragraph at every `\n` and applies `paragraphSpacing` after each one, but a semantic block is
  not always one TextKit paragraph: a formal hard break puts a real newline *inside* one
  CommonMark paragraph, and a fenced code block is one block spanning many lines. A block's
  paragraph style is therefore installed per TextKit paragraph — only the last carries
  `paragraphSpacing`, only the first carries `paragraphSpacingBefore`, and every other attribute
  (indents, tab stops, text blocks, alignment) is identical across the block. Applying one style
  uniformly across a block's whole range made a hard break lay out identically to a paragraph
  boundary and spaced a code block's own lines apart. A requirement about what the reader sees is
  proved by forcing layout on a directly constructed `NSTextView` and asserting on
  `NSLayoutManager` line-fragment rectangles; asserting the attribute value is not the same claim.
- List marker, body, continuation lines, nested children, and task controls share explicit block
  metadata. A task checkbox replaces the ordinary bullet. Nesting changes indentation, never
  source spelling.
- Blockquotes have an inset and leading rule. Color is supplementary and cannot be their only
  distinction.
- Code blocks use block geometry and padding. Inline code remains inline; neither treatment
  changes source or edit coordinates. The two are distinct projection style tags (`.codeBlock`
  and `.code`), so they cannot compose: fenced content carrying the inline tag drew the inline
  run background *inside* the block's own container.
- Tables size to their contents within the reading measure. They do not expand solely to fill the
  viewport. Header emphasis and borders use adaptive system colors.
- Images preserve aspect ratio and fit the reading measure. Missing images use an intentional
  labeled placeholder rather than an unrelated generic file icon.
- Raw HTML remains non-executing literal text with a muted monospaced treatment.
- A full attributed-storage replacement is permitted for initial load, recovery, and an explicit
  typography/theme change. An ordinary accepted local edit applies one validated attributed
  patch and must not rebuild or replace the entire text storage.
- A patch is built from the touched semantic block scope only — never from a complete rebuild
  that is then sliced. Expanding beyond the literal replacement requires proving that the
  surrounding text is identical in both snapshots; an unprovable patch refuses.
- The patch scope comes from the real difference between two snapshots, never from a declared
  replacement range. A semantic formatting command declares a whole-document replacement, so
  trusting the declaration would make every command a full rebuild.
- A newer snapshot whose rendered text is unchanged — an authoritative snapshot replacing a
  provisional one — is applied as an attribute refresh that mutates no characters. The refresh
  rebuilds and reapplies only the semantic blocks whose runs, blocks, attachments, tables, or list
  markers differ; it does not build or invalidate an unrelated document range. This is why the
  full-replacement allowlist stays at two routes rather than gaining a third.
- Every full replacement other than a first application records a typed `presentationRecovered`
  fault, so a rebuild can never be mistaken for an ordinary application. A failed proof from the
  native input callback or while applying a newer snapshot makes WYSIWYG unavailable until an
  authoritative snapshot lands: an exceptional rebuild may reestablish storage, but never proves
  that continued rich-text editing is safe.
- Typography is derived and replaceable. It never enters canonical source, source history,
  coordinate meaning, or serialization.
