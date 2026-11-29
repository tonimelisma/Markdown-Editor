# Parsing and the source index

GOVERNS: `Markdown Editor/MarkdownParser.swift`, `Markdown Editor/MarkdownAST.swift`, `Markdown Editor/MarkdownSourceIndex.swift`, `Markdown Editor/StructuralSourceSpans.swift`, `Markdown Editor/SourceCoordinateMap.swift`, `Markdown Editor/FormalGFMDialect.swift`, `Markdown Editor/LatestParseScheduler.swift`, `Markdown Editor/ParseCoordinator.swift`, `Scripts/import-spec-corpus.py`

Pinned cmark-gfm is the only Markdown parser. `MarkdownParser` confines its C API to one call
boundary and returns an owned `MarkdownAST`; `MarkdownSourceIndex` and `StructuralSourceSpans`
map its nodes to exact UTF-16 source spans; `FormalGFMDialect` declares the one generated
dialect. A parse result is derived and never canonical. `Scripts/import-spec-corpus.py` imports
the CommonMark and GFM spec examples the property tests parse (REQ-132,
[ADR 0002](../adr/0002-the-spec-corpus-excludes-the-specifications-expected-html.md)).

## Parse scheduling

- One latest-generation parse scheduler owns parse demand. At most one parse occupies cmark's
  process-wide critical section, and at most the newest pending revision remains queued.
- A parse task rechecks cancellation after acquiring the parser lock and before copying source or
  entering cmark. A superseded waiter performs no parse.
