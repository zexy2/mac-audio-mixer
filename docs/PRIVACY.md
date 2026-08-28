# Privacy and data handling

MacMixer is designed as a local audio utility. This document describes the data it reads, keeps, and intentionally does not transmit.

## Data-flow inventory

| Data | Why it is used | Where it lives | Sent over network? |
| --- | --- | --- | --- |
| Process metadata | Find active audio applications and group helpers | Memory only during discovery/engine runtime | No |
| PCM audio buffers | Apply per-app gain and route audio to the selected output | Memory only in the Core Audio graph | No |
| App volume/mute profiles | Restore user preferences | Versioned `UserDefaults` payload | No |
| Output-device metadata | Rebuild the graph when the default output changes | Memory only | No |
| Chrome `Local State` and selected profile directories | Optional isolated-instance migration | Local MacMixer Chrome Instances directory | No |

MacMixer does not implement audio recording, microphone recording, screen capture, cloud sync, analytics, or a network service.

## Permission boundary

The live engine requires macOS System Audio Recording permission. The app declares `NSAudioCaptureUsageDescription` in [Resources/Info.plist](../Resources/Info.plist) and provides a button to open the relevant System Settings pane.

The permission allows the Core Audio tap path to access system/application output. It is not a request to record or upload the user's audio.

## Chrome migration warning

The optional Chrome isolation flow copies browser data to create separate OS-level Chrome instances. Browser profile data may include cookies, tokens, history, extensions, and other session state. The flow:

- is opt-in;
- is dry-run by default;
- refuses to run while Chrome is open;
- never overwrites an existing destination;
- leaves the original Chrome data directory untouched;
- does not send the copied data anywhere.

Use it only on a trusted personal Mac. Delete unused copies from:

```text
~/Library/Application Support/MacMixer/Chrome Instances
```

Review the destination before sharing a project archive or collecting diagnostics. Do not attach Chrome copies, cookies, or raw browser state to a public issue.

## Diagnostics and reports

The probe prints process identifiers and application metadata. Before sharing output, remove usernames, local paths, profile names, device names, and any other private environment details that are not necessary to reproduce the issue.
