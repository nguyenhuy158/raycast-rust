# Raycast Rust

A native macOS application launcher with a Swift/AppKit interface and a statically linked Rust search core. Open the app once, then press **Control–Option–Space**, type an application name, and press **Return**. Use the arrow keys to select, Escape to dismiss, and Command–Q to quit. Quit and relaunch after installing new applications to refresh the index.

Download the Apple Silicon build from [Releases](https://github.com/nguyenhuy158/raycast-rust/releases). Unzip it and move **Raycast Rust.app** into Applications. The downloadable build is ad-hoc signed. To build locally with Rust and the macOS command-line tools:

```sh
./build.sh
open "target/Raycast Rust.app"
```

[MVP checklist and performance measurements](docs/mvp.md) · [Raycast feature checklist](docs/raycast-features.md)
