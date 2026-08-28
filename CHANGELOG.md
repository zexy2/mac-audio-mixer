# Changelog

This file records user-visible changes. The project follows a conservative release policy: a passing build is not treated as a public release until the live acceptance and macOS distribution gates are complete.

## [0.1.0] — development baseline

This is the initial development baseline, not a notarized public distribution release.

- Native SwiftUI/AppKit menu-bar application.
- Per-application volume and mute through the Core Audio process-tap path.
- Application icons, helper-process grouping, profile persistence, and default-output tracking.
- Separate OS-level Chrome instance support and opt-in local profile migration.
- Deterministic unit tests, fake audio backends, local `.app` packaging, and macOS CI.
- Portable build-path resolution, self-process exclusion, format diagnostics, and compatibility documentation.
