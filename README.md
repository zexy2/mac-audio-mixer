# MacMixer

Native macOS menu-bar mixer for independent volume and mute control per active audio application.

> **Status:** experimental, open-source development project. The current build is intended for local testing; it is not a notarized end-user release.

MacMixer uses Apple's Core Audio process-tap model to capture selected application output, apply a per-application gain, and send the processed audio to the current default output device. It does not install a virtual audio driver, kernel extension, or background network service.

## What it provides

- Per-application volume from `0%` to `100%`.
- Per-application mute and unmute.
- Application icons and human-readable application names.
- Process grouping for helper processes such as Chrome Helper and WhatsApp Helper.
- Separate rows for Chrome instances that use different `--user-data-dir` locations.
- Profile persistence keyed by the concrete app or Chrome-instance identifier.
- Default-output-device tracking with graph rebuild on output changes.
- Fail-safe graph teardown when capture or playback setup fails.
- A menu-bar popover with refresh, restart, quit, permission, and login-item controls.

## Important limitations

These are product constraints, not missing documentation:

- Chrome's built-in Profile menu does not create separate operating-system audio streams. Profiles inside one Chrome instance remain one controllable row. Independent Chrome control requires separate OS-level instances with different user-data directories; see [Chrome instance isolation](#chrome-instance-isolation).
- macOS applications that use protected, exclusive, or otherwise undiscoverable audio may not appear or may not be controllable.
- MacMixer controls the tap/aggregate audio path. It does not promise to disable every form of macOS communications ducking or attenuation applied outside that path.
- System Audio Recording permission, output-device routing, Bluetooth/HDMI transitions, call isolation, and what a person hears are live acceptance concerns. They are not proven by unit tests or CI.
- An app may remain visible during a silent call while its input session is active; a completely unobservable session may still disappear.
- The current build script creates an ad-hoc signed `.app`. It is not suitable for public direct distribution until it is Developer ID signed, hardened, notarized, stapled, and tested as a packaged artifact. See [Release readiness](docs/RELEASE.md).

## Privacy and safety boundary

MacMixer is deliberately local:

- Audio is processed in memory and is not recorded to disk.
- No audio, profile data, or diagnostics are sent over the network by this project.
- The app requests system-audio access only; it does not request microphone or screen-capture content for recording.
- User profiles are stored in versioned `UserDefaults` data. Only volume/mute settings are persisted; live process lists are not.
- Failure paths stop the temporary graph and restore the normal output path as far as Core Audio permits. Normal stop and Force Quit restoration still require the manual acceptance test.
- The optional Chrome isolation flow copies browser profile data locally. A copied profile can contain sensitive browser state such as cookies or session data. Do not run that flow on a shared machine, and remove copies you no longer need.

For the detailed data-flow boundary, read [Privacy and data handling](docs/PRIVACY.md).

## How the audio path works

```mermaid
flowchart LR
    UI[Menu-bar UI] -->|volume / mute| Engine[AudioMixerEngine]
    Store[ProfileStore] --> Engine
    Catalog[Core Audio process catalog] --> Grouping[Process grouping]
    Grouping --> Engine
    Engine --> Tap1[App process tap]
    Engine --> Tap2[App process tap]
    Engine --> Aggregate[Private aggregate device]
    Tap1 --> Aggregate
    Tap2 --> Aggregate
    Aggregate --> Output[Current default output]
```

The realtime callback reads gain values from atomic storage. It does not call Swift actors, allocate memory, or perform logging on the audio thread. Unsupported buffer layouts stop the graph and surface a degraded/error state instead of emitting unverified audio.

## Repository layout

```text
Sources/
  AudioMixerCore/       Models, process grouping, profile persistence, gain math, Chrome helpers
  AudioMixerEngine/     Core Audio discovery, taps, aggregate graph, lifecycle
  MacMixerApp/           SwiftUI/AppKit menu-bar application
  MacMixerProbe/         Read-only diagnostics and opt-in Chrome preparation tool
Tests/
  AudioMixerCoreTests/  Deterministic model, grouping, profile, and DSP tests
  AudioMixerEngineTests Fake-backend lifecycle and graph tests
Resources/              App Info.plist and permission purpose string
Scripts/                Local `.app` packaging helpers
docs/                   Architecture, privacy, and release documentation
.github/                CI, issue forms, and pull-request template
```

## Requirements

- macOS 14.2 or newer.
- Swift 6.0 toolchain; Xcode with a compatible Swift 6 toolchain or Xcode Command Line Tools.
- An Apple Silicon Mac is recommended for the current local build, but the source does not embed a user-specific home path.
- A default output device for live audio operation.
- System Audio Recording permission for the app's bundle identifier when the live engine starts.

The Swift package declares macOS 14.2 as its deployment target. The app bundle also declares `LSMinimumSystemVersion = 14.2`.

## Build from source

From the repository root:

```bash
swift test -Xswiftc -warnings-as-errors
swift build -c debug
swift build -c release
./Scripts/build-app.sh
open build/MacMixer.app
```

The packaging script builds the `MacMixer` executable, creates `build/MacMixer.app`, copies [Resources/Info.plist](Resources/Info.plist), and applies an ad-hoc local signature. It does not notarize the app.

