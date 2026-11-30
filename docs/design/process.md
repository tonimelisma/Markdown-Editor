# Process tooling

GOVERNS: `script`

The repository's own process checks, shared with the other repositories on the process standard.
They need only POSIX sh, Python 3's standard library and `gh`, never Xcode, so they run the same
in a cloud session, on a Mac and in CI. The app's build, test and release tooling is
`Scripts/` ([verification](verification.md), [release](release.md)).

## The scripts

- `script/verify`: everything CI checks, in one command: `script/process-check`,
  `script/design-check`, `script/design-check-test`, `script/ci-tested-tree-test`, then the gate
  `Scripts/check.sh`. Off a Mac the gate exits 3 (INCOMPLETE), which is not a pass. CI runs its
  parts as jobs; a session does not run it before pushing (CLAUDE.md §2).
- `script/ci-tested-tree` (tested by `script/ci-tested-tree-test` with a stand-in `gh`): CI's
  `Already tested?` job. It prints the checkout's tree and whether an unexpired `ci-passed-<tree>`
  artifact from this repository proves that tree passed; scheduled and manual runs always say no
  ([ADR 0030](../adr/0030-ci-tests-each-tree-once.md)).
- `script/process-check` (settings in `script/process-check.conf`): every `Validates: REQ-###`
  tag names a requirement declared once, every requirement is `[verified]` with a test or
  `unverified:` with a reason, and every doc link and backticked repository path resolves.
- `script/design-check` (tested by `script/design-check-test`, which builds throwaway repositories):
  every `docs/design/*.md` has `GOVERNS:` under its title, every entry matches a file, and every
  file under `Markdown Editor/`, `Scripts/` and `script/` is governed by exactly one design doc.
- `script/pr-check`: run by CI on a pull request; the body fills every heading of
  `.github/pull_request_template.md`, and a PR titled `fix…` changes a test.
- `script/stage`: the increment's checkpoints over the GitHub REST API: `start` (main's latest
  runs, open issues, unanswered review comments), `pre-merge <PR>` (waits for the newest `CI gate`
  on the head and fails unless it is green), `post-merge <PR>` (squash-merges pinned to the head,
  waits for main's CI and the release it triggers, lists stray branches).
- `script/branch-cleanup`: run daily by `.github/workflows/branch-cleanup.yml`; deletes the
  branches of pull requests closed without a merge (GitHub deletes merged ones itself).

## Rules

- `process-check`, `pr-check`, `stage`, `branch-cleanup` and `ci-tested-tree` come from the shared process kit, and
  `design-check` from the same pattern in other repositories; a fix that applies to every
  repository is made in the kit too.
- A new top-level file under `script/` is governed here by the `script` entry; nothing else may
  claim it.
