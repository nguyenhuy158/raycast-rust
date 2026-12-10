# Raycast feature checklist for macOS

Compared on 2026-12-10 against Raycast Rust 0.3.0. The reference for screen layout was the locally installed Raycast 1.104.39. The feature inventory uses the current [Raycast Manual](https://manual.raycast.com/), which also describes newer versions. Scope covers the desktop launcher, bundled tools, extensions and AI at the feature level. Individual Store extensions, iOS features, billing and enterprise administration are outside this inventory.

## Core Features

All 13 features listed in the [Raycast homepage footer](https://www.raycast.com/) are pending in v0.3.0. Calculator covers inline calculations and conversions. Raycast MCP refers to the server that exposes Raycast tools to other clients.

- [ ] [Raycast AI](https://www.raycast.com/core-features/ai)
- [ ] [Raycast Notes](https://www.raycast.com/core-features/notes)
- [ ] [Raycast Focus](https://www.raycast.com/core-features/focus)
- [ ] [Clipboard History](https://www.raycast.com/core-features/clipboard-history)
- [ ] [Window Management](https://www.raycast.com/core-features/window-management)
- [ ] [Snippets](https://www.raycast.com/core-features/snippets)
- [ ] [File Search](https://www.raycast.com/core-features/file-search)
- [ ] [Quicklinks](https://www.raycast.com/core-features/quicklinks)
- [ ] [Calculator](https://www.raycast.com/core-features/calculator)
- [ ] [Calendar](https://www.raycast.com/core-features/calendar)
- [ ] [System](https://www.raycast.com/core-features/system)
- [ ] [Emoji Picker](https://www.raycast.com/core-features/emoji-picker)
- [ ] [Raycast MCP](https://manual.raycast.com/ai/model-context-protocol#raycast-mcp-server)

## Verified launcher behavior

- [x] Invoke the panel with Control–Option–Space.
- [x] Search installed applications by name or ordered letters.
- [x] Show application icons, move selection with the arrow keys and launch with Return.
- [x] Dismiss with Escape and reopen.

See the [MVP acceptance checklist](mvp.md) for runtime evidence.

## Partial coverage

| Raycast feature | Available in the port | Remaining |
| --- | --- | --- |
| [Root search](https://manual.raycast.com/search-bar) | Application results | Mixed command and content results, favorites and suggestions |
| [Applications](https://manual.raycast.com/applications) | Find, open, reveal in Finder | Additional management actions and preferences |
| [Action Panel](https://manual.raycast.com/action-panel) | Application actions menu | Searchable panel and richer contextual actions |
| [Keyboard shortcuts](https://manual.raycast.com/keyboard-shortcuts) | Toggle, arrows, Return, Escape and application actions | Broader command navigation |

## Launcher settings and navigation

Unchecked items are missing in the port.

- [ ] [Custom aliases and per-command shortcuts](https://manual.raycast.com/command-aliases-and-hotkeys)
- [ ] [Settings UI](https://manual.raycast.com/settings)
- [ ] [Import and export preferences](https://manual.raycast.com/import-export)
- [ ] [Navigation commands](https://manual.raycast.com/navigation)

## Other built-in tools

Unchecked items are missing in the port.

- [ ] [Translation](https://manual.raycast.com/translate)
- [ ] [Screenshot tools](https://manual.raycast.com/screenshots)
- [ ] [Extension Store and runtime](https://manual.raycast.com/extensions)

## Power features

Unchecked items are missing in the port.

- [ ] [Hyper Key](https://manual.raycast.com/hyper-key)
- [ ] [Cloud sync](https://manual.raycast.com/cloud-sync)
- [ ] [Dynamic placeholders](https://manual.raycast.com/dynamic-placeholders)
- [ ] [Browser integration](https://manual.raycast.com/browser-extension)
- [ ] [Widgets](https://manual.raycast.com/widgets)
- [ ] [Script commands](https://manual.raycast.com/script-commands)
- [ ] [Custom themes](https://manual.raycast.com/themes)
- [ ] [Auto Quit](https://manual.raycast.com/auto-quit)
- [ ] [Run](https://manual.raycast.com/run)
- [ ] [Games](https://manual.raycast.com/games)

## AI and integrations

Unchecked items are missing in the port.

- [ ] [Quick AI](https://manual.raycast.com/ai/quick-ai)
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
- [ ] [Local models](https://manual.raycast.com/ai/local-models)
- [ ] [Extension models](https://manual.raycast.com/ai/extension-models)
- [ ] [Custom providers](https://manual.raycast.com/ai/custom-providers)
- [ ] [Bring your own key](https://manual.raycast.com/ai/bring-your-own-key)
- [ ] [Bring your own subscription](https://manual.raycast.com/ai/bring-your-own-subscription)
