# Changelog

All notable changes to Parfocal will be documented here.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and the project follows [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.0.2] - 2026-12-12

### Added

- Same-window recording tours with empty shells, beat timing, a live macOS
  corner drag and terminal-row checks for stacks of up to five panes.
- An experimental 720p dashboard capture and a [recording guide](docs/recording.md).

### Changed

- The recorder tracks a verified Rex window by process and window ID after
  initial title matching, so terminal title changes no longer break capture.

## [0.0.1] - 2026-12-12

### Added

- Tab-scoped Rex accordion action with automatic terminal discovery and
  independent focus selections per column.
- Adaptive sizing, burst handling and selective restoration of managed
  dividers. Compatible columns can grow or shrink while enabled.
- Synthetic dashboard showcase and window-only macOS recording tools,
  including an experimental compact layout for stacks of four or more.
- Geometry, lifecycle, mixed-stack and terminal workload tests, plus
  research on Rex compatibility, motion and module loading.

[Unreleased]: https://github.com/wdphoto/parfocal/compare/v0.0.2...HEAD
[0.0.2]: https://github.com/wdphoto/parfocal/compare/v0.0.1...v0.0.2
[0.0.1]: https://github.com/wdphoto/parfocal/tree/v0.0.1
