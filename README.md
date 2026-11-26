# MacMixer

[![CI](https://github.com/zexy2/mac-audio-mixer/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/zexy2/mac-audio-mixer/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/zexy2/mac-audio-mixer)](https://github.com/zexy2/mac-audio-mixer/releases)
![macOS 14.2+](https://img.shields.io/badge/macOS-14.2%2B-111827?logo=apple&logoColor=white)
![Swift 6](https://img.shields.io/badge/Swift-6.0-F05138?logo=swift&logoColor=white)
![License: MIT](https://img.shields.io/badge/license-MIT-2563eb.svg)
![Status: experimental](https://img.shields.io/badge/status-experimental-f59e0b.svg)

Native macOS menu-bar mixer for independent volume and mute control per active audio application.

> **Status:** experimental open-source development project. The current build is for local testing and is not a notarized end-user release.

<p align="center">
  <img src="docs/assets/macmixer-two-apps.png" alt="MacMixer popover showing independent Chrome and WhatsApp controls" width="451">
</p>

<p align="center"><sub>Real UI snapshot from the development Mac. It demonstrates the product surface, not universal hardware compatibility.</sub></p>

## Why MacMixer

macOS exposes a system-wide output volume, but not a reliable public per-application volume slider. MacMixer uses Apple's Core Audio process-tap model to capture selected application output, apply gain or mute in memory, and send the processed mix to the current default output device.

The project intentionally avoids virtual audio drivers, kernel extensions, microphone recording, screen capture, and network services.

## What it does

- Controls active audio applications from a menu-bar popover.
- Applies per-application gain from `0%` to `100%`.
- Mutes and unmutes one application without changing other rows.
- Shows application icons and human-readable names.
- Groups helper processes under their parent application.
- Keeps active call applications visible while their PCM output is temporarily silent when Core Audio still exposes the session.
- Separates Chrome instances only when they use different OS-level `--user-data-dir` paths.
- Persists volume and mute profiles by application or concrete Chrome-instance identifier.
- Follows the current default output and rebuilds the graph after output changes.
- Restores the normal output path when graph setup fails or the engine stops.
- Provides a read-only diagnostic probe for machine-specific reports.

## Important boundaries

These are technical constraints, not unfinished documentation:

- Chrome's built-in Profile menu does not create separate OS-level audio processes. Multiple profiles inside one Chrome instance remain one mixer row. Independent control requires separate Chrome instances with different user-data directories.
- Protected, exclusive, undiscoverable, or unsupported application streams may not appear or may not be controllable.
- MacMixer's slider is an in-graph per-app gain. It does not boost audio beyond the source signal and does not replace macOS's final device-level output control.
- macOS communication ducking, Bluetooth profile changes, HDMI transitions, and application-specific attenuation can occur outside MacMixer's graph. MacMixer does not claim to disable every such behavior.
- The Chrome plus WhatsApp call scenario passed on the development Mac as a user-reported live test. That result does not prove compatibility with every Mac, output device, macOS point release, or application version.
- The current package is ad-hoc signed. It is not ready for public download until Developer ID signing, Hardened Runtime, notarization, stapling, and packaged-artifact testing are complete. See [Release readiness](docs/RELEASE.md).

## Product surface

| Area | Current behavior |
| --- | --- |
| Control | Per-app volume and mute |
| Range | `0%`–`100%` gain |
| Output | Current default macOS output |
| Discovery | Active output/input processes resolved to user-facing apps |
| Persistence | Versioned local `UserDefaults` payload |
| Audio data | Processed in memory; not written to disk |
| Distribution | Local `.app` build; no driver or kernel extension |
| Minimum OS | macOS 14.2 |

## How the audio path works

```mermaid
flowchart LR
    UI[Menu-bar UI] -->|volume / mute| Engine[AudioMixerEngine]
    Store[ProfileStore] --> Engine
    Catalog[Core Audio process catalog] --> Grouping[Process grouping]
    Grouping --> Engine
    Engine --> Tap1[Application process tap]
    Engine --> Tap2[Application process tap]
    Tap1 --> Aggregate[Private aggregate device]
    Tap2 --> Aggregate
    Aggregate --> Output[Current default output]
```

The realtime callback reads gain values through atomic storage. It does not allocate, log, call Swift actors, touch the filesystem, or acquire a heavyweight lock. Unsupported buffer layouts stop the graph and expose an error instead of producing unverified audio.

## Requirements

- macOS 14.2 or newer.
- Swift 6.0 toolchain from Xcode or compatible Xcode Command Line Tools.
- A working default output device for live audio operation.
- System Audio Recording permission for the MacMixer app bundle when the live engine starts.

The package declares macOS 14.2 as its deployment target. The app bundle declares the same value through `LSMinimumSystemVersion`.

## Build and run

From the repository root:

```bash
swift test -Xswiftc -warnings-as-errors
swift build -c debug
swift build -c release
./Scripts/build-app.sh
open build/MacMixer.app
```

`Scripts/build-app.sh` asks SwiftPM for its actual release binary directory, creates `build/MacMixer.app`, copies [Resources/Info.plist](Resources/Info.plist), and applies an ad-hoc local signature. Generated `.build/` and `build/` output is ignored by Git.

### First launch and permission

1. Launch `build/MacMixer.app`.
2. Open the MacMixer speaker icon in the menu bar.
3. Start or leave the engine enabled.
4. Allow MacMixer in **System Settings → Privacy & Security → Screen & System Audio Recording**.
5. Toggle the engine off and on, or press **Restart**, after granting permission.

If macOS reports missing access, use **Open Privacy Settings** in the popover and start the engine again. The purpose string is defined by `NSAudioCaptureUsageDescription` in [Resources/Info.plist](Resources/Info.plist).

## Use MacMixer

1. Start audio or a call in Chrome, WhatsApp, or another supported application.
2. Open the MacMixer menu-bar popover.
3. Adjust the application's slider or press its speaker button to mute it.
4. Press **Refresh Apps** when an application has just started producing audio.
5. Use **Reset Profiles** to restore stored app settings.
6. Use **Restart MacMixer** to rebuild the app and audio graph.
7. Use **Quit MacMixer** to stop the engine and exit.

The global macOS output slider remains the final device-level control. MacMixer's slider controls application gain inside the Core Audio graph.

## Chrome instance isolation

Chrome's normal profile switcher is not enough for independent audio control because profiles share the same operating-system audio process. MacMixer supports separate rows only for separate Chrome instances.

| Chrome setup | MacMixer behavior |
| --- | --- |
| Multiple profiles from Chrome's built-in Profile menu | One row; same OS-level audio process |
| Separate instances with different `--user-data-dir` paths | Separate rows with independent gain values |
| **Separate Chrome profiles** action | Copies recently active profiles into MacMixer-owned local directories and launches them independently |

Example isolated instances:

```bash
open -na "Google Chrome" --args --user-data-dir="$HOME/Library/Application Support/MacMixer/Chrome-Work"
open -na "Google Chrome" --args --user-data-dir="$HOME/Library/Application Support/MacMixer/Chrome-Personal"
```

The optional migration flow is dry-run first:

```bash
swift run -c release MacMixerProbe --prepare-chrome
```

After reviewing the plan and quitting Google Chrome completely:

```bash
swift run -c release MacMixerProbe --prepare-chrome --apply --launch
```

This flow never overwrites an existing destination, leaves the original Chrome directory untouched, and can copy cookies or other sensitive browser state. Full steps are in [MANUAL-TEST.md](MANUAL-TEST.md); data handling is in [docs/PRIVACY.md](docs/PRIVACY.md).

## Diagnostics

The probe is read-only by default. It does not start the mixer graph or change audio levels unless `--live-test` is explicitly used.

```bash
swift run -c release MacMixerProbe --diagnose
swift run -c release MacMixerProbe --debug
```

`--diagnose` prints macOS version, CPU architecture, Rosetta state, default output, sample rate, and user-facing application discovery without starting the graph. It is the first command to collect for a machine-specific issue.

The opt-in live probe requires Chrome audio to already be playing:

```bash
swift run -c release MacMixerProbe --live-test
```

It exercises discovery, a 50% gain request, graph health, and teardown. It cannot prove perceived loudness, WhatsApp isolation, communication ducking, or every output-device route.

## Verification

### Automated checks

```bash
swift test -Xswiftc -warnings-as-errors
swift build -c release
./Scripts/build-app.sh
codesign --verify --deep --strict build/MacMixer.app
plutil -lint Resources/Info.plist
```

The test suite covers gain math, stereo PCM layouts, process grouping, helper normalization, Chrome profile planning/cloning, profile persistence, fake graph lifecycle, output changes, silent-call visibility, self-exclusion, and cleanup behavior.

### Live acceptance

Real TCC permission, device routing, audible volume changes, call behavior, Bluetooth/HDMI transitions, and Force Quit restoration belong to the manual checklist in [MANUAL-TEST.md](MANUAL-TEST.md). Record PASS/FAIL with macOS version, architecture, output device, and commit.

Do not convert unit-test, CI, or one-Mac results into a universal compatibility claim. See [docs/COMPATIBILITY.md](docs/COMPATIBILITY.md).

## Privacy and safety

- Audio is processed in memory and is not recorded to disk.
- This project sends no audio, profile data, diagnostics, or telemetry over a network.
- It requests system-audio access only; it does not record microphone or screen content.
- Only volume and mute profiles are persisted. Live process lists are not.
- Failed graph setup stops the temporary path and attempts to restore normal output.
- The Chrome isolation flow copies browser data locally. Treat destinations as sensitive and remove them when no longer needed.

Read the complete boundary in [docs/PRIVACY.md](docs/PRIVACY.md).

## Repository layout

```text
Sources/
  AudioMixerCore/       Models, grouping, persistence, gain math, Chrome helpers
  AudioMixerEngine/     Core Audio discovery, taps, aggregate graph, lifecycle
  MacMixerApp/           SwiftUI/AppKit menu-bar application
  MacMixerProbe/         Read-only diagnostics and opt-in probes
Tests/
  AudioMixerCoreTests/  Deterministic model, grouping, profile, and DSP tests
  AudioMixerEngineTests Fake-backend lifecycle and graph tests
Resources/              App Info.plist and permission purpose string
Scripts/                Local `.app` packaging helper
docs/                   Architecture, compatibility, privacy, and release docs
.github/                CI, issue forms, and pull-request template
```

## Documentation

- [Manual acceptance test](MANUAL-TEST.md) — live verification on a real Mac.
- [Architecture](docs/ARCHITECTURE.md) — modules, graph lifecycle, discovery, and realtime rules.
- [Compatibility](docs/COMPATIBILITY.md) — support contract and evidence levels.
- [Privacy and data handling](docs/PRIVACY.md) — local data flow and Chrome-copy warning.
- [Release readiness](docs/RELEASE.md) — local build versus public distribution gates.
- [References](docs/REFERENCES.md) — primary Apple, Swift, and GitHub documentation.
- [Contributing](CONTRIBUTING.md) — development workflow and pull-request evidence.
- [Security policy](SECURITY.md) — private vulnerability reporting guidance.
- [Support](SUPPORT.md) — issue information and redaction rules.
- [Changelog](CHANGELOG.md) — user-visible development history.
- [Citation](CITATION.cff) — software citation metadata.

## Contributing

Start with [CONTRIBUTING.md](CONTRIBUTING.md). Keep changes focused, add deterministic tests for behavior changes, preserve realtime-thread rules, and label live-system evidence as manual. Never include audio recordings, Chrome profile copies, cookies, tokens, or unredacted personal paths in issues or pull requests.

## License

MacMixer is distributed under the [MIT License](LICENSE).
