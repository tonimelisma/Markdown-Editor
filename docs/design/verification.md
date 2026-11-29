# Process-level verification

GOVERNS: `Scripts/check.sh`, `Scripts/smoke-test.sh`, `Scripts/smoke-screenshot.sh`, `Scripts/screenshots.sh`, `Scripts/verify-smoke-log.py`, `Scripts/test-verify-smoke-log.sh`, `Scripts/find-window-id.swift`, `Scripts/leak-smoke.sh`, `Scripts/test-leak-report-parser.sh`, `Scripts/agent-drive.swift`, `Scripts/agent-drive`, `Scripts/Fixtures`, `Scripts/cloud-setup.sh`, `Scripts/lib/build-settings.sh`

The gate (`Scripts/check.sh`, CLAUDE.md §2) and the scripts that launch the built app and read
what it records: the smoke run, the window screenshot, the screenshot gallery, the leak run and
the agent's drive ([ADR 0017](../adr/0017-an-agent-drives-the-app-on-a-mac-runner-to-look-tests-still.md)).
None of them drives the UI as a proof (CLAUDE.md §4). `Scripts/cloud-setup.sh` is the
SessionStart hook and `Scripts/lib/build-settings.sh` the build settings the gate and the smoke
builds share.

## Smoke run

**Process-level smoke verification (`ARC-Q12`):** `Scripts/smoke-test.sh` launches the built
application directly (bypassing Launch Services) on `Scripts/Fixtures/smoke-basic.md` with
`--diagnostic-smoke-exit` and the diagnostics-directory override, then asserts only on the
structured JSON Lines records the run produces — sequence order, a `documentOpened` record, a
bounded `hostUpdateEnded` count (the livelock guard; a healthy run settles at 2), no `error`/
`fault` record, and a terminating `runEnd` record. It never drives, reads, or asserts on the UI.
The run additionally performs one accepted text insertion and one accepted semantic command
before settling (REQ-115). Without them the verification proved only open-and-idle, so
`editRefused` — the record that would have surfaced COR-25 and the four commands COR-26 fixed —
could never fire in a process-level run.

**How those edits reach the app, and why that is still inside the carve-out.** They are invoked
on the same window-scoped `EditorCommandController` a toolbar click would use, obtained by
walking `NSApp.windows` to that window's toolbar delegate (ARC-024 makes the command controller
window-scoped, so the window *is* its owner). No synthetic event is dispatched, no accessibility
API is used, no pixel or view state is read, and every assertion afterward is still made purely
on structured diagnostic records. This is a deliberate judgement, recorded rather than left
implicit: reaching a controller through `NSApp.windows` touches a UI object, so a stricter
reading of "must not drive, read, or assert on any user interface" would require a non-UI
accessor instead. There is no such accessor today, and inventing a parallel registry purely for
verification would add exactly the kind of second route this architecture forbids. If that
judgement is ever revisited, the alternative is a non-UI production handle on the session — not a
relaxation of the assertion rule.

The idle-settle ceiling is 8 for this script (it edits) and 4 for the screenshot script (it does
not). A healthy run measures 2, reproducibly; the previous ceiling of 20 left ten-fold slack on
the one metric that exists to catch a self-feeding reconciliation loop.

Both scripts copy the fixture tree to a temporary working directory before launching. Autosave in
place (REQ-005) means a launched app can write to whatever it opens, so a verification run must
never be pointed at the repository's own fixtures.

This is the narrow, explicit exception described in `CLAUDE.md` §4; it does not replace or excuse
any other automated proof.

**Process-level screenshot verification (`ARC-Q13`; REQ-104):** `Scripts/smoke-screenshot.sh`
runs the same shape of process-level smoke verification against a richer fixture
(`Scripts/Fixtures/smoke-rich.md`, covering headings, emphasis, strikethrough, inline code,
links, a local image, ordered/unordered/task lists including nesting, blockquotes, a fenced code
block, a table, a thematic break, and literal raw HTML) and additionally captures exactly one
screenshot of the application's own on-screen window — never the full screen, which would leak
whatever else happens to be displayed and is unrelated to this verification. The window is
located by the exact process ID the script launched via `Scripts/find-window-id.swift`
(`CGWindowListCopyWindowInfo` matched on `kCGWindowOwnerPID`, which needs no Accessibility
permission, only the calling process's own Screen Recording permission) — not by owner-name
substring, which could otherwise select a window belonging to a real document the user already
had open — and captured with `screencapture -l<windowID>`, which does not require the target
application to be frontmost or key. Screenshotting waits for a `hostUpdateEnded` record after
`availabilityChanged` turns editable, plus a short fixed margin, since availability changing is
a session-state signal that precedes the host view's own update pass and the window server's
actual compositing. The screenshot is mandatory visual-review evidence for the agent and the
user at the close of every build increment — it is never itself a pass/fail assertion. This
script's exit status is not determined solely by the structured diagnostic checks it shares with
`Scripts/smoke-test.sh`: it also fails earlier, with a distinct error message, if the environment
cannot support a capture at all (no Screen Recording permission, the window never appears, or
`screencapture` itself fails) — a caller must distinguish an environment/capture failure from a
genuine application diagnostic failure by the error text, not by exit code alone. Restoration-
state veto uses the same `-ApplePersistenceIgnoreState YES` process argument as
`Scripts/smoke-test.sh`, for the same reason.

## Screenshot gallery

**Screenshot gallery (REQ-151):** `Scripts/screenshots.sh` runs that same capture once per
screen and commits the results to `docs/screenshots/`, so the repository contains a current
picture of the product. It is documentation, not a gate — `Scripts/check.sh` does not run it —
but each image is still copied into the repository only after that run's own structured log
passes the `Scripts/verify-smoke-log.py` checks, so a committed image cannot claim a render the
log calls unhealthy. Each scene runs to the application's own bounded self-termination rather
than being killed after the capture: killing it loses the end-of-run performance summaries the
verifier requires.

A screen an ordinary launch does not reach — Source mode, the link sheet — is named at launch
with `MARKDOWN_EDITOR_SMOKE_SCENE` and presented by the application itself
(`MarkdownAppDelegate.SmokeScene`, `presentSmokeScene`). The applier reaches the window-scoped
`EditorCommandController` through the window's toolbar delegate (ARC-024) — the same handle
`exerciseSmokeEdits` uses — and issues the same commands a toolbar click issues, so no UI is
driven and `CLAUDE.md` §4 holds. Like every other smoke affordance the variable is gated on
`--diagnostic-smoke-exit` (REQ-144), and no scene can change document content: the link scene
opens the sheet and never commits it. Appearance is forced through the argument domain
(`-AppleInterfaceStyle Dark`, `-NSRequiresAquaSystemAppearance YES`), never by application code —
the product has no appearance setting of its own.
