# Contributing to MacMixer

Thanks for taking the time to improve MacMixer. Contributions must preserve two boundaries: realtime audio work must remain safe, and live-system behavior must not be presented as proven by fake-backend tests.

## Before opening a change

1. Read [Architecture](docs/ARCHITECTURE.md) and [Privacy and data handling](docs/PRIVACY.md).
2. Search existing issues and pull requests.
3. For a bug, reproduce it with the smallest safe setup and record the output device, macOS version, permission state, and exact steps.
4. Never include audio recordings, Chrome profile copies, cookies, tokens, or unredacted personal paths in an issue or pull request.

## Development workflow

From the repository root:

```bash
swift test -Xswiftc -warnings-as-errors
swift build -c debug
swift build -c release
```

For app-bundle changes:

```bash
./Scripts/build-app.sh
codesign --verify --deep --strict build/MacMixer.app
```

Use a short-lived branch and a focused pull request. Keep unrelated changes out of the branch. Add or update deterministic tests with behavior changes, and update the relevant documentation when a command, permission, limitation, or release step changes.

## Realtime audio rules

Code running in the audio callback must not allocate, log, call actors, touch the filesystem, or acquire a heavyweight lock. Transfer UI parameters through the existing atomic boundary or an equivalent lock-free mechanism. Any new supported audio format needs explicit tests and a safe failure path for unsupported layouts.

Do not add a CI test that mutes, reroutes, records, or otherwise changes a real user's audio. Live Core Audio tests belong in the manual acceptance checklist and must be opt-in.

## Pull request checklist

- [ ] The change has a focused scope and no user-specific absolute paths.
- [ ] `swift test -Xswiftc -warnings-as-errors` passes.
- [ ] `swift build -c release` passes when applicable.
- [ ] New logic has deterministic tests or an explicit reason why it cannot.
- [ ] Realtime-thread constraints were reviewed for audio-path changes.
- [ ] Privacy, permission, failure, and restore behavior were considered.
- [ ] README/docs/manual acceptance steps were updated when needed.
- [ ] Live validation results are labeled as manual and include the tested device.
- [ ] No credentials, browser state, generated build output, or personal machine paths are included.
