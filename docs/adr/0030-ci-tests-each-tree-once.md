# 0030. CI tests each tree once

- Status: accepted
- Date: 2026-11-29

## Context and problem

The full suite (`Scripts/check.sh` on the `xcode-27` runner, about four minutes) ran on every
pull request event and again on the push to `main` of the same tree, and sessions also ran it, or
`script/verify`, before pushing. A description edit after a green run, a re-run and the push of a
pull request merged while up to date each paid for a macOS build and test of a tree that had
already passed. The `changes` job's release check must keep holding: a push to `main` builds any
tree Release would publish (v1.0.1 was published from a tree no macOS job had passed on `main`).
The macOS job's run on `main` is also the only one that saves the compilation cache every later
pull request restores.

## Decision drivers

- The five-minute budget per commit (CLAUDE.md §2) and the macOS runner's queue.
- No release of a tree whose macOS job has not passed.
- The next pull request's build starts from a cache of current `main`.
- One mechanism, shared with the other repositories on the process standard.

## Considered options

### Run everything on every event (as before)

- Good: nothing to reason about.
- Bad: the same tree is built and tested two to four times; sessions wait on a local full run
  that CI repeats.
- Failure modes: none new; only cost.

### Skip the slow jobs when the tree already passed (`script/ci-tested-tree`)

- Good: a description edit, a re-run and an up-to-date merge cost seconds of Linux; a session
  runs only the tests it touched.
- Bad: one more job and an artifact per passed run; `main` no longer rebuilds an up-to-date merge,
  so the cache needs its own refresh.
- Failure modes: a proof recorded for a tree the macOS job never passed would let `main` and
  Release skip it. The proof is therefore recorded only when the macOS job ran and passed in that
  run; a documentation-only run, which skips it, records nothing.

### Keep the macOS job unskipped on `main`

- Good: the cache is saved by the job that already saves it.
- Bad: every merge re-tests a tree its pull request tested, which is most of the cost removed.

## Decision

Skip the slow jobs (`Portable steps (Linux)`, `Build, test and smoke (Xcode 27)`) when
`script/ci-tested-tree` finds the gate's `ci-passed-<tree>` artifact for the checkout's tree; the
weekly and manual runs never skip. The gate uploads that artifact only when the macOS job passed
in its run. A push to `main` that skips the macOS job runs `Refresh the build cache (tested tree)`
instead: `xcodebuild build-for-testing` with the verification settings, no tests and no smoke,
then the same cache save. Release reads nothing from CI but its conclusion: `Scripts/release.sh`
builds, launches and publishes the tree on its own.

## Consequences

- Sessions run only the tests they wrote or touched and the fast checks; the full suite is CI's.
- A pull request need not be up to date with `main`: the push to `main` tests a merged tree it has
  not seen, and skips one it has.
- Concurrency cancels superseded runs on pull requests only; runs on `main` always finish.

## Confirmation

`script/ci-tested-tree-test` (run by CI's `Process` job) covers the decision and the artifact
lookup. The gate fails unless the skipped jobs are exactly the ones `Already tested?` allowed to
skip.

## Retirement proof

A runner or cache service that makes a full macOS run as cheap as the Linux lookup, or a change of
`CI gate`'s required inputs that the tree no longer captures (secrets, runner images that a run
must re-verify per commit).

## Reversal plan

Remove the `tested` and `cache` jobs and the two `needs`/`if` lines, and the gate's proof upload;
one workflow edit.
