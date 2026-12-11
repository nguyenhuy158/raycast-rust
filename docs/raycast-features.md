# Raycast feature checklist for macOS

This checklist tracks the main branch. See the [Apple Silicon releases](https://github.com/nguyenhuy158/raycast-rust/releases) for the features included in each downloadable build. The reference for screen layout was the locally installed Raycast 1.104.39. The feature inventory uses the current [Raycast Manual](https://manual.raycast.com/), which also describes newer versions. Scope covers the desktop launcher, bundled tools, extensions and AI at the feature level. Individual Store extensions, iOS features, billing and enterprise administration are outside this inventory.

## Comparing a feature on macOS

Use the installed Raycast reference and the released Rust app with the same query, appearance, selection and window size. Capture each window with synthetic input. Record observable differences and the action the user should be able to complete in the [comparison tracker](https://github.com/nguyenhuy158/raycast-rust/issues/26). After the change, repeat the capture and execute the action from the launcher. Attach the reference, before and after to the PR, and leave remaining differences on the tracker.

## Early port priorities

Clipboard History includes pins, [sequential pasting](clipboard-history.md#paste-sequentially), grouped paste formats and on-device image text search and actions to copy recognized text or QR values. The [v2 clipboard importer](clipboard-history.md#import-existing-raycast-clipboard-history) previews plain text, inline HTML, RTF and pins before merging them. A live Raycast v1 migration verified text and pins in the destination archive. A separate [PNG cache recovery](clipboard-history.md#recover-cached-png-images) restored 55 images with matching SHA-256 digests and preserved all 643 existing text entries, including seven pins. Original image pins, dates and completeness across all pages remain unverified. The floating Markdown note library supports creating, switching and searching documents in v0.14.0. Quicklinks in v0.7.0 includes five web searches and saved website or folder shortcuts with an optional application. Emoji Picker searches names, shortcodes and English keywords. By default, Return inserts into the previous app with Accessibility permission. Calculator handles arithmetic, dated currency rates and offline physical unit conversions. The order follows [Umino’s daily Raycast workflows](https://note.com/taraco_mom/n/n025eea326427?hl=en).

| Priority | Feature | Acceptance scenario on macOS |
| --- | --- | --- |
| 1 | [Clipboard History (partial)](clipboard-history.md) | Retrieve and paste an older text, URL, file or image. Pin an image and find it again. |
| 2 | Raycast Notes (floating Markdown library) | Create a note, write a heading and list, find another note by its content and switch to it. |
| 3 | Quicklinks (search templates and saved destinations) | Enter a search term for YouTube, Google, Maps, Amazon or Rakuten. Open a saved Canva project in a browser and an Obsidian vault folder in VS Code. |
| 4 | Emoji Picker (search and native insertion verified) | Search by name or meaning and insert the chosen emoji into the active text field. |
| 5 | Calculator (arithmetic, currency, physical units and copy) | Evaluate an expression, convert USD to JPY and enter `10ft in m` inside the launcher. Press Return to copy the result. |
| 6 | Snippets (plain text and dates) | Expand a keyword into saved text or today’s date. For example, typing `td` on January 21, 2026 inserts `20260121_`. |

A checked box means the named workflow has been verified. An open box with a description identifies the specific work still pending.

## Core Features

The 13 features below follow the [Raycast homepage footer](https://www.raycast.com/). Clipboard History and Raycast Notes have partial coverage. Calculator covers inline calculations and conversions. Raycast MCP refers to the server that exposes Raycast tools to other clients.

- [ ] [Raycast AI](https://www.raycast.com/core-features/ai)
- [ ] [Raycast Notes](https://www.raycast.com/core-features/notes) — Create Note opens a new Markdown document. Search Notes filters titles and content. The floating editor supports switching with Browse Notes (Command–P), creating with Command–N, heading and list formatting, bold (Command–B), italic (Command–I), and reopening the last note. Command–F opens the native find bar inside the current note. Replacing a match and reopening the saved Markdown note is verified. The original scratchpad remains in place. Since v0.16.0, pin notes with Shift–Command–P in the floating editor or Command–period in Search Notes. Pinned notes appear first in Browse Notes and Search Notes. Command–1 through Command–9 and Command–0 open the first ten pins from the editor. Create Daily Note opens a single local Markdown note for each calendar day, with a regional date heading and space to write below it. The editor accepts pasted or dropped image files and saves local image assets beside the Markdown document. Pasting and reopening a PNG is verified. A Finder drag on the installed build, richer formatting and sync remain open.
- [ ] [Raycast Focus](https://www.raycast.com/core-features/focus) — Start Focus Session accepts a goal and 1–1440 minutes or No Limit. The floating panel pauses, resumes, completes and restores sessions. Sleep suspends the countdown until wake. Selected apps are hidden when activated. Since v0.28.0, Settings can restore apps hidden by Focus when a session ends manually or expires. Restoration is off by default. Website rules hide Safari or Chrome when the focused window exposes a matching HTTP(S) domain through macOS Accessibility. Edit Focus Session updates the goal, total duration and block list while preserving elapsed time and pause state. Restart Session in the panel or menu bar resets the timer and resumes blocking with the same goal, duration and targets. Move to Menu Bar shows the timer with edit, pause/resume, restart, complete and detach actions. A blocked target can be snoozed from the panel or menu while the session clock continues. Settings offers No Snooze or 1, 3 (default), 5 and 10 minutes. This uses the existing app-hide and active-browser checks. Tab-level redirects, allow lists and categories remain open.
- [ ] [Clipboard History](https://www.raycast.com/core-features/clipboard-history) — The [workflow checklist](clipboard-history.md) covers capture, search, pins, copy, paste and migration. Full v1 history reconciliation remains open.
- [ ] [Window Management](https://www.raycast.com/core-features/window-management) — root commands tile the focused window into halves, quarters, horizontal thirds, two-thirds or any of six cells, maximize it within the available desktop, center it or restore its last frame. Requires macOS Accessibility permission. Settings → Window Management Gaps controls spacing between tiles and around the desktop in points. Move to Next Display and Move to Previous Display cycle the focused window through connected displays, retaining tiled placements or fitting a floating window on the destination. Space switching and custom layouts remain open.
- [ ] [Snippets](https://www.raycast.com/core-features/snippets) — Create Snippet saves a name, multiline text and an optional keyword. Search Snippets supports copy, paste, edit and delete. Pin Snippet moves a matching snippet above unpinned results. Pins survive edits and relaunch. Unpin Snippet restores alphabetical order. Import Snippets previews a Raycast JSON file, skips duplicates and imports entries with occupied keywords as unbound text. Export Snippets saves your library as JSON, including original placeholder text and optional keywords. Use Actions → Enable Keyword Expansion for accessible editable fields. Since v0.16.0, a failed enable request offers a button to open Accessibility Settings. Allow Raycast Rust there, then enable expansion again. A snippet with keyword `td` and text `{date format="yyyyMMdd"}_` expands to the local date followed by an underscore. The basic `{clipboard}` placeholder inserts the current pasteboard text on copy, paste or keyword expansion. Empty and non-text clipboards insert an empty string. With Clipboard History recording enabled, `{clipboard offset=1}` inserts text from the second most recent entry. Clipboard placeholders support chained text modifiers. After v0.29.0, the same modifiers also work on date, time, datetime, weekday and UUID placeholders. Rich text, sharing and additional placeholders remain open.
- [ ] [File Search](https://www.raycast.com/core-features/file-search) — Search Files queries the local Spotlight index by name in the home folder and Applications by default. Settings → File Search Folders lets you add folders, remove them or restore the defaults. Name searches, optional Content Search and Recently Used honor the selected folders. Enable Content Search in the same sheet to include text indexed by Spotlight. It defaults to off and ranks file-name matches first. Results show kind, size, modification date and the selected parent folder. Return opens the selected item. Actions reveals the selection in the configured macOS file viewer and shows its name, such as Show in Finder. Quick Look previews the selected file with ⌘Y or ⌘L. Space previews when the result list has focus and types a space in the query field. In the preview use ↑/↓ to change files and Esc to return to the query. An empty Search Files field shows recently used files by latest Spotlight usage or successful opens in Search Files. Typing an absolute path or a path under `~/` in root search offers the configured file viewer by name. Return opens the folder or reveals the file. Root Search shows up to five matching files before fallback commands and uses the same scopes and Content Search setting. Settings → Include Files in Root Search controls inline results. Search Files, inline results and Recently Used respect scoped `.gitignore`, `.ignore`, `.rayignore` and Git repository exclude rules. Use Ignore Files in File Search Folders is enabled by default.
- [ ] [Quicklinks](https://manual.raycast.com/quicklinks) — Search Quicklinks browses bundled and saved links by name. Return opens the selection. Actions can copy its name or link, or create a Quicklink. Saved Quicklinks also support editing and duplication. Import Quicklinks and Export Quicklinks use native JSON file panels. Saved entries round-trip name, link, iconName and openWith. Import validates the entire file, then adds new entries and reports identical entries and same-name conflicts. Supports HTTP(S), app deeplinks with a fixed scheme such as `obsidian://open` or `things:///show`, absolute paths, home-relative paths and up to three named or anonymous argument inputs. Pin Quicklink keeps a link at the top of Search Quicklinks across launches. Unpin Quicklink restores its original order. Date, time, datetime and weekday placeholders expand when opening a Quicklink and support custom formats, regional locales, offsets and chained modifiers. Clipboard text placeholders expand when opening a Quicklink and can share a template with arguments. Clipboard and argument modifiers support trim, uppercase, lowercase, percent-encode, json-stringify and raw, including chains. Create and Edit accept multiple tags. In Search Quicklinks, ⌘P opens the tag filter and the search field narrows matching names. Raycast Rust backups preserve tags in an optional JSON string array. Other dynamic placeholders, custom icons and opaque URI forms remain open.
- [ ] [Calculator](https://www.raycast.com/core-features/calculator) — root search evaluates arithmetic, dated currency rates and scalar unit conversions such as `10ft in m` and `32°F to °C`. Physical units work offline. Discounts, tips, included VAT, percentage changes and bill splits work offline, including `25% off $60 split 3`. Compound unit conversion (`5 N in kg*m/s^2`), products of two quantities (`3 kg * 2 m`) and feet/inches heights (`6′2″ to m`) work offline. Time zones work offline with IANA identifiers, city names and common aliases. Examples include `5pm ldn in sf`, `2026-03-15 17:00 Europe/London in America/Los_Angeles`, `time in tokyo`, and `diff Paris`. Undated times use today in the source zone. A nonexistent or repeated source time during a DST transition requires conversion from an unambiguous zone such as UTC. Day counts include `days until 31 Mar`, `days since march`, `days left in this month` and `workdays left in this month`. Remaining days exclude today. Workdays are Monday–Friday. Weekday scheduling, date arithmetic and broader compound expressions remain open.
- [ ] [Calendar](https://www.raycast.com/core-features/calendar) — My Schedule reads current and upcoming events for seven days after explicit Calendar authorization. Search titles, open an event in Calendar or join supported Google Meet, Zoom, Teams, Webex and public Jitsi Meet HTTPS links. Choose Calendars filters the agenda. Create Event saves a title, start and end time, destination calendar, optional location, multiline notes and a supported meeting link. My Schedule → Actions → Show Agenda in Menu Bar enables a current/next event indicator and a dropdown to join supported meetings. Dismiss Event hides the displayed occurrence from the menu bar through its end, including after relaunch. The event stays in My Schedule. Selected calendars apply to the menu. Show Upcoming Meeting in Root Search adds a joinable event to the empty launcher until it ends. Root Search Reminder Timing lets you choose 2, 5, 10, 15 or 30 minutes independently before and after the start. Both default to 10. Return joins the meeting. Invitations and automatic joining remain open.
- [ ] [System Commands](https://manual.raycast.com/system-commands) — Toggle Mute, Turn Volume Up/Down, Set Volume (0–100%), five preset output levels and Toggle System Appearance run from root search. Output controls depend on the active audio device. Appearance uses System Events and macOS Automation permission. Device selection, per-app audio, media, power/session, connectivity, storage, notifications and other display controls remain open.
- [x] [Emoji Picker](https://www.raycast.com/core-features/emoji-picker) — search the native grid, filter by category, find Unicode symbols and punctuation by name or glyph, choose a skin tone, pin favorites and insert into the previous text field. The macOS fixture verified the destination text contained the selected emoji.
- [ ] [Additional Emoji & Symbols workflows](https://manual.raycast.com/emoji-symbols) — Settings → Emoji Primary Action chooses Paste to Active App or Copy to Clipboard for Return. If direct insertion is unavailable, Return copies. ⌘Return copies in either mode. AI suggestions and inline autocomplete remain open.
- [ ] [Raycast MCP](https://manual.raycast.com/ai/model-context-protocol#raycast-mcp-server)

## Verified launcher behavior

- [x] Invoke the panel with Control–Option–Space.
- [x] Search installed applications by name or ordered letters.
- [x] Show application icons, move selection with the arrow keys and launch with Return.
- [x] Scroll launcher and Clipboard History section headings with their rows. Command–Up/Down jumps between sections and Option–Up/Down moves by one page of results. In Root Search, Command–1 through Command–9 perform the primary action on the numbered result, skipping section headings. Wheel scrolling preserves keyboard selection. Clipboard updates retain the visible entry and reading position.
- [x] Click another application to hide the launcher. Reopening from the shortcut resumes the prior screen, query and selection.
- [x] Dismiss with Escape and reopen.

See the [MVP acceptance checklist](mvp.md) for runtime evidence.

## Partial coverage

| Raycast feature | Available in the port | Remaining |
| --- | --- | --- |
| [Root search](https://manual.raycast.com/search-bar) | Favorites, local command suggestions, apps, commands, quicklinks and query actions for file search, Google and Dictionary | Additional providers and onboarding-based suggestions |
| [Applications](https://manual.raycast.com/applications) | Find, open, reveal in the configured file viewer, show package contents and copy an application’s name, path or bundle identifier | Additional management actions and preferences |
| [Action Panel](https://manual.raycast.com/action-panel) | Searchable in-launcher panel with fuzzy action matching, keyboard navigation, favorite toggles and contextual clipboard shortcuts | Command configuration submenus and additional actions |
| [Keyboard shortcuts](https://manual.raycast.com/keyboard-shortcuts) | Configurable launcher hotkey, per-command global hotkeys, arrows, Return, Escape and application actions | Broader command navigation |

## Launcher settings and navigation

- [x] Root Favorites — use Actions to add or remove applications, supported built-in commands, Quicklinks and Snippets. The empty-query root lists favorites first in saved order.
- [x] Empty search shows up to five suggested commands and applications below Favorites. It learns from the last 32 supported selections and fills unused slots with common built-in commands.

- [ ] [Custom aliases and per-command shortcuts](https://manual.raycast.com/command-aliases-and-hotkeys) — Use Actions → Set Alias on an application, built-in command, snippet or quicklink. Exact and prefix matches rise to the top of root search. Actions → Set Hotkey assigns a global shortcut to a command, including Paste Sequentially. Assigned chords appear in root results and in the Settings list, where they can be changed or removed. Direct paste requires Accessibility. Modifier-only gestures, shortcut suggestions and automatic argument focus remain open.
- [ ] [Settings UI](https://manual.raycast.com/settings) — open Settings with Command–comma or from root search. Record a global launcher hotkey or restore Control–Option–Space. Edit or clear assigned command hotkeys, control clipboard recording and excluded apps, and configure sequential paste timing and newlines. Additional Raycast settings remain open.
- [ ] [Import and export preferences](https://manual.raycast.com/import-export)
- [x] Search Menu Items in the active application, including nested menu paths and disabled items. Requires macOS Accessibility permission. [Navigation](https://manual.raycast.com/navigation)
- [x] Switch Windows lists titled windows from regular applications, filters by window or application name, and activates the selected window. Accessibility settings are accessible from the command. [Navigation](https://manual.raycast.com/navigation)
- [x] Switch Windows supports Minimize (⌘M), Close (⇧⌘W), Enter/Exit Fullscreen (⌘F), and Hide Application (⌘H) from the results list and Actions panel.

## Other built-in tools

- [ ] [Translation](https://manual.raycast.com/translate)
- [x] [Search Screenshots and Paste Latest Screenshot](https://manual.raycast.com/screenshots) — browse local screenshot images from Desktop and the macOS screenshot folder, combine `name:`, `text:` and `date:` filters, preview with Quick Look, copy recognized text or paste the selected or newest image. Text is recognized on demand by Vision and cached in memory.
- [ ] Additional screenshot tools — screen recordings, user-configured scopes, pins, cloud downloads and retention settings remain open.
- [ ] [Extension Store and runtime](https://manual.raycast.com/extensions)

## Power features

- [ ] [Hyper Key](https://manual.raycast.com/hyper-key)
- [ ] [Cloud sync](https://manual.raycast.com/cloud-sync)
- [ ] [Dynamic placeholders](https://manual.raycast.com/dynamic-placeholders) — Snippets expands date, time, date and time, weekday and UUID tokens. Temporal tokens accept signed calendar offsets and either a custom format or a system-supported locale such as `fr-FR`. Unicode locale extensions can select a 24-hour clock. Clipboard text supports history offsets. The v0.29.0 build accepts chained modifiers on clipboard text. Main also supports them on temporal and UUID placeholders. On main, named Snippet references expand one level. Missing, ambiguous and nested references stay literal. Snippet argument prompts remain open.
- [ ] [Browser integration](https://manual.raycast.com/browser-extension)
- [ ] [Widgets](https://manual.raycast.com/widgets)
- [ ] [Script commands](https://manual.raycast.com/script-commands)
- [ ] [Custom themes](https://manual.raycast.com/themes)
- [ ] [Auto Quit](https://manual.raycast.com/auto-quit)
- [ ] [Run](https://manual.raycast.com/run)
- [ ] [Games](https://manual.raycast.com/games)

## AI and integrations

- [x] [Quick AI](https://manual.raycast.com/ai/quick-ai) — open the command or press Tab on a launcher question, choose a local model, ask, stop or clear a streamed plain-text answer. Tools, Markdown rendering and handoff to AI Chat remain open.
- [ ] [AI Chat](https://manual.raycast.com/ai/ai-chat)
- [ ] [Dictation](https://manual.raycast.com/ai/dictation)
- [ ] [Screen awareness](https://manual.raycast.com/ai/screen-awareness)
- [ ] [AI commands](https://manual.raycast.com/ai/ai-commands)
- [ ] [AI extensions](https://manual.raycast.com/ai/ai-extensions)
- [ ] [Automations](https://manual.raycast.com/ai/automations)
- [ ] [Agents](https://manual.raycast.com/ai/agents)
- [ ] [MCP client integrations](https://manual.raycast.com/ai/model-context-protocol)
- [ ] [Skills](https://manual.raycast.com/ai/skills)
- [ ] [Projects](https://manual.raycast.com/ai/projects)
- [ ] [Personalization](https://manual.raycast.com/ai/personalization)
- [ ] [Local models](https://manual.raycast.com/ai/local-models) — Quick AI discovers installed Ollama models on an explicitly connected loopback port. Integration with other AI commands remains open.
- [ ] [Extension models](https://manual.raycast.com/ai/extension-models)
- [ ] [Custom providers](https://manual.raycast.com/ai/custom-providers)
- [ ] [Bring your own key](https://manual.raycast.com/ai/bring-your-own-key)
- [ ] [Bring your own subscription](https://manual.raycast.com/ai/bring-your-own-subscription)
