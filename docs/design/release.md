# Release

GOVERNS: `Scripts/release.sh`, `Scripts/appcast.sh`, `Scripts/sparkle-key.sh`, `Scripts/sparkle-advisories.sh`, `Scripts/release-version.sh`, `Scripts/adhoc-harden.sh`, `Scripts/test-adhoc-harden.sh`, `Scripts/test-release-scripts.sh`, `Scripts/lib/app-paths.sh`

How a commit on `main` becomes an update installed copies accept. The workflow, the `release`
environment and the one-time setup are in [development](../development.md); the decisions are
ADRs [0010](../adr/0010-cloud-first-development-ci-is-the-mac-sparkle-is-the.md),
[0011](../adr/0011-no-mac-not-even-once-the-update-key-comes-from-a-secret-and.md),
[0012](../adr/0012-an-ad-hoc-app-needs-the-library-validation-exception-and-a.md),
[0014](../adr/0014-a-release-launches-its-bundle-twice-the-first-launch-s-stall.md) and
[0015](../adr/0015-no-apple-developer-account-releases-are-ad-hoc-for-good.md).

## Pipeline

1. `.github/workflows/release.yml` runs after CI passes on a push to `main`. Its first step fetches
   the seed `SPARKLE_SEED` keylessly from Azure Key Vault (GitHub's OIDC token for the `release`
   environment, exchanged at Entra ID for a Key Vault token) and passes it to
   `Scripts/release.sh`.
2. `Scripts/release.sh` publishes only when the paths in `Scripts/lib/app-paths.sh` differ from the
   newest release; CI's `changes` job reads the same list, so the tree a release publishes is one
   the macOS job built.
3. It refuses while the pinned Sparkle has known advisories (`Scripts/sparkle-advisories.sh`).
4. The version is the next patch of the `MARKETING_VERSION` series (`Scripts/release-version.sh`);
   `CFBundleVersion` is the commit count, the number Sparkle compares.
5. `Scripts/sparkle-key.sh` derives the Ed25519 update key as SHA-256 of a fixed label and the
   seed, so every release has the same key and nothing else is stored. Its public half is stamped
   into the build as `SUPublicEDKey`, and the build is checked to carry it.
6. The app is signed ad hoc with the library-validation exception (`Scripts/adhoc-harden.sh`).
7. The exact signed bundle is launched twice through `Scripts/smoke-test.sh`; nothing is published
   unless it passes.
8. The archive is signed with the update key and the signature checked with Sparkle's own
   `sign_update --verify`. `Scripts/appcast.sh` writes the feed naming only the newest build.
9. The release `v<x.y.z>` holds the disk image, the archive and `appcast.xml`, and is marked
   latest; only the newest three releases are kept.

The update key never changes: a different seed strands every installed copy. The pure parts
(version, feed, key derivation and signature) are tested by `Scripts/test-release-scripts.sh`, and
the re-signing by `Scripts/test-adhoc-harden.sh`, both run by the gate.
