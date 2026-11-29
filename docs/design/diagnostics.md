# Instrumentation and diagnostics

GOVERNS: `Markdown Editor/DiagnosticLog.swift`, `Markdown Editor/DiagnosticRecord.swift`, `Markdown Editor/DiagnosticRunCoordinator.swift`, `Markdown Editor/DiagnosticValue.swift`, `Markdown Editor/EditorTrace.swift`, `Markdown Editor/JSONLinesEditorTrace.swift`, `Markdown Editor/FrameObserver.swift`, `Markdown Editor/HostUpdateMeter.swift`, `Markdown Editor/MainActorResponsivenessProbe.swift`, `Markdown Editor/MainActorWatchdog.swift`, `Markdown Editor/MemoryFootprint.swift`, `Markdown Editor/PerformanceSampler.swift`, `Markdown Editor/PerformanceCorpus.swift`, `Markdown Editor/BenchmarkDriver.swift`, `Markdown Editor/WorkLedger.swift`, `Scripts/benchmark.sh`

The run log, the stall watchdog, performance sampling and the Release benchmark.
`Scripts/benchmark.sh` runs `BenchmarkDriver` and writes the committed baseline.

## 12. Instrumentation and diagnostics

Instrumentation is local evidence, not telemetry. Nothing is transmitted. Records are written to
ordinary files the user owns and can read, delete, or ignore.

- One JSON Lines file per application run under `~/Library/Logs/Markdown Editor/`. Line-oriented
  so a truncated or crashed run stays parseable.
- The first record identifies the run: schema version, run identifier, build, host kind
  (`production` or `unitTest`), OS version, and process identifier. Its fields are fixed process
  facts, so the closed payload value type below does not constrain them. A final record marks
  clean termination, so a reader distinguishes a crash from an orderly exit.
- Every record carries wall-clock time, monotonic seconds since launch, a strictly increasing
  sequence number, a level, a category, an event name, and a flat payload.
- Payload values are a closed type admitting integers, doubles, booleans, and code-defined
  symbols. There is no string case. Recording document text, replacement text, selected text, a
  URL, a description, a filename, or a path is not prevented by review — it is unrepresentable.
- Documents appear as opaque per-run handles, never as names or paths.
- Repeated events collapse into a counted summary above a rate threshold, so a defect that fires
  every run-loop pass produces bounded evidence instead of an unbounded file. Faults are never
  collapsed: they are the evidence.
- Ordinary editor records buffer without synchronous file I/O and are appended by one serialized
  sink actor; sequence allocation and sink reservation are atomic, and terminal closure reserves `runEnd` before rejecting late appends. A process-level fault has a non-main route to that same
  sink, so reporting a main-actor stall never depends on the stalled actor. Faults flush
  immediately, and the terminating record is made durable before the process may exit.
- Retained runs and per-file size are bounded; the oldest runs are removed first.
- A background watchdog races a hop onto the main actor against a one-second threshold. The
  threshold crossing is written through the non-main process route while the stall is still in
  progress, including when it never recovers. A recovery record carries the measured duration
  once the hop lands. Both records use the same diagnostic sink and schema.
- Neither the watchdog nor the main-actor latency probe counts time inside an app-modal session
  (`AppModalSession`): an alert, a close's dialogs, or the Versions browser from opening to closed.
  There AppKit runs its own event loop or a blocking animation, the main thread serves the person,
  and only the main actor's queued jobs wait.
- Nor do they count a main thread inside one of AppKit's own loops, told by the main run loop's
  mode (`MainRunLoop`). The main queue is served in the common modes: default, event tracking and
  modal panel. A main actor that does not run in one of them is held by a callout, and that is a
  stall. In any other mode AppKit is waiting in a loop that serves no queue, as the title bar's
  rename after Duplicate waits on its view service. The watchdog reports such a wait only past ten
  seconds, so a deadlock inside one, as the close hang was, is still reported.
- AppKit's own synchronous work for the app counts as such a wait, with the same bound, where the
  app hands the main thread to it (`AppModalSession.aroundAppKitWork`): Print, whose panel's first
  load waits on the print system for up to two seconds in the default mode, where nothing else
  tells it from the app's own stall.
- Reconciliation instrumentation records any session publication during view reconciliation, and
  the host-update meter reports a sustained update rate — the signature of a self-feeding loop,
  which presents as high CPU rather than as a hang.
- A `MARKDOWN_EDITOR_DIAGNOSTICS_DIR` environment variable overrides the diagnostics directory,
  so process-level smoke verification writes to a hermetic location instead of the user's own
  production or unit-test directory.

There is no second instrumentation route. `os_log` is not used for editor events.

**Observed production route:** every diagnostic record carries its closed route name and a
`productionRoutePipe` channel marker, so a record written by an encoding probe or a test fixture is
distinguishable from one emitted by a real production route. `Scripts/verify-smoke-log.py` reads
those markers when checking a smoke run's log.

Performance sampling is explicitly lifetime-owned:

- each attached `EditorSession` owns one sampler;
- the sampler owns bounded samples and its periodic timer;
- detach/invalidation stops the timer, flushes once, and unregisters the sampler;
- the run coordinator weakly observes only live samplers for terminal flush; and
- no global collection strongly retains a session or sampler.

Metric names describe their actual boundaries:

- `nativeInputCallback`: native replacement delegate entry through source commit, attributed
  patch application, and selection restoration;
- `modeTransition`: requested mode change through visibility, focus, and selection restoration;
- `parseProjection`: parser, source index, and semantic projection only;
- `imageResolution`: inspection, metadata identity, thumbnail decode, and cache lookup, off the
  main actor, so budgeted as parsing is (100 ms); and
- `authoritativeApplication`: main-actor application of a completed authoritative result; and
- `sourceHighlightCompute`: off-main incremental source lexing for the captured document/session;
  its duration starts at incremental-lexer actor entry, excluding time queued behind a superseded
  demand, and includes the lexer's own rule-engine work;
- `sourceHighlightApplication`: main-actor application of matching bounded source attributes; and
- `layoutApplication`: TextKit layout for the range an applied patch changed. The
  `nativeInputCallback` boundary ends when the input delegate returns — after
  `storage.endEditing()` but before glyph generation, layout, and drawing — so without this
  metric every boundary measured a phase the app owns and none measured one TextKit owns, which
  is where perceived jank lives on the TextKit 1 compatibility path.

Every metric has a p95 budget in one exported table (`PerformanceSampler.budgetNanos`), asserted
against the values REQ-090 states. The budgets previously existed twice — as prose here and as
literals inside `flush()` — with nothing tying them.

Every Release performance proof records configuration, corpus identity, warmups, sample count,
median, p95, and failures for both `parseProjection` and `sourceHighlightCompute`; the source
compute matrix has at least one real production-route sample for every corpus/size shape, while
the complete 6 x 2 x 9 case matrix remains the authority for scenario/action coverage. Zero
executed samples for a required shape is a failing proof, never a skipped success.
The benchmark drains the initial source-cache seed before measuring typing actions, so its source
compute values describe the ordinary incremental-edit route rather than document-open work.
Each committed baseline also records a digest of the production benchmark and source-highlighting
implementation files, and each metric row records whether its declared p95 budget was exceeded.
Terminal diagnostic close signals durability immediately after the sink closes; re-enabling
sudden termination on the main actor is not part of the synchronous durability wait.
