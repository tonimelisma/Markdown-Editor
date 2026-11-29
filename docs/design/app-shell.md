# App shell and updates

GOVERNS: `Markdown Editor/Markdown_EditorApp.swift`, `Markdown Editor/AppUpdater.swift`, `Markdown Editor/Info.plist`, `Markdown Editor/Assets.xcassets`, `Markdown Editor/Licenses`, `Scripts/make-app-icon.py`

The application around the documents: the SwiftUI `App`, its AppKit delegate and document
controller, the bundle's declarations, and the updater.

## Application and document stack

- `Markdown_EditorApp` declares the SwiftUI scene and the app's commands. AppKit's document stack
  owns New, Open, Save, autosave, Versions, tabs and Open Recent (REQ-014);
  `MarkdownDocumentController` makes `MarkdownDocument` its document class.
- `MarkdownAppDelegate` holds the process-level decisions: whether this run is a unit-test host,
  a smoke run or a benchmark run, and, in a smoke run, which screen to present
  (`MARKDOWN_EDITOR_SMOKE_SCENE`, [verification](verification.md)).
- `Info.plist` declares the Markdown document type and its imported type, and Sparkle's settings
  (`SUFeedURL`, `SUPublicEDKey`, automatic checks and installs, no system profile).
- `Assets.xcassets` holds the app icon, which `Scripts/make-app-icon.py` draws in code
  ([ADR 0013](../adr/0013-apache-2-0-a-readme-and-an-app-icon-drawn-in-code.md)), and the accent
  colour. `Licenses/` carries the bundled cmark-gfm's and Sparkle's licence texts.

## Updates

- `AppUpdater` is the only owner of Sparkle and of the application's only network access, the
  update check (REQ-030, REQ-033). It starts only when the bundle carries `SUPublicEDKey` and an
  HTTPS `SUFeedURL`, and never in a test host or a smoke or benchmark run (REQ-034). The key is
  set only in the Release configuration, so a Debug build never replaces itself.
- Sparkle accepts a download only when its EdDSA signature matches `SUPublicEDKey`. How the key
  is derived and the archive signed is [release](release.md)'s.
- Updates install when the app quits, after `NSDocument` autosave.
