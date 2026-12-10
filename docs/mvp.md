# macOS MVP checklist

The first release covers the daily launcher loop. Comparison on macOS 14.7.6 (Apple Silicon) used the installed Raycast 1.104.39 and the independently built Rust application.

- [x] Open the packaged app from Finder or with `open`.
- [x] Bring the search window forward from another application with Control–Option–Space.
- [x] Search installed applications. Typing `calc` surfaced Calculator in both apps.
- [x] Move the selection down and up using the keyboard.
- [x] Press Return on Calculator. The launcher disappeared and macOS reported Calculator as the frontmost application.
- [x] Show an empty result for an unmatched query, dismiss with Escape, then reopen.
- [x] Build in release mode, verify the bundle signature, run format, Clippy and tests.

## Native interface and Rust core

Version 0.2.0 uses Swift/AppKit for the window, keyboard input, installed app icons and Launch Services. Rust owns discovery, the in-memory catalog and ranking. UniFFI generates the Swift bindings at build time. The app links the Rust core statically and resolves display data for visible rows on demand.

## Performance

On the test Mac, indexing 139 local app bundles took 10.05 ms in the 0.2.0 release test. Across 2,000 queries over that in-memory index, median lookup took 11.1 µs and p95 took 16.2 µs. This measures ranking and result collection. Window rendering and the selected application's startup are separate. The release executable measured 1,820,032 bytes. One process sample after launch measured about 66 MiB RSS.

```sh
cargo test --release --locked benchmark_installed_app_search -- --nocapture
```

The index is built at startup. Typing searches precomputed lowercase names in memory. Results rank exact, prefix, substring and ordered-letter matches. AppKit and the system shortcut handler sleep between events.

## Remaining Raycast features

- [ ] File search and quicklinks
- [ ] Clipboard history and snippets
- [ ] Calculator expressions and script commands
- [ ] Extension API and store compatibility

The original installed executable directory exposed zero Swift source units to Rust Anything. REA reported that its local native analysis providers were unavailable. The comparison above uses observable UI behavior. Ranking equivalence across the full Raycast catalog, Intel builds and Apple notarization are unverified.
