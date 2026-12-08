# Changelog

All notable changes to HotReloadKit are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.0.0] - 2026-12-08

### Added
- **SwiftUI & UIKit hot reload API**:
  - `View.hotreload(showsStatus:)` modifier (defaults to `showsStatus: false`).
  - `HotReloadRoot(showsStatus:content:)` container (defaults to `showsStatus: true`).
  - `HotReload.onReload(_:)` returning a `Combine.AnyCancellable` for UIKit view controllers and app delegates.
  - Zero-overhead no-op compilation outside Debug iOS Simulator builds.
  - Automatic startup guards skipping Xcode SwiftUI Previews and XCTest runs.
- **Xcode installation, uninstall, and custom build configurations**:
  - `hotreloadkit xcode-install`, `setup`, `uninstall`, and the `EnableHotReload` Swift Package Command Plugin.
  - Automatic iOS app target and Swift source folder discovery (classic groups and Xcode 16 synchronized folders, with nested root collapsing).
  - Support for custom Debug-like build configurations via `--configuration`.
  - Pre-build and build-time validation of conflicting iOS Simulator build settings.
  - Support-file version stamping (`--version` and `HotReloadKit.json` `supportVersion` drift warning).
- **Engine caching, scoped file watching, and session lifecycle**:
  - Cached InjectionLite engine dylib keyed by engine fingerprint, simulator architecture (`ARCHS`), and Xcode build version, avoiding redundant nested `xcodebuild` runs and enabling offline builds after initial warm-up.
  - Proxy and TLS environment variable forwarding during engine setup.
  - File watcher scoped to configured Swift source roots (instead of the entire repository worktree).
  - Automatic pruning of stale dead `session-*` directories.
- **Coding-agent CLI & skill**:
  - `hotreloadkit launch`, `status`, `wait`, and `doctor` commands with `schema_version: 1` JSON output, session/bundle/simulator selectors, fast-fail `stopped` detection in `wait`, and `.agents/skills/hotreloadkit/SKILL.md`.
- **Examples, test suites, and CI**:
  - SwiftUI and UIKit Xcode demo projects.
  - Swift (`HotReloadKitTests`), Python CLI (`Tests/CLI`), and Ruby Xcode setup (`Tests/Xcode`) test suites with GitHub Actions CI.
