# Clipboard History for macOS

## Port status

The [Raycast Clipboard History manual](https://manual.raycast.com/clipboard-history) describes the following workflows. Check an item after verifying the native port.

| Workflow | Current evidence or remaining work |
| --- | --- |
| Search, copy and paste | Search UI implemented. Isolated pasteboard test restores text, URLs, file references and PNG data. Direct paste into another app requires Accessibility and a focused destination. |
| Pin, unpin and delete | Pin, unpin and delete single entries. Delete Entries… previews and confirms bulk deletion by copy time or across the whole history. |
| Recording controls | Settings and Actions can start or pause future captures. Settings shows recording status and lets you add or remove excluded applications. Passwords and Keychain Access are excluded by default. |
| Entry management | Command–E edits the display name. Pinned names persist and the original content stays searchable. Command–P opens the type filter for text, images, files, links, emails and hex colors. Edit Content opens a multiline editor for text, links and colors. Text groups have a selector for each item. Saving replaces only changed members with the new plain text and retains a valid edited URL for native links. Bulk deletion by time remains pending. |
| Formats | Grouped items retain item order and captured text, link, file, PNG, TIFF, RTF and HTML representations. Actions offers plain text, PNG, RTF and HTML when every item can supply that format. TIFF conversion preserves image dimensions within the decoded-pixel limit. A named pasteboard fixture verified pin reload, format isolation and conversion failure preserving prior contents. Settings → Prefer pasting as plain text converts text-only groups on Paste to Active App. Copy to Clipboard, explicit Paste as actions and groups containing files or images preserve their respective formats. Extra source formats remain pending. |
| Image and link tools | Actions can copy recognized image text or decoded QR text on device. Private pasteboard fixtures verified the exact output, grouped images, empty results and preservation of newer clipboard content. Captured and reloaded pinned images are searchable by recognized text. On-device indexing handles one entry at a time and keeps up to 32 Ki characters per entry in memory. In Settings, Text Recognition controls automatic image indexing. Turning it off clears searchable image text immediately. Fast and Accurate select the Vision mode. Explicit text and QR actions remain available. Link previews remain pending. |
| Other actions | Share… opens the macOS share picker for text, links, email addresses, images and grouped files. Save as Snippet creates a draft from eligible text. AI Chat handoff remains pending. |
| Preferences | Assign a command alias or hotkey from the launcher Actions menu. Settings → Clipboard Primary Action selects Paste to Active App (default) or Copy to Clipboard for Return. Command-Return runs the alternate action. Enable Update history after action to move the selected entry to the top of its pinned or recent section when you copy or paste it. The preference starts off. Keep history for defaults to Current Session. Opt into a day, week, one/three/six months, one year, or unlimited to save recorded entries across launches. Expiry uses the last copy date and applies only to local unpinned captures. Pins and imported entries keep their existing lifetime. Existing local count and byte limits still apply. Universal Clipboard preferences remain pending. |
| Sequential paste | Paste one entry at a time, reset the sequence and configure its timeout and trailing newline in Settings. See [Paste Sequentially](#paste-sequentially). |
| Ask Clipboard | AI-assisted search and editing remain pending. |

### Delete multiple entries

In Clipboard History, choose **Actions → Delete Entries…** or press **⇧⌘X**. Choose the last 5, 15 or 30 minutes, the last hour or 24 hours, or all entries. The scope covers the whole history, including entries hidden by a search or type filter. Pinned entries are kept unless you select **Include pinned entries**. Entries without a known copy date match only **All Entries**. Review the counts and click **Delete** to confirm. Entries captured, copied again or newly pinned after you open the chooser are kept.

## Excluded applications

Open Settings, choose Add App under Excluded applications and select the app. Remove re-enables future captures from that app. Pausing preserves existing entries and pins. Resuming starts with the next clipboard change.

The recorder skips the whole copy if an item self-reports an excluded bundle ID via `org.nspasteboard.source` or an excluded app is frontmost when the change is observed. Pending clipboard changes are skipped when switching into or out of an excluded app. With exclusions configured it skips explicitly unknown source markers, and unmarked items when no frontmost app is available. An unmarked background copy can be attributed to the wrong frontmost app. Pause recording for workflows that require certainty.

Concealed, transient and auto-generated items are always skipped. Exclusion decisions happen before capturing content or indexing image text. [Pasteboard marker conventions](https://nspasteboard.org/)

## Import existing Raycast Clipboard History

1. In **Raycast v2**, run **Export Settings & Data** and save the encrypted `.rayconfig` on your Mac. For history still in Raycast v1, first use **Migrate from Raycast v1** in v2 and verify that your history and pins appear there. Raycast requires v1.104.16 or later for this transfer. If v2 offers to transfer hotkeys, you can keep using the v1 hotkeys by declining. [Raycast’s import and export manual](https://manual.raycast.com/import-export)
2. In **Raycast Rust**, open **Clipboard History → Actions → Import Raycast Clipboard History…**. Choose the v2 export and enter its passphrase in the native secure field.
3. Choose **Preview**. Review the number of supported text entries, pins and skipped entries. **Import** merges supported entries into the local archive. **Cancel** leaves it untouched.

The importer reads the v2 `RAYCFG3` format. The importer keeps grouped plain text, inline HTML and ASCII RTF, including entries that only contain rich text. Preview counts entries with omitted representations and whole entries skipped, including their pins. A group is skipped if any item has no supported format. External asset references, encoded binary data and image-only groups are skipped. Reimporting an older text-only batch can restore its rich formats when the original timestamp and ordered plain texts match. Imported text and pins survive relaunch. Repeating the same import preserves local entries and avoids adding the same imported entries twice.

The source export stays on disk. The passphrase is used locally to unlock it. Support was tested with a synthetic encrypted export. An import from a real owner export still needs verification.

## Paste Sequentially

Open the launcher from the destination app, search **Paste Sequentially**, and press Return. Each invocation pastes one entry, newest first, including all captured formats and grouped items. A pin keeps an entry in history without moving it ahead of newer copies in the sequence. macOS Accessibility permission is required to send the paste keystroke. The commands are also available in Clipboard History’s Actions panel.

A new clipboard change or the configured idle timeout starts again at the newest entry. At the end, the launcher shows **End of paste sequence**. Run **Reset Paste Sequence** to start over immediately. In Settings, choose a timeout of 30 seconds, 1 minute (default), or 3 minutes. **Add a new line after pasting text** defaults to on and applies to plain text, HTML and RTF. Links retain their URL representation. Files and images keep their original data. Entries saved before copy timestamps were introduced use their existing order after dated entries.

### Import plain text from Raycast v1

On a Mac running English Raycast v1, choose **Clipboard History → Actions → Import Text from Raycast v1…**. Raycast Rust needs Accessibility permission. **Preview** opens the source list and selects entries so the app can compare each row with its detail. Leave Raycast in front until the preview appears. Escape cancels. If another app takes focus, reopen Raycast Rust to see why the preview stopped. Retry from Start opens a fresh scan. After a failed continuation, Review Earlier Preview shows the last completed batch. The source selection is restored before the preview.

Review the verified, pinned, skipped and combined counts, then choose **Import**. Eligible entries must be identified as text and match both the full displayed row and the source character count. A shortened row, uncertain pin state, image, file or group cannot establish the original text this way. Equal UTF-8 texts are combined and a pinned copy retains its pin. The import saves plain text with unknown source dates. A repeat preserves locally removed pins. Long scans pause every two minutes. Choose **Continue Scan** to read the next part of the same list, or **Import** to save the verified subset. A clipboard change prevents resuming. The preview also reports when the row or size limit prevents further scanning.

Before changing an existing archive, the app saves a private copy in the **Clipboard Migration Backups** folder alongside **PinnedClipboard.plist** in Application Support/Raycast Rust. For a first-time import, a backup ending in **.empty.plist** records the empty starting history. A v2 export remains the option for supported entries that need richer data.

## Save as Snippet

Select a text entry in Clipboard History, press **⌘K**, and choose **Save as Snippet**. Give it a name and optionally a keyword, edit the prefilled text, then save. Rich text becomes plain text. For a group of text items, each item starts on a new line in its original order. Saving opens the new item in Search Snippets. Cancel returns to the selected clipboard entry.

## Recover cached PNG images

In Clipboard History → Actions, choose **Recover PNG Images from Cache Backup…** and select the backup folder containing the PNGs. The preview counts new images, exact duplicates and skipped PNGs. It reads direct children only, skips links and does not search your Mac. The staging limit is 64 MiB of unique PNG data and 16 MiB per file.

**Recover Images** verifies a private backup of the existing on-disk history before adding new images. Recovered images keep the original PNG bytes and start unpinned with no known copy date. Matching PNGs already in history keep their dates, pins, names and grouping. Cache files alone cannot establish the original order, pins, dates or even whether the source entry still existed in Raycast.