### First launch and permission

1. Launch `build/MacMixer.app`.
2. Open the MacMixer speaker icon in the menu bar.
3. Start or leave the engine enabled.
4. Allow MacMixer in **System Settings → Privacy & Security → Screen & System Audio Recording**.
5. Toggle the engine off and on, or use **Restart**, after granting permission.

If macOS reports that access is missing, use **Open Privacy Settings** in the popover and start the engine again. The purpose string is defined by `NSAudioCaptureUsageDescription` in [Resources/Info.plist](Resources/Info.plist).

## Using MacMixer

1. Start audio in Chrome, WhatsApp, or another supported application.
2. Open the MacMixer menu-bar popover.
3. Adjust the app's slider or press its speaker button to mute it.
4. Use **Refresh** when an app has just started producing audio.
5. Use **Reset Profiles** to restore stored app settings to defaults.
6. Use **Restart** to rebuild the app and audio graph; use **Quit** to stop it completely.
7. Enable **Start at login** only if you want macOS to launch the app at login.

The global macOS output slider remains the final device-level control. MacMixer's slider is a per-app gain inside its tap graph; it is not a replacement for the system output control.

## Chrome instance isolation

| Chrome setup | MacMixer behavior |
| --- | --- |
| Multiple profiles from Chrome's built-in Profile menu | One row, because they share the same OS-level Chrome audio process |
| Separate instances with different `--user-data-dir` paths | Separate rows and independent gain values |
| MacMixer's optional **Separate Chrome profiles** flow | Copies recently active profiles into new local instance directories and launches them independently |

For a clean test, use directories that are not already in use:

```bash
open -na "Google Chrome" --args --user-data-dir="$HOME/Library/Application Support/MacMixer/Chrome-Work"
open -na "Google Chrome" --args --user-data-dir="$HOME/Library/Application Support/MacMixer/Chrome-Personal"
```

The optional migration flow is dry-run first:

```bash
swift run -c release MacMixerProbe --prepare-chrome
```

Review the plan, quit Google Chrome completely, then apply and launch:

```bash
swift run -c release MacMixerProbe --prepare-chrome --apply --launch
```

The flow never overwrites an existing destination and leaves the original Chrome directory untouched. It can use substantial disk space and copies browser state; treat the destination as sensitive data. Full steps and expected results are in [MANUAL-TEST.md](MANUAL-TEST.md).

## Diagnostics

The probe does not start the mixer graph or change audio levels unless the explicit live-test flag is used:

```bash
swift run -c release MacMixerProbe
swift run -c release MacMixerProbe --debug
swift run -c release MacMixerProbe --diagnose
```

`--diagnose` prints the current macOS version, architecture, Rosetta state, default output, and user-facing audio-app discovery without starting the graph. This is the first command to request from someone reporting a machine-specific problem.

The opt-in live test requires Chrome audio to already be playing and exercises discovery, a 50% gain request, graph health, and teardown:

```bash
swift run -c release MacMixerProbe --live-test
```

Run live diagnostics only when you are comfortable changing the selected audio path. They cannot validate audible loudness, WhatsApp isolation, or every output device.

## Verification boundary

### Automated

The test suite covers gain math, stereo/interleaved PCM handling, process grouping, helper normalization, Chrome profile planning/cloning, profile persistence, fake graph lifecycle, output changes, silent-call visibility, and cleanup behavior.

CI runs:

```bash
swift test -Xswiftc -warnings-as-errors
swift build -c release
```

### Manual

The live acceptance boundary is documented in [MANUAL-TEST.md](MANUAL-TEST.md). It includes permission, Chrome and WhatsApp behavior, output switching, Bluetooth/HDMI transitions, silent-call retention, normal stop, Force Quit restoration, and the final PASS/FAIL record.

Do not describe the project as fully validated until the relevant manual checks have been run on the target Mac and output devices.

## Documentation map

- [Manual acceptance test](MANUAL-TEST.md) — user-operated live verification.
- [Architecture](docs/ARCHITECTURE.md) — modules, graph lifecycle, discovery, and realtime rules.
- [Privacy and data handling](docs/PRIVACY.md) — local data flow and Chrome-copy warning.
- [Compatibility](docs/COMPATIBILITY.md) — support contract and evidence levels.
- [Release readiness](docs/RELEASE.md) — local build versus public distribution gates.
- [References](docs/REFERENCES.md) — primary Apple, Swift, and GitHub documentation.
- [Changelog](CHANGELOG.md) — development history and release notes.
- [Contributing](CONTRIBUTING.md) — development workflow and PR evidence.
- [Security policy](SECURITY.md) — responsible vulnerability reporting.
- [Support](SUPPORT.md) — where to ask for help and what diagnostics to include.
- [License](LICENSE) — MIT License.

## Contributing

Bug reports, implementation changes, and documentation improvements are welcome when they preserve the realtime and safety boundaries. Start with [CONTRIBUTING.md](CONTRIBUTING.md), and use the repository issue forms when opening a bug or feature request.

## License

MacMixer is distributed under the [MIT License](LICENSE).
