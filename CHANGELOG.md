# Changelog

All notable changes to Parfocal will be documented here.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and the project follows [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.0.15] - 2026-12-17

### Fixed

- Column requests survive transient pauses and report stale-request
  rejections even across API retries.
- Recovery classifies transient views and storage/API failures as retryable
  and gives specific guidance for structural mismatches.
- Confirmed divider ownership compares ratios exactly in every mode.
- Status and logs live in Application Support, the lifetime guard survives
  Caches purges, and the wrapper enforces a wall-clock wake deadline.
- The shell protocol uses machine-readable status metadata with legacy
  fallback; the palette reads operation markers with streamed framing.

### Changed

- Split controller updates into observe, release/rebase, toggle, and apply
  helpers with named modes and result codes; bounded installer scans and
  typed plans.

## [0.0.14] - 2026-12-16

### Added

- Add a reversible macOS `install.sh` install/uninstall helper that previews
  without loading the config, validates a staged config, compares exact
  actions and ordered bindings, backs up config and rolls back on failure
  without reloading Rex or touching running controllers. It preserves
  user-owned bindings and pre-existing module links.
- Shorten the install quick start and document one optional, user-owned
  `shift+cmd+f → parfocal_toggle` example with Settings/keymap/chord caveats.
- Run the installer and manual install suites from `sh tests/check.sh`.

### Changed

- Expand install/removal coverage for exact actions, ordered bindings,
  optional bindings, cold inventories, link provenance, shared profiles,
  rollback and uninstall safety.

## 0.0.13 - 2026-12-16

### Fixed

- Distinguish retryable recovery waits from blocked recovery, label stored
  reasons as last observed, and keep the Status picker non-resizing. Treat old
  lost clients, connected old apps, active guests, non-app clients, settling
  relaunched apps and temporarily unavailable client lists with distinct
  guidance.

## 0.0.12 - 2026-12-15

### Added

- A contributor guide with the code map, safety invariants and checks.

### Fixed

- Recover after the Mac app relaunches. Recovery adopts the new app only if it
  is the sole connected local macOS app for the same user, owns the terminals,
  and the old app is gone, and only if the saved topology and confirmed ratios
  still match exactly. Recovery records now store the app's peer. Records from
  before this change still need **Keep current layout** after a relaunch.
- Confirm a focused-column request the listener claims just as the sender
  gives up, instead of reporting it as unconfirmed. Report a request that
  could not be withdrawn. When a request to a running listener times out,
  say it is still pending instead of showing Status as if it were delivered.
  Explain rejected IDs.
- Refuse a non-boolean `recover` argument instead of treating it as true.

### Changed

- Explain that a relaunched app's old client can remain listed for about a
  minute before recovery can proceed.

## 0.0.11 - 2026-12-15

### Added

- Run the non-UI checks together with `sh tests/check.sh`.

### Fixed

- Explain changed app identities, invalid recovery fields and unsupported
  layers. Reject empty targets before starting a listener.
- Verify the session and physical window in visible tests and refuse stale
  recording targets. Setup and teardown now prompt for an explicit handoff.

## 0.0.10 - 2026-12-15

### Added

- Toggle the focused column independently of other stacks. The tab toggle
  stops all selected columns. Changing a stack's topology clears its selection.

### Fixed

- Retire satisfied divider claims on a verified stop. Preserve unknown lock
  files without turning interrupted setup or cleanup into a legacy lock.
- Recover focus when terminal sizes arrive late and finish multi-column frame
  changes across out-of-order notifications and transient size errors.

## 0.0.9 - 2026-12-14

### Added

- Document the tested Rex baseline and update sign-off, and cover broken-module
  upgrades and guarded recovery offline.

## 0.0.8 - 2026-12-14

### Changed

- Document repair of legacy Parfocal loaders and the guarded replacement block.

## 0.0.7 - 2026-12-14

### Fixed

- Give the Status picker its required title so it can show pending recovery
  and offer **Keep current layout**.
- Reflow healthy columns after the focused stack runs out of size retries,
  without waiting for another window resize.

### Removed

- The demo recording and compositing scripts are now local-only; the accordion
  and optional Mac resize presets are unchanged.

## [0.0.6] - 2026-12-14

### Added

- Remember a manually resized expanded pane's height as a percentage for
  subsequent selections in that column, until the stack changes or toggle-off.
- Check the active tab with **Parfocal: Status**. After a controller crash,
  restore confirmed divider changes on the next toggle or keep the current layout.
- Calibrate pane overhead with the optional `chrome_rows` setting.

### Changed

- Try the browser prototype with native keyboard controls, even without JavaScript.
- Use macOS `lockf` instead of Perl to prevent duplicate controllers.

### Fixed

- The [protected config block](INSTALL.md) reports Parfocal import errors
  without aborting unrelated imports. Existing installs need the new block.
- Pause on unsupported layouts and non-terminal panes instead of exiting
  with a pane expanded. Resume when the tab is safe to manage.
- Retry transient client lookups and preserve manual divider edits during recovery.
- Preserve the previous recovery or status record on incomplete writes. Refuse
  **Keep** if the recovery record changed or its digest is unavailable.
- Resize healthy columns even when another stack reports stale terminal sizes.
  Keep window resize notifications that arrive during a focus change.

## [0.0.5] - 2026-12-13

### Fixed

- Allow tiled panes to expand with minimized floats present; visible floats still pause writes.
- Reuse managed controller directories after crashes without taking a live lock.
- Preserve manual divider edits across refocus and disable.
- Identify ordinary Rex Mac windows for the optional 16:9 presets even when
  Rex doesn't expose an Accessibility identifier.

### Added

- Layouts with a full-width bottom terminal under independent
  accordion columns. Parfocal leaves the bar height and column widths under
  user control while the native window resizes.
- Optional Mac presets for 1280×720 and 1920×1080
  with shared restoration of the original window frame.
- Crash, shared-session, tab lifecycle and Vim/offline Pi soak tests.

## 0.0.4 - 2026-12-13

### Added

- Window-only comparison of Snappy, Natural and Off. Keep one instant write
  per changed divider; no synthetic easing or preference changes at runtime.

## 0.0.3 - 2026-12-13

### Changed

- Reflow visited columns on terminal size notifications without idle polling.
- Use compact sizing from four panes, retain larger neighbors for pairs and triples.
- Allow more time for new terminals to settle and handle disappearing panes
  during size sampling. Exercise both nesting orders through five panes.

## [0.0.2] - 2026-12-12

### Added

- Same-window recording tours with empty shells, beat timing, a live macOS
  corner drag and terminal-row checks for stacks of up to five panes.
- An experimental 720p dashboard capture and a recording guide.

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

[Unreleased]: https://github.com/wdphoto/parfocal/compare/v0.0.15...HEAD
[0.0.15]: https://github.com/wdphoto/parfocal/compare/v0.0.14...v0.0.15
[0.0.14]: https://github.com/wdphoto/parfocal/compare/v0.0.6...v0.0.14
[0.0.6]: https://github.com/wdphoto/parfocal/compare/v0.0.5...v0.0.6
[0.0.5]: https://github.com/wdphoto/parfocal/compare/v0.0.2...v0.0.5
[0.0.2]: https://github.com/wdphoto/parfocal/compare/v0.0.1...v0.0.2
[0.0.1]: https://github.com/wdphoto/parfocal/tree/v0.0.1
