# Clipboard History for macOS

## Port status

The [Raycast Clipboard History manual](https://manual.raycast.com/clipboard-history) describes the following workflows. Check an item after verifying the native port.

| Workflow | Current evidence or remaining work |
| --- | --- |
| Search, copy and paste | Search UI implemented. Isolated pasteboard test restores text, URLs, file references and PNG data. Direct paste into another app requires Accessibility and a focused destination. |
| Pin, unpin and delete | A pinned image survived reloading the local archive in the fixture test. Removing it persisted. |
| Recording controls | Start and pause are available in Actions. Recognition of concealed and transient pasteboard markers is implemented. Per-app exclusions remain pending. |
| Entry management | Command–E edits the display name. Pinned names persist and the original content stays searchable. Command–P opens the type filter for text, images, files, links, emails and hex colors. Content editing and bulk deletion by time remain pending. |
| Formats | Grouped items retain item order and captured text, link, file, PNG, TIFF, RTF and HTML representations. Actions offers plain text, PNG, RTF and HTML when every item can supply that format. TIFF conversion preserves image dimensions within the decoded-pixel limit. A named pasteboard fixture verified pin reload, format isolation and conversion failure preserving prior contents. The default plain-text preference and extra source formats remain pending. |
| Image and link tools | Actions can copy recognized image text or decoded QR text on device. Private pasteboard fixtures verified the exact output, grouped images, empty results and preservation of newer clipboard content. Captured and reloaded pinned images are searchable by recognized text. On-device indexing handles one entry at a time and keeps up to 32 Ki characters per entry in memory. Recognition-mode settings and link previews remain pending. |
| Other actions | System sharing, snippet creation and AI Chat handoff remain pending. |
| Preferences | Configurable retention, aliases, direct hotkeys, primary action, move-to-top and Universal Clipboard preferences remain pending. |
| Sequential paste | Paste sequence, reset, timeout and optional newline remain pending. |
| Ask Clipboard | AI-assisted search and editing remain pending. |

## Existing Raycast data

Raycast documents encrypted configuration exports and its own v1-to-v2 transfer. Its manual specifically identifies clipboard history as additional data carried by direct migration from v1. Compatibility between those formats and this independent app has not been verified. The port currently captures new entries after recording is enabled. [Import and Export](https://manual.raycast.com/import-export)
