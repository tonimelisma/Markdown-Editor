//
//  PerformanceBoundaryTests.swift
//  Markdown EditorTests
//
//  COR-20 proof that `.nativeInputCallback` measures the complete native callback — semantic
//  planning, source commit, attributed patch, attachment update, and selection restoration —
//  rather than only the part that was already fast.
//

import AppKit
import Foundation
import Testing
@testable import Markdown_Editor

@MainActor
struct PerformanceBoundaryTests {
    // Validates: REQ-090 — an ordinary native insertion takes the synchronous parser-free route
    // through the real session owner and reaches a bounded storage patch before reconciliation.
    @Test func ordinaryNativeInsertionUsesCompleteLocalRoute() throws {
        let trace = InMemoryEditorTrace()
        let harness = try EditorHarness(source: "Hello world.\n", trace: trace)

        harness.typeCharacter("!", at: NSRange(location: 11, length: 0))

        let summary = try #require(
            harness.session.drainPerformanceSummaries().first { $0.metric == .nativeInputCallback }
        )
        #expect(summary.count == 1)
        #expect(harness.document.text == "Hello world!.\n")
        #expect(harness.storage.fullReplacements == 0)
        #expect(harness.storage.characterReplacements == [NSRange(location: 11, length: 0)])
        #expect(
            trace.eventsMatching {
                if case .presentationRecovered = $0 { return true }
                return false
            }.isEmpty
        )
    }

    /// Injects a measurable stall inside `NSTextStorage.replaceCharacters`. If the sample were
    /// taken before TextKit application — the defect this test exists to catch — the recorded
    /// duration would not contain the stall.
    // Validates: REQ-090, REQ-103, REQ-109; ARC-020
    @Test func nativeInputCallbackSampleEnclosesStorageApplication() throws {
        let stall: TimeInterval = 0.05
        // Two paragraphs, so a bounded patch is visibly smaller than the document.
        let harness = try EditorHarness(source: "Hello world.\n\nSecond paragraph.\n")
        harness.storage.mutationDelay = stall

        harness.typeCharacter("!", at: NSRange(location: 11, length: 0))

        let summary = try #require(
            harness.session.drainPerformanceSummaries().first { $0.metric == .nativeInputCallback }
        )
        #expect(summary.count == 1)
        let recordedSeconds = Double(summary.max) / 1_000_000_000
        #expect(
            recordedSeconds >= stall,
            "callback sample \(recordedSeconds)s excludes the \(stall)s storage stall"
        )
        // The stall was inside a bounded patch, not a document rebuild.
        #expect(harness.storage.fullReplacements == 0)
        #expect(harness.storage.characterReplacements.count == 1)
        let patched = try #require(harness.storage.characterReplacements.first)
        #expect(patched.length < (harness.session.presentation?.renderedString as NSString?)?.length ?? 0)
        #expect(harness.document.text == "Hello world!.\n\nSecond paragraph.\n")
    }

    // Validates: REQ-116; ARC-020 — insertion-point repaints are not layout-application samples.
    @Test func layoutMetricIgnoresInsertionPointRepaints() throws {
        let harness = try EditorHarness(source: "Hello world.\n")

        for _ in 0..<8 {
            harness.textView.draw(harness.textView.bounds)
        }

        #expect(
            harness.session.drainPerformanceSummaries().first { $0.metric == .layoutApplication } == nil,
            "caret redraws must not create layoutApplication samples"
        )
    }

    // Validates: REQ-116; ARC-020 — a changed presentation range is measured only when TextKit
    // reports that its layout has completed, and subsequent drawing does not add another sample.
    @Test func layoutMetricRecordsCompletedApplicationOnce() throws {
        let harness = try EditorHarness(source: "Hello world.\n")
        harness.typeCharacter("!", at: NSRange(location: 11, length: 0))

        let layoutManager = try #require(harness.textView.layoutManager)
        let textContainer = try #require(harness.textView.textContainer)
        layoutManager.ensureLayout(for: textContainer)
        for _ in 0..<8 {
            harness.textView.draw(harness.textView.bounds)
        }

        let summary = try #require(
            harness.session.drainPerformanceSummaries().first { $0.metric == .layoutApplication }
        )
        #expect(summary.count == 1)
    }

    // Validates: REQ-084 — both native IME termination callbacks use one source transaction route.
    @Test func bothCompositionCommitRoutesUseTheSameTransaction() throws {
        let insertTrace = InMemoryEditorTrace()
        let insertHarness = try EditorHarness(source: "ab\n\nTrailing paragraph.\n", trace: insertTrace)
        insertHarness.textView.setSelectedRange(NSRange(location: 2, length: 0))
        insertHarness.captureNativeSelection(at: NSRange(location: 2, length: 0))
        insertHarness.textView.setMarkedText(
            "日",
            selectedRange: NSRange(location: 1, length: 0),
            replacementRange: NSRange(location: 2, length: 0)
        )
        insertHarness.textView.insertText("日", replacementRange: NSRange(location: NSNotFound, length: 0))

        let unmarkTrace = InMemoryEditorTrace()
        let unmarkHarness = try EditorHarness(source: "ab\n\nTrailing paragraph.\n", trace: unmarkTrace)
        unmarkHarness.textView.setSelectedRange(NSRange(location: 2, length: 0))
        unmarkHarness.captureNativeSelection(at: NSRange(location: 2, length: 0))
        unmarkHarness.textView.setMarkedText(
            "日",
            selectedRange: NSRange(location: 1, length: 0),
            replacementRange: NSRange(location: 2, length: 0)
        )
        unmarkHarness.textView.unmarkText()

        let insertEvents = compositionEvents(in: insertTrace)
        let unmarkEvents = compositionEvents(in: unmarkTrace)
        #expect(insertEvents == unmarkEvents)
        #expect(insertHarness.document.text == unmarkHarness.document.text)
        #expect(
            insertHarness.document.text.hasPrefix("ab日"),
            "insert events: \(insertTrace.events)"
        )
    }

    // Validates: REQ-103 — ordinary edits feed the sampler and emit no per-keystroke record.
    @Test func ordinaryEditsProduceAggregatesOnlyAndNoPerKeystrokeRecord() throws {
        let trace = InMemoryEditorTrace()
        let harness = try EditorHarness(source: "Hello world.\n", trace: trace)

        for offset in 0..<5 {
            harness.typeCharacter("x", at: NSRange(location: 11 + offset, length: 0))
        }

        let summary = try #require(
            harness.session.drainPerformanceSummaries().first { $0.metric == .nativeInputCallback }
        )
        #expect(summary.count == 5)
        // No performance record per keystroke: aggregates are emitted by the periodic flush only.
        let perKeystroke = trace.eventsMatching {
            if case .performanceSummary = $0 { return true }
            return false
        }
        #expect(perKeystroke.isEmpty)
        #expect(harness.document.text == "Hello worldxxxxx.\n")
    }

    // Validates: REQ-109 — storage drift is resynchronized *and recorded*, never silently.
    @Test func driftedStorageIsResynchronizedAndRecorded() throws {
        let trace = InMemoryEditorTrace()
        let harness = try EditorHarness(source: "Hello world.\n", trace: trace)

        // Diverge applied storage from the snapshot the next keystroke targets.
        harness.storage.replaceCharacters(in: NSRange(location: 0, length: 5), with: "HELLO")
        harness.typeCharacter("!", at: NSRange(location: 11, length: 0))

        let recovered = trace.eventsMatching {
            if case .presentationRecovered = $0 { return true }
            return false
        }
        #expect(recovered.count == 1)
        // The drifted keystroke changed no source.
        #expect(harness.document.text == "Hello world.\n")
        #expect(harness.textView.string == harness.session.presentation?.renderedString)
    }

    // Validates: REQ-109 — a patch whose surrounding text is not identical in both snapshots is
    // refused outright rather than applied on an assumption.
    @Test func patchRefusesWhenSurroundingTextDiffersBetweenSnapshots() throws {
        let fixture = try PatchFixture(source: "hello\n", insert: "!", at: 5)
        // A next snapshot whose *unchanged* region does not match the current one at all.
        let divergent = PresentationSnapshot.make(
            id: PresentationSnapshot.ID(value: 2),
            sourceRevision: SourceRevision(value: 2),
            locationGeneration: 1,
            renderedString: "different!\n",
            runs: [],
            attachments: [],
            tables: [],
            atoms: [.identity(IdentityAtom(
                projection: NSRange(location: 0, length: 11),
                source: NSRange(location: 0, length: 11),
                insertionBefore: 0,
                insertionAfter: 11
            ))],
            sourceUTF16Count: 11
        )
        let transition = PresentationTransition(
            fromSnapshotID: fixture.current.id,
            nextSnapshot: divergent,
            projectionReplacementRange: NSRange(location: 5, length: 0),
            projectionReplacement: "!",
            selectionAfter: ProjectionSelection(
                utf16: NSRange(location: 6, length: 0),
                revision: divergent.projectionRevision
            )
        )
        let patch = PresentationPatch.make(
            transition: transition,
            current: fixture.current,
            buildScope: { model, scope in
                AttributedPresentationBuilder.buildScoped(model: model, theme: MarkdownTypography(), scope: scope)
            }
        )
        #expect(patch == nil)
    }

    // Validates: REQ-109 — a declared replacement that would run past the next snapshot refuses
    // before Foundation receives an invalid substring range.
    @Test func patchRefusesMalformedNextReplacementRange() throws {
        let fixture = try PatchFixture(source: "hello\n", insert: "!", at: 5)
        let transition = PresentationTransition(
            fromSnapshotID: fixture.current.id,
            nextSnapshot: fixture.next,
            projectionReplacementRange: NSRange(location: 5, length: 0),
            projectionReplacement: "too long",
            selectionAfter: ProjectionSelection(
                utf16: NSRange(location: 6, length: 0),
                revision: fixture.next.projectionRevision
            )
        )
        let patch = PresentationPatch.make(
            transition: transition,
            current: fixture.current,
            buildScope: { model, scope in
                AttributedPresentationBuilder.buildScoped(model: model, theme: MarkdownTypography(), scope: scope)
            }
        )
        #expect(patch == nil)
    }

    // Validates: REQ-109 — changing text before an unchanged suffix preserves the suffix boundary
    // instead of needlessly including its first grapheme in the patch.
    @Test func changedSpanKeepsUnchangedSuffixAtBoundary() {
        let changed = PresentationPatch.changedSpan(from: "abc\ndef" as NSString, to: "def" as NSString)
        guard let ranges = changed else {
            Issue.record("expected a deletion span")
            return
        }
        #expect(ranges.0 == NSRange(location: 0, length: 4))
        #expect(ranges.1 == NSRange(location: 0, length: 0))
    }

    // Validates: REQ-109 — source-only coordinates and node identities in a distant table do not
    // make a hidden-delimiter command refresh every intervening block.
    @Test func sourceOnlyTableChangesDoNotExpandAttributeRefreshScope() throws {
        let current = try snapshot(
            source: "**First**\n\n| Name | Value |\n| --- | --- |\n| A | B |\n",
            id: 1,
            revision: 1
        )
        let next = try snapshot(
            source: "***First***\n\n| Name | Value |\n| --- | --- |\n| A | B |\n",
            id: 2,
            revision: 2
        )
        let tableStart = try #require(next.tables.first?.utf16Range.location)
        let scope = try #require(PresentationPatch.attributeRefreshScope(current: current, next: next))

        #expect(NSMaxRange(scope) <= tableStart)
    }

    // Validates: REQ-109 — an element inserted, removed, or changed near the start of a snapshot's
    // ordered element arrays must not shift every later element onto a different counterpart and
    // expand the attribute refresh across the document. A trailing block that is byte-identical
    // and semantically identical in both snapshots must stay outside the refreshed scope.
    //
    // Every case pairs a hidden-delimiter spelling with its plain counterpart, so the rendered
    // text is identical and `attributeRefreshScope` applies (it is the same-text refresh route).
    @Test func attributeRefreshScopeTracksInsertionsAndRemovalsByPosition() throws {
        let trailingBlockStart = ("Second paragraph.\n" as NSString).length

        // Inserted at start: the first word's emphasis appears (run splits near position 0).
        let insertedScope = try #require(
            PresentationPatch.attributeRefreshScope(
                current: try snapshot(source: "First paragraph.\n\nSecond paragraph.\n", id: 1, revision: 1),
                next: try snapshot(source: "**First** paragraph.\n\nSecond paragraph.\n", id: 2, revision: 2)
            )
        )
        #expect(NSMaxRange(insertedScope) <= trailingBlockStart,
                "inserted element expanded refresh past the trailing block")

        // Removed from start: the first word's emphasis disappears.
        let removedScope = try #require(
            PresentationPatch.attributeRefreshScope(
                current: try snapshot(source: "**First** paragraph.\n\nSecond paragraph.\n", id: 3, revision: 3),
                next: try snapshot(source: "First paragraph.\n\nSecond paragraph.\n", id: 4, revision: 4)
            )
        )
        #expect(NSMaxRange(removedScope) <= trailingBlockStart,
                "removed element expanded refresh past the trailing block")

        // Changed in the middle: emphasis moves from the first word to the second word of the
        // first paragraph — a same-text change whose split point is not at position 0.
        let middleScope = try #require(
            PresentationPatch.attributeRefreshScope(
                current: try snapshot(source: "**First** paragraph.\n\nSecond paragraph.\n", id: 5, revision: 5),
                next: try snapshot(source: "First **paragraph.**\n\nSecond paragraph.\n", id: 6, revision: 6)
            )
        )
        #expect(NSMaxRange(middleScope) <= trailingBlockStart,
                "changed element expanded refresh past the trailing block")

        // Changed at the end: the trailing block itself changes, so the scope must cover it
        // without leaking into the preceding block.
        let endNext = try snapshot(source: "First paragraph.\n\n**Second** paragraph.\n", id: 8, revision: 8)
        let endScope = try #require(
            PresentationPatch.attributeRefreshScope(
                current: try snapshot(source: "First paragraph.\n\nSecond paragraph.\n", id: 7, revision: 7),
                next: endNext
            )
        )
        let endTrailing = try #require(endNext.blocks.last?.projectionRange)
        #expect(endScope.location >= endTrailing.location,
                "changed trailing block produced a scope that leaked before it")
    }

    // Validates: REQ-109 — a decoded image replacing an otherwise identical placeholder expands
    // the attribute refresh to that attachment without rewriting document characters.
    @Test func resolvedImageLocationParticipatesInAttributeRefreshScope() throws {
        let current = try snapshot(source: "![](assets/photo.png)\n", id: 1, revision: 1)
        let location = try #require(current.attachments.first?.utf16Location)
        let next = try snapshot(source: "![](assets/photo.png)\n", id: 2, revision: 1)
        let scope = try #require(
            PresentationPatch.attributeRefreshScope(
                current: current,
                next: next,
                imageRefreshLocations: [location]
            )
        )

        #expect(NSLocationInRange(location, scope))
    }

    // Validates: REQ-109 — a decoded image can arrive with unchanged projection text and
    // semantics. Its attachment block refreshes once; a later reconciliation using the same
    // bounded-cache image performs no redundant attribute rewrite.
    @Test func resolvedImageRefreshesItsAttachmentOnlyWhenDisplayIdentityChanges() throws {
        let harness = try EditorHarness(source: "![](assets/photo.png)\n\nTrailing paragraph.\n")
        let attachment = try #require(harness.session.presentation?.attachments.first)
        harness.session.installResolvedImagesForTesting([
            attachment.nodeID: NSImage(size: NSSize(width: 20, height: 20))
        ])
        try harness.installAuthoritativeProjection()
        harness.storage.resetSpy()

        harness.coordinator.applyProjectionIfNeeded(reason: .newSnapshot)

        #expect(harness.storage.fullReplacements == 0)
        #expect(harness.storage.characterReplacements.isEmpty)
        #expect(!harness.storage.attributeReplacements.isEmpty)
        // The image paragraph block contains the attachment character and its block terminator;
        // the refresh may rebuild that whole block, but must never reach the trailing paragraph.
        let imageBlockEnd = attachment.utf16Location + 2
        #expect(harness.storage.attributeReplacements.allSatisfy {
            $0.location >= attachment.utf16Location
                && NSMaxRange($0) <= imageBlockEnd
                && NSMaxRange($0) < (harness.textView.string as NSString).length
        })

        harness.storage.resetSpy()
        try harness.installAuthoritativeProjection()
        harness.coordinator.applyProjectionIfNeeded(reason: .newSnapshot)

        #expect(harness.storage.attributeReplacements.isEmpty)
    }

    // Validates: REQ-109; ARC-Q16 — a formatting command whose rendered text is unchanged (the
    // delimiters are hidden) refreshes attributes and replaces nothing at all.
    @Test func hiddenDelimiterCommandRefreshesAttributesWithoutReplacing() async throws {
        let harness = try EditorHarness(source: "First paragraph.\n\nSecond paragraph.\n")
        await harness.settle()
        harness.storage.resetSpy()
        let controller = harness.makeCommandController()
        harness.select(NSRange(location: 0, length: 5))

        #expect(controller.perform(.bold) == .accepted)
        harness.coordinator.applyProjectionIfNeeded(reason: .newSnapshot)

        #expect(harness.document.text.hasPrefix("**First**"))
        // Bold hides its delimiters, so the projection text is identical and no character may be
        // touched — and certainly not the whole storage.
        #expect(harness.storage.fullReplacements == 0, "formatting command replaced the whole storage")
        #expect(harness.storage.characterReplacements.isEmpty, "unchanged text was still rewritten")
        #expect(!harness.storage.attributeReplacements.isEmpty)
        #expect(
            harness.storage.attributeReplacements.allSatisfy {
                NSMaxRange($0) < (harness.textView.string as NSString).length
            },
            "one-word formatting refreshed attributes outside its semantic block"
        )
        let font = harness.textView.textStorage?
            .attribute(.font, at: 0, effectiveRange: nil) as? NSFont
        let traits = font.map { NSFontManager.shared.traits(of: $0) } ?? []
        #expect(traits.contains(.boldFontMask), "attribute refresh did not apply the bold trait")
    }

    // Validates: REQ-058, REQ-057, REQ-087, REQ-109; ARC-005/007/009/019 — the shared WYSIWYG command route
    // maps one ordinary paragraph exactly, rewrites only that paragraph as a list, and keeps the
    // matching presentation editable without a full-storage replacement.
    @Test func unorderedListCommandAcceptsAnOrdinaryParagraphSelection() async throws {
        let harness = try EditorHarness(source: "First paragraph.\n\nSecond paragraph.\n")
        await harness.settle()
        harness.storage.resetSpy()
        let controller = harness.makeCommandController()
        // This is the first paragraph's visible identity text; the following rendered newline is
        // synthetic paragraph structure and deliberately excluded.
        harness.select(NSRange(location: 0, length: 16))

        #expect(controller.perform(.unorderedList) == .accepted)
        harness.coordinator.applyProjectionIfNeeded(reason: .newSnapshot)

        #expect(harness.document.text == "- First paragraph.\n\nSecond paragraph.\n")
        #expect(harness.textView.string == harness.session.presentation?.renderedString)
        #expect(harness.storage.fullReplacements == 0)
    }

    // Validates: REQ-109; ARC-Q16 — installing a newer snapshot whose rendered text differs uses
    // one bounded patch. This is the route every formatting command and every authoritative
    // reconciliation takes once the session has installed the new snapshot; it is driven at that
    // boundary so the assertion does not depend on an individual planner's preconditions.
    @Test func newerSnapshotWithChangedTextUsesOneBoundedPatch() async throws {
        let harness = try EditorHarness(source: "First paragraph.\n\nSecond paragraph.\n")
        await harness.settle()
        harness.storage.resetSpy()

        let applied = try #require(harness.session.presentation)
        let nextSource = "First paragraph!\n\nSecond paragraph.\n"
        let index = MarkdownSourceIndex(source: nextSource, sourceVersion: applied.sourceRevision.value + 1)
        let tree = try #require(MarkdownParser.parse(nextSource, sourceVersion: applied.sourceRevision.value + 1).get())
        let model = MarkdownProjectionModel.build(tree: tree, index: index)
        harness.session.installProjectionForTesting(model, tree: tree)

        let next = try #require(harness.session.presentation)
        #expect(next.id != applied.id)
        #expect(next.renderedString != applied.renderedString)

        // IME completion and task attachment presses use force: true. A newer snapshot must
        // still patch rather than treating force as permission for a whole-storage replacement.
        harness.coordinator.applyProjectionIfNeeded(reason: .reapplyIfDrift)

        #expect(harness.storage.fullReplacements == 0, "a newer snapshot replaced the whole storage")
        #expect(harness.storage.characterReplacements.count == 1)
        let patched = try #require(harness.storage.characterReplacements.first)
        #expect(patched.length < (next.renderedString as NSString).length, "patch was not bounded")
        #expect(harness.textView.string == next.renderedString)
    }

    // Validates: REQ-109 — a task-checkbox interaction uses the same bounded attribute refresh
    // route even though it asks to apply immediately.
    @Test func taskToggleRefreshesOnlyItsSemanticBlock() async throws {
        let harness = try EditorHarness(source: "- [ ] Task\n\nTrailing paragraph.\n")
        await harness.settle()
        let attachment = try #require(harness.session.presentation?.attachments.first)
        harness.storage.resetSpy()
        harness.captureNativeSelection(
            ProjectionSelection(
                utf16: NSRange(location: attachment.utf16Location, length: 1),
                revision: try #require(harness.session.presentation?.projectionRevision)
            )
        )

        harness.coordinator.performTaskToggle(nodeID: attachment.nodeID)

        #expect(harness.document.text.hasPrefix("- [x] Task"))
        #expect(harness.storage.fullReplacements == 0)
        #expect(harness.storage.characterReplacements.isEmpty)
        #expect(!harness.storage.attributeReplacements.isEmpty)
        #expect(
            harness.storage.attributeReplacements.allSatisfy {
                NSMaxRange($0) < (harness.textView.string as NSString).length
            },
            "task toggle refreshed the trailing paragraph"
        )
    }

    // Validates: REQ-109 — heading and link commands both produce same-text snapshots and refresh
    // only their selected block rather than replacing the document.
    @Test func headingAndLinkCommandsRefreshOnlyTheirSelectedBlock() async throws {
        for command in [EditorCommand.heading(2), .editLink] {
            let harness = try EditorHarness(source: "First paragraph.\n\nTrailing paragraph.\n")
            await harness.settle()
            let controller = harness.makeCommandController()
            harness.select(NSRange(location: 0, length: 5))
            harness.storage.resetSpy()

            if command == .editLink {
                #expect(controller.perform(command) == .started)
                controller.commitLink(destination: "https://example.com")
            } else {
                #expect(controller.perform(command) == .accepted)
            }
            harness.coordinator.applyProjectionIfNeeded(reason: .newSnapshot)

            #expect(harness.storage.fullReplacements == 0)
            #expect(harness.storage.characterReplacements.isEmpty)
            #expect(!harness.storage.attributeReplacements.isEmpty)
            #expect(harness.storage.attributeReplacements.allSatisfy {
                NSMaxRange($0) < (harness.textView.string as NSString).length
            })
        }
    }

    // Validates: REQ-109 — a real table-cell edit uses one local character patch rather than
    // replacing storage, even though table coordinates are synthetic presentation structure.
    @Test func tableCellEditUsesOneBoundedPatch() async throws {
        let harness = try EditorHarness(source: "| Name | Value |\n| --- | --- |\n| A | B |\n\nTrailing paragraph.\n")
        await harness.settle()
        let cell = try #require(harness.session.presentation?.tables.flatMap(\.cells).first {
            ($0.utf16Range.length > 0)
        })
        harness.storage.resetSpy()

        harness.typeCharacter("!", at: NSRange(location: cell.utf16Range.location, length: 0))

        #expect(harness.storage.fullReplacements == 0)
        #expect(harness.storage.characterReplacements.count == 1)
        let patch = try #require(harness.storage.characterReplacements.first)
        #expect(patch.length < (harness.textView.string as NSString).length)
    }

    // Validates: REQ-084, REQ-109 — a real marked-text commit asks for immediate application, and its
    // new snapshot takes only bounded patches rather than a full replacement. The marked text is
    // shown in the native storage first (REQ-084 keeps composition transient but visible), then
    // the commit replaces it; every storage edit stays inside the document and never rebuilds it.
    @Test func committedCompositionUsesBoundedPatch() throws {
        let trace = InMemoryEditorTrace()
        let harness = try EditorHarness(source: "ab\n\nTrailing paragraph.\n", trace: trace)
        harness.textView.setSelectedRange(NSRange(location: 2, length: 0))
        harness.captureNativeSelection(at: NSRange(location: 2, length: 0))
        harness.storage.resetSpy()

        harness.textView.setMarkedText(
            "日",
            selectedRange: NSRange(location: 1, length: 0),
            replacementRange: NSRange(location: 2, length: 0)
        )
        harness.textView.insertText("日", replacementRange: NSRange(location: NSNotFound, length: 0))

        #expect(
            harness.document.text.hasPrefix("ab日"),
            "events: \(trace.events)"
        )
        #expect(
            harness.storage.fullReplacements == 0,
            "events: \(trace.events)"
        )
        #expect(!harness.storage.characterReplacements.isEmpty)
        #expect(harness.storage.characterReplacements.allSatisfy {
            $0.length < (harness.textView.string as NSString).length
        }, "a composition storage edit was not bounded")
    }

    // Validates: REQ-109 — a newer snapshot carrying the same text refreshes attributes and
    // replaces no characters at all, so it needs no place in the full-replacement allowlist.
    @Test func newerSnapshotWithUnchangedTextReplacesNothing() async throws {
        let harness = try EditorHarness(source: "First paragraph.\n\nSecond paragraph.\n")
        await harness.settle()
        harness.storage.resetSpy()

        let applied = try #require(harness.session.presentation)
        let source = harness.document.text
        let index = MarkdownSourceIndex(source: source, sourceVersion: applied.sourceRevision.value)
        let tree = try #require(MarkdownParser.parse(source, sourceVersion: applied.sourceRevision.value).get())
        harness.session.installProjectionForTesting(
            MarkdownProjectionModel.build(tree: tree, index: index),
            tree: tree
        )
        let next = try #require(harness.session.presentation)
        #expect(next.renderedString == applied.renderedString)

        harness.coordinator.applyProjectionIfNeeded(reason: .newSnapshot)

        #expect(harness.storage.fullReplacements == 0)
        #expect(harness.storage.characterReplacements.isEmpty, "unchanged text was rewritten")
        #expect(harness.textView.string == next.renderedString)
    }

    // Validates: REQ-109 — a forced application of an already-current snapshot is a no-op unless
    // storage has actually drifted; force alone is never a reason to rebuild.
    @Test func forcedCurrentSnapshotDoesNotRecoverWithoutStorageDrift() throws {
        let trace = InMemoryEditorTrace()
        let harness = try EditorHarness(source: "First paragraph.\n", trace: trace)
        harness.storage.resetSpy()

        harness.coordinator.applyProjectionIfNeeded(reason: .reapplyIfDrift)

        #expect(harness.storage.fullReplacements == 0)
        #expect(trace.eventsMatching {
            if case .presentationRecovered = $0 { return true }
            return false
        }.isEmpty)
    }

    // Validates: REQ-109; docs/design/presentation.md §7 — a full rebuild reached from a newer snapshot because
    // applied storage drifted is recorded, never silent. Without the record this path looks
    // exactly like an ordinary first application.
    @Test func driftedStorageOnNewerSnapshotIsRecorded() async throws {
        let trace = InMemoryEditorTrace()
        let harness = try EditorHarness(source: "First paragraph.\n\nSecond paragraph.\n", trace: trace)
        await harness.settle()
        let applied = try #require(harness.session.presentation)

        // Diverge applied storage from the snapshot the coordinator believes is applied, so the
        // patch's own guard must refuse.
        harness.storage.replaceCharacters(in: NSRange(location: 0, length: 5), with: "DRIFT")
        harness.storage.resetSpy()

        let nextSource = "First paragraph!\n\nSecond paragraph.\n"
        let version = applied.sourceRevision.value + 1
        let index = MarkdownSourceIndex(source: nextSource, sourceVersion: version)
        let tree = try #require(MarkdownParser.parse(nextSource, sourceVersion: version).get())
        harness.session.installProjectionForTesting(
            MarkdownProjectionModel.build(tree: tree, index: index),
            tree: tree
        )
        harness.coordinator.applyProjectionIfNeeded(reason: .newSnapshot)

        let recovered = trace.eventsMatching {
            if case .presentationRecovered = $0 { return true }
            return false
        }
        #expect(recovered.count == 1, "drift on a newer snapshot was rebuilt without a record")
        // Storage still converges on the current snapshot.
        #expect(harness.textView.string == harness.session.presentation?.renderedString)
        if case .waitingForCurrentProjection = harness.session.wysiwygModeState.availability {
            // Expected: recovery restores storage but does not certify it for continued editing.
        } else {
            Issue.record("unprovable newer snapshot left WYSIWYG editable")
        }
        #expect(!harness.textView.isEditable, "recovery left a live native-input window")
    }

    private func snapshot(
        source: String,
        id: UInt64,
        revision: UInt64
    ) throws -> PresentationSnapshot {
        let index = MarkdownSourceIndex(source: source, sourceVersion: revision)
        guard let tree = MarkdownParser.parse(source, sourceVersion: revision).get() else {
            throw NSError(domain: "PerformanceBoundaryTests", code: 1)
        }
        let model = MarkdownProjectionModel.build(tree: tree, index: index)
        return PresentationSnapshot.from(
            model: model,
            id: PresentationSnapshot.ID(value: id),
            locationGeneration: 0,
            sourceText: source
        )
    }

    private func compositionEvents(in trace: InMemoryEditorTrace) -> [EditorTraceEvent] {
        trace.events.filter {
            switch $0 {
            case .compositionBegan, .compositionCommitted, .compositionCancelled, .compositionRefusedStale:
                return true
            default:
                return false
            }
        }
    }

    /// A real document, session, and WYSIWYG coordinator over spy-backed storage.
    @MainActor
    final class EditorHarness {
        let document = MarkdownDocument()
        let session = EditorSession()
        let coordinator: WYSIWYGEditor.Coordinator
        let textView: MarkdownWYSIWYGTextView
        let storage: SpyTextStorage

        init(source: String, trace: (any EditorTraceSink)? = nil) throws {
            if let trace { document.trace = trace }
            document.installTextForTesting(source)
            session.attach(document: document)
            session.setMode(.wysiwyg)

            let index = MarkdownSourceIndex(source: source, sourceVersion: document.sourceVersion)
            let tree = try #require(
                MarkdownParser.parse(source, sourceVersion: document.sourceVersion).get()
            )
            let model = MarkdownProjectionModel.build(tree: tree, index: index)
            session.installProjectionForTesting(model, tree: tree)

            (textView, storage) = makeSpyBackedTextView()
            coordinator = WYSIWYGEditor.Coordinator(
                document: document,
                session: session,
                placementController: ImagePlacementController()
            )
            textView.delegate = coordinator
            textView.inputCoordinator = coordinator.input
            textView.documentActions = document
            textView.session = session
            textView.adapterCoordinator = coordinator
            coordinator.textView = textView
            coordinator.applyProjectionIfNeeded(reason: .reapplyIfDrift)
            storage.resetSpy()
        }

        func makeCommandController() -> EditorCommandController {
            let controller = EditorCommandController()
            controller.bind(
                document: document,
                session: session,
                actionRouter: EditorActionRouter(),
                window: nil
            )
            return controller
        }

        /// Waits until the authoritative parse scheduled by `attach` has landed, so a command's
        /// selection cannot be invalidated by a reconciliation arriving mid-test. Without this the
        /// test refuses under suite load — a false failure about a real route.
        func settle() async {
            var previous = session.presentation?.id
            for _ in 0..<200 {
                await Task.yield()
                try? await Task.sleep(for: .milliseconds(5))
                let current = session.presentation?.id
                if current != nil, current == previous { return }
                previous = current
            }
        }

        func installAuthoritativeProjection() throws {
            let source = document.text
            let index = MarkdownSourceIndex(source: source, sourceVersion: document.sourceVersion)
            guard let tree = MarkdownParser.parse(source, sourceVersion: document.sourceVersion).get() else {
                throw NSError(domain: "EditorHarness", code: 1)
            }
            session.installProjectionForTesting(
                MarkdownProjectionModel.build(tree: tree, index: index),
                tree: tree
            )
        }

        /// Selects a projection range belonging to the current presentation.
        func select(_ range: NSRange) {
            guard let presentation = session.presentation else { return }
            session.updateWYSIWYGModeState {
                $0.selection = ProjectionSelection(utf16: range, revision: presentation.projectionRevision)
            }
        }

        /// Models the native selection/action callback that precedes a transaction seam.
        /// Production adapters capture this identity at AppKit event boundaries; direct harness
        /// calls must not let the proposed mutation establish owner state.
        func captureNativeSelection(at range: NSRange) {
            guard let presentation = session.presentation else { return }
            session.captureSelection(.projection(
                ProjectionSelection(
                    utf16: range,
                    revision: presentation.projectionRevision,
                    affinity: textView.selectionAffinity == .upstream ? .upstream : .downstream
                )
            ))
        }

        func captureNativeSelection(_ selection: ProjectionSelection) {
            session.captureSelection(.projection(selection))
        }

        /// Drives the real native delegate callback, the one whose latency the budget describes.
        func typeCharacter(_ text: String, at range: NSRange) {
            captureNativeSelection(at: range)
            session.updateOrigin.with(.nativeUserInput) {
                _ = coordinator.textView(
                    textView,
                    shouldChangeTextIn: range,
                    replacementString: text
                )
            }
        }

        deinit {
            MainActor.assumeIsolated { session.detach() }
        }
    }

    /// Production-equivalent WYSIWYG harness. Performance evidence must use AppKit's concrete
    /// `NSTextStorage`; `EditorHarness` deliberately uses a spy so mutation-scope tests can
    /// observe every storage primitive.
    @MainActor
    final class ConcreteEditorHarness {
        let document = MarkdownDocument()
        let session = EditorSession()
        let coordinator: WYSIWYGEditor.Coordinator
        let textView: MarkdownWYSIWYGTextView
        let storage: NSTextStorage

        init(source: String, trace: (any EditorTraceSink)? = nil) throws {
            if let trace { document.trace = trace }
            document.installTextForTesting(source)
            session.attach(document: document)
            session.setMode(.wysiwyg)

            let index = MarkdownSourceIndex(source: source, sourceVersion: document.sourceVersion)
            let tree = try #require(
                MarkdownParser.parse(source, sourceVersion: document.sourceVersion).get()
            )
            let model = MarkdownProjectionModel.build(tree: tree, index: index)
            session.installProjectionForTesting(model, tree: tree)

            storage = NSTextStorage(string: "")
            let layoutManager = NSLayoutManager()
            let container = NSTextContainer(
                size: NSSize(width: 400, height: CGFloat.greatestFiniteMagnitude)
            )
            storage.addLayoutManager(layoutManager)
            layoutManager.addTextContainer(container)
            textView = MarkdownWYSIWYGTextView(
                frame: NSRect(x: 0, y: 0, width: 400, height: 200),
                textContainer: container
            )
            coordinator = WYSIWYGEditor.Coordinator(
                document: document,
                session: session,
                placementController: ImagePlacementController()
            )
            textView.delegate = coordinator
            textView.inputCoordinator = coordinator.input
            textView.documentActions = document
            textView.session = session
            textView.adapterCoordinator = coordinator
            coordinator.textView = textView
            coordinator.applyProjectionIfNeeded(reason: .reapplyIfDrift)
        }

        func typeCharacter(_ text: String, at range: NSRange) {
            guard let presentation = session.presentation else { return }
            session.captureSelection(.projection(
                ProjectionSelection(
                    utf16: range,
                    revision: presentation.projectionRevision,
                    affinity: textView.selectionAffinity == .upstream ? .upstream : .downstream
                )
            ))
            session.updateOrigin.with(.nativeUserInput) {
                _ = coordinator.textView(
                    textView,
                    shouldChangeTextIn: range,
                    replacementString: text
                )
            }
        }

        deinit {
            MainActor.assumeIsolated { session.detach() }
        }
    }
}
