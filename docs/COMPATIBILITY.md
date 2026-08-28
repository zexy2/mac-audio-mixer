# Compatibility and validation

## Support contract

MacMixer's declared baseline is macOS 14.2 or newer. The project does not claim that every Mac, output device, application, or macOS point release behaves identically.

The current code is designed to reduce machine-specific assumptions:

- runtime paths use the current user's home directory;
- the app bundle resolves the installed Chrome application instead of assuming `/Applications`;
- the build script asks SwiftPM for its actual release binary directory instead of assuming an architecture-specific `.build` path;
- the audio path reads the current default output and its runtime format;
- 32-bit Float stereo is handled in both interleaved and non-interleaved layouts;
- unsupported formats and graph failures stop safely instead of emitting unverified audio;
- `MacMixerProbe --diagnose` reports machine facts without starting the graph.

## Evidence levels

| Evidence | What it proves | What it does not prove |
| --- | --- | --- |
| Unit tests | Deterministic math, grouping, persistence, format rules, and fake graph lifecycle | Real TCC permission, devices, app behavior, or perceived loudness |
| CI build | The source compiles on the configured GitHub macOS runner | The runner's audio hardware and live permission behavior |
| One-Mac live PASS | The tested app/output/OS combination works in the recorded scenario | Other architectures, devices, OS builds, or app versions |
| Second-Mac live PASS | A second environment works in the recorded scenario | All possible Mac configurations |

## Current validation position

- The development machine has a user-reported PASS for the Chrome plus WhatsApp call scenario.
- Automated tests and builds pass on the development machine.
- Cross-Mac, Intel, Bluetooth, HDMI, and every macOS point-release combination remain unverified unless recorded in [MANUAL-TEST.md](../MANUAL-TEST.md).

This wording is intentional. A project should publish tested environments and known limits, not convert one successful machine into a universal compatibility guarantee.

## Reproducing a machine-specific report

On the affected Mac, run:

```bash
swift run -c release MacMixerProbe --diagnose
swift run -c release MacMixerProbe --debug
```

Then run the relevant sections of [MANUAL-TEST.md](../MANUAL-TEST.md), record the output device and macOS version, and redact usernames, local paths, device identifiers, browser state, and private call information before sharing the result.
