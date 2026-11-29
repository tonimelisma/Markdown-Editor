# Source editor and highlighting

GOVERNS: `Markdown Editor/SourceEditor.swift`, `Markdown Editor/MarkdownHighlighter.swift`, `Markdown Editor/IncrementalSourceHighlighter.swift`, `Markdown Editor/SourceLexState.swift`, `Markdown Editor/SourceLineIndex.swift`, `Markdown Editor/MarkdownToken.swift`

Source mode edits the literal Markdown in its own `NSTextView` (`SourceEditor`). An independent
incremental lexical highlighter styles it: `SourceLineIndex` holds a snapshot's UTF-16 line
boundaries, `IncrementalSourceHighlighter` carries a closed `SourceLexState` from the first
invalidated line until state and tokens stabilize, and only changed line ranges receive
attributes. Lexing runs off-main, is revision and cancellation guarded, and never changes
source, selection, undo or scroll. Fence and multiline-strikethrough state propagate only until the
cached tail is lexically stable, so an ordinary edit never tokenizes the whole source (COR-72);
the initial cache seeding batches the line-local rules under one `MarkdownHighlighter` actor hop.

## Line-oriented highlighting

**Source highlighting is line-oriented throughout (COR-84).** Every inline rule in
`MarkdownHighlighter` excludes newlines from its content class, so no inline token spans a line
boundary. This is what makes `IncrementalSourceHighlighter` able to re-lex a bounded set of lines
and still agree with a full relex, asserted over the generated corpus. The accepted limit: a link
whose text spans a source line is not highlighted as a link in Source mode. WYSIWYG projection is
cmark-driven and unaffected. Strikethrough is the one construct that legitimately carries state
across lines, and it has exactly one implementation — the whole-text scanner's precedence rule
(`overlapsAny` against fenced and inline code) is applied by the incremental path rather than
re-derived.
