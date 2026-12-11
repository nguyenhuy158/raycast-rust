# Raycast Rust

A native macOS application launcher with a Swift/AppKit interface and a statically linked Rust search core. Open the app once, then press **Control–Option–Space**, type an application name, and press **Return**. Change the launcher hotkey in **Settings** (Command–comma). Use the arrow keys to select, Escape to dismiss, and Command–Q to quit. Quit and relaunch after installing new applications to refresh the index.

Type an expression such as `24*7` or a conversion such as `100 USD to JPY` directly in the launcher. Press **Return** to copy the result. Currency conversions show the reference rate date.

Open **Create Note** to start a Markdown document or **Search Notes** to find one by title or text. In the floating editor, press **⌘P** to switch notes and **⌘N** to create another.

Search for **Clipboard History**, press Return, then choose **Start Recording**. Search captured entries and use **⌘K** to copy, pin, delete or pause. New, unpinned captures last for the session. [Import a Raycast v2 clipboard export](docs/clipboard-history.md#import-existing-raycast-clipboard-history) to keep its supported text entries and pins across relaunches. Direct paste requires macOS Accessibility permission.

Download the Apple Silicon build from [Releases](https://github.com/nguyenhuy158/raycast-rust/releases). Unzip it and move **Raycast Rust.app** into Applications. The downloadable build is ad-hoc signed. To build locally with Rust and the macOS command-line tools:

```sh
./build.sh
open "target/Raycast Rust.app"
```

[MVP checklist and performance measurements](docs/mvp.md) · [Raycast feature checklist](docs/raycast-features.md) · [Port handoff](docs/handoff-2026-12-11.md)
