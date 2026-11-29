# Commands, menus and toolbar

GOVERNS: `Markdown Editor/EditorCommand.swift`, `Markdown Editor/EditorCommandController.swift`, `Markdown Editor/EditorCommandValidation.swift`, `Markdown Editor/EditorMenuCommands.swift`, `Markdown Editor/EditorToolbarController.swift`, `Markdown Editor/LinkEditorSheet.swift`

The semantic formatting commands and the native surfaces that present them. Planning a
command's edit is [editing](editing.md)'s.

## Native command surface

- A window-scoped command model is the sole route for semantic formatting availability and
  execution. The menu bar and `NSToolbar` are presentations of that model.
- The owning window is resolved from the view hierarchy, never from the application's key window:
  during a second document's opening the key window is still the first one, so an ambient lookup
  can bind a controller or install a toolbar on the wrong document's window.
- Every toolbar command has a menu equivalent. Standard shortcuts include Command-B for bold,
  Command-I for italic, and Command-K for link editing.
- Toolbar items validate against the active window, mode, exact typed selection, and current
  source/presentation revision. Unsafe commands are disabled or refuse atomically through the
  same command route.
- The toolbar uses native overflow and never compresses labels into ambiguous ellipses inside the
  document content area.
- Link editing is a window-attached sheet. Application-modal formatting alerts are forbidden.
- Every toolbar command item carries an image as well as a label. An `NSToolbarItem` with neither
  an image nor a view draws as an empty control, and accessibility meaning never depends on the
  glyph: label, palette label, tooltip, and accessibility description all remain.
