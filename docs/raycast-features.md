# Raycast feature checklist for macOS

Compared on 2026-12-10 against Raycast Rust 0.3.0. The reference for screen layout was the locally installed Raycast 1.104.39. The feature inventory uses the current [Raycast Manual](https://manual.raycast.com/), which also describes newer versions. Scope covers the desktop launcher, bundled tools, extensions and AI at the feature level. Individual Store extensions, iOS features, billing and enterprise administration are outside this inventory.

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

## Built-in tools

Unchecked items are missing in the port.

- [ ] [File search](https://manual.raycast.com/file-search)
- [ ] [Clipboard history](https://manual.raycast.com/clipboard-history)
- [ ] [Snippets and text expansion](https://manual.raycast.com/snippets)
- [ ] [Quicklinks](https://manual.raycast.com/quicklinks)
- [ ] [Notes](https://manual.raycast.com/notes)
- [ ] [Focus sessions](https://manual.raycast.com/focus)
- [ ] [Translation](https://manual.raycast.com/translate)
- [ ] [Emoji and symbols](https://manual.raycast.com/emoji-symbols)
- [ ] [Calendar and schedule](https://manual.raycast.com/calendar)
- [ ] [Inline calculations and conversions](https://manual.raycast.com/calculator)
- [ ] [Screenshot tools](https://manual.raycast.com/screenshots)
- [ ] [Window management](https://manual.raycast.com/window-management)
- [ ] [Extension Store and runtime](https://manual.raycast.com/extensions)

## Power features

Unchecked items are missing in the port.

- [ ] [Hyper Key](https://manual.raycast.com/hyper-key)
- [ ] [Cloud sync](https://manual.raycast.com/cloud-sync)
- [ ] [Dynamic placeholders](https://manual.raycast.com/dynamic-placeholders)
- [ ] [Browser integration](https://manual.raycast.com/browser-extension)
- [ ] [Widgets](https://manual.raycast.com/widgets)
- [ ] [System commands](https://manual.raycast.com/system-commands)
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
- [ ] [MCP](https://manual.raycast.com/ai/model-context-protocol)
- [ ] [Skills](https://manual.raycast.com/ai/skills)
- [ ] [Projects](https://manual.raycast.com/ai/projects)
- [ ] [Personalization](https://manual.raycast.com/ai/personalization)
- [ ] [Local models](https://manual.raycast.com/ai/local-models)
- [ ] [Extension models](https://manual.raycast.com/ai/extension-models)
- [ ] [Custom providers](https://manual.raycast.com/ai/custom-providers)
- [ ] [Bring your own key](https://manual.raycast.com/ai/bring-your-own-key)
- [ ] [Bring your own subscription](https://manual.raycast.com/ai/bring-your-own-subscription)
