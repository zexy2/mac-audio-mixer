## Summary

Describe the change and the user or maintainer problem it solves.

## Scope

- [ ] Source code
- [ ] Tests
- [ ] Documentation
- [ ] Packaging or CI

## Verification

```text
swift test -Xswiftc -warnings-as-errors:
swift build -c release:
./Scripts/build-app.sh (if applicable):
Live/manual checks and device:
```

## Safety and privacy

- [ ] No credentials, browser state, audio recordings, generated build output, or personal machine paths are included.
- [ ] Realtime callback constraints were reviewed for audio-path changes.
- [ ] Failure and restore behavior were considered.
- [ ] Any live-system result is explicitly labeled manual and is not presented as CI proof.

## Review checklist

- [ ] The change is focused and documented.
- [ ] Deterministic tests were added or updated where applicable.
- [ ] Known limitations and user-facing commands are accurate.
- [ ] The PR is ready for review without unrelated cleanup.
