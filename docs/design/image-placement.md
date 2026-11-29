# Image placement and display

GOVERNS: `Markdown Editor/AssetDirectoryStore.swift`, `Markdown Editor/CanonicalAssetReferences.swift`, `Markdown Editor/FilePromiseBridge.swift`, `Markdown Editor/ImageAssetPolicy.swift`, `Markdown Editor/ImageBatchPreflight.swift`, `Markdown Editor/ImageDisplayService.swift`, `Markdown Editor/ImageIOExecutor.swift`, `Markdown Editor/ImagePasteboardClassifier.swift`, `Markdown Editor/ImagePickerPresenter.swift`, `Markdown Editor/ImagePlacement*.swift`, `Markdown Editor/InsertionRangeTracker.swift`, `Markdown Editor/POSIXFileOps.swift`

Placing images into `assets/` (paste, drag-and-drop, Add Image) and displaying the images a
document references.

## 11. Image placement

Paste, drag-and-drop, and Add Image create immutable claims and enter one transaction:

1. Capture an immutable source-domain selection intent before asynchronous work.
2. Save an untitled document through its operation-scoped `NSDocument` action.
3. Inspect and stage all claims off-main.
4. Validate actual PNG/JPEG/GIF/HEIC/HEIF representation.
5. Copy file-backed images byte-for-byte; never transcode HEIC/HEIF.
6. Publish every required contained destination without overwriting.
7. Commit one ordered Markdown source mutation only after all files exist.
8. On failure, remove only action-owned temporary/new files proven by identity.

The shared `assets/` directory is not app-owned. Symlinks, aliases, packages, non-regular sources,
symlinked destinations, and path escape are rejected.

Displaying a referenced image is also resource-bounded before bulk input work:

- inspect file identity and stat metadata before reading;
- reject an encoded file larger than 256 MiB before mapping, hashing, or decoding it;
- inspect type and pixel metadata without eager full-image caching;
- establish metadata identity without reading accepted content for display-cache lookup; exact-byte
  hashing remains confined to the placement/copy contract;
- create only a bounded display representation; and
- keep decoded display cache cost at or below 64 MiB.

Encoded-file bytes, source pixel dimensions, and decoded-cache cost are distinct limits and
distinct performance measurements. Opening Markdown cannot map or hash an arbitrarily large file
merely because its relative destination appears in source.

Referenced-asset analysis derives from the canonical cmark tree and concrete source index. There
is no regex or line-oriented second Markdown parser for deciding which assets are referenced.

**Instrumentation (REQ-101/102; ARC-017):** every phase transition, claim count, byte count, and
typed failure is recorded through `EditorTraceEvent`, reusing the existing closed
`ImagePlacementPhase`/`ImagePlacementEvent`/`ImagePlacementError` vocabulary rather than inventing
a parallel one. Phase transitions are recorded in exactly one place
(`ImagePlacementController.apply`, plus the two `.begin` call sites that apply the reducer
directly), so no call site can add a transition without it being recorded; a terminal reset back
to idle — after a commit, a cancellation, or a failure — goes through `resetToIdle()`, the sole
place that resets `state`, rather than assigning a fresh `ImagePlacementState()` inline, so that
transition is never silently unrecorded either. A failure records `imagePlacementFailed` before
`resetToIdle()` runs, so the run log shows the reason before the terminal transition it caused,
not after. `alert` is `private(set)`; `presentAlert(_:reason:)` is the only way to assign it, so
a presented failure or warning can never be absent from the run log — enforced by the compiler,
not merely by convention (an attempt to assign `alert` directly from outside
`ImagePlacementController` fails to compile), and the same conformance test scans inside
`ImagePlacementController.swift` itself for any assignment other than `presentAlert`'s and
`dismissAlert`'s own two lines. Rollback is recorded through two routes, both reporting the
actual number of files removed (not the number of pins attempted): a rollback the controller
drives itself goes through `ImagePlacementController.rollbackAndRecord`, which reports
`AssetDirectoryStore.rollback`'s real return count; `AssetDirectoryStore.publishLockedUncoordinated`
can also roll back internally, before ever throwing back to the controller, when a later artifact
in a multi-image batch fails after an earlier one already published — that path throws
`PartialPublishRollback` (the removed count plus the classified failure) specifically so the
controller can still record `imagePlacementRolledBack` for a rollback it did not itself drive.
An Add Image picker result whose immutable target no longer matches current source or location
records its known claim count and a `parentChanged` failure without mutating placement state.
`DocumentSaveOutcome` preserves successful, cancelled, and failed operation-scoped Save results;
an untitled-save failure takes the ordinary `.saveFailed` placement-failure route rather than
being represented as a cancellation. `assetDirectoryPublished` is distinct from
`imagePlacementCommitted`: files can be published to
`assets/` and then still be rolled back or the transaction cancelled before the source mutation
commits (a parent-changed race, or the tracked insertion point changing), so the two milestones
are not always both reached.
