# Clipboard History for macOS

## Port status

The [Raycast Clipboard History manual](https://manual.raycast.com/clipboard-history) describes the following workflows. Check an item after verifying the native port.

| Workflow | Current evidence or remaining work |
| --- | --- |
| Search, copy and paste | Search UI implemented. Isolated pasteboard test restores text, URLs, file references and PNG data. Direct paste into another app requires Accessibility and a focused destination. |
| Pin, unpin and delete | A pinned image survived reloading the local archive in the fixture test. Removing it persisted. |
| Recording controls | Settings and Actions can start or pause future captures. Settings shows recording status and lets you add or remove excluded applications. Passwords and Keychain Access are excluded by default. |
| Entry management | Command–E edits the display name. Pinned names persist and the original content stays searchable. Command–P opens the type filter for text, images, files, links, emails and hex colors. Content editing and bulk deletion by time remain pending. |
| Formats | Grouped items retain item order and captured text, link, file, PNG, TIFF, RTF and HTML representations. Actions offers plain text, PNG, RTF and HTML when every item can supply that format. TIFF conversion preserves image dimensions within the decoded-pixel limit. A named pasteboard fixture verified pin reload, format isolation and conversion failure preserving prior contents. The default plain-text preference and extra source formats remain pending. |
| Image and link tools | Actions can copy recognized image text or decoded QR text on device. Private pasteboard fixtures verified the exact output, grouped images, empty results and preservation of newer clipboard content. Captured and reloaded pinned images are searchable by recognized text. On-device indexing handles one entry at a time and keeps up to 32 Ki characters per entry in memory. Recognition-mode settings and link previews remain pending. |
| Other actions | System sharing, snippet creation and AI Chat handoff remain pending. |
| Preferences | Configurable retention, aliases, direct hotkeys, primary action, move-to-top and Universal Clipboard preferences remain pending. |
| Sequential paste | Paste sequence, reset, timeout and optional newline remain pending. |
| Ask Clipboard | AI-assisted search and editing remain pending. |

## Excluded applications

Open Settings, choose Add App under Excluded applications and select the app. Remove re-enables future captures from that app. Pausing preserves existing entries and pins. Resuming starts with the next clipboard change.

The recorder skips the whole copy if an item self-reports an excluded bundle ID via `org.nspasteboard.source` or an excluded app is frontmost when the change is observed. Pending clipboard changes are skipped when switching into or out of an excluded app. With exclusions configured it skips explicitly unknown source markers, and unmarked items when no frontmost app is available. An unmarked background copy can be attributed to the wrong frontmost app. Pause recording for workflows that require certainty.

Concealed, transient and auto-generated items are always skipped. Exclusion decisions happen before capturing content or indexing image text. [Pasteboard marker conventions](https://nspasteboard.org/)

## Existing Raycast data

Raycast documents encrypted configuration exports and its own v1-to-v2 transfer. Its manual specifically identifies clipboard history as additional data carried by direct migration from v1. Compatibility between those formats and this independent app has not been verified. The port currently captures new entries after recording is enabled. [Import and Export](https://manual.raycast.com/import-export)
