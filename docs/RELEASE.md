# Release readiness

## Current distribution status

MacMixer is currently an open-source development project. `Scripts/build-app.sh` produces a local `.app` and signs it ad hoc. That is useful for development on the build machine; it is not a public macOS release channel.

Do not describe the current `build/MacMixer.app` as notarized, trusted by Gatekeeper, or ready for general download.

## Local verification

Run from the repository root:

```bash
swift test -Xswiftc -warnings-as-errors
swift build -c release
./Scripts/build-app.sh
codesign --verify --deep --strict build/MacMixer.app
plutil -lint Resources/Info.plist
```

These checks prove compilation, deterministic test behavior, app-bundle construction, signature validity for the local ad-hoc signature, and plist syntax. They do not prove TCC permission, live device routing, audible volume changes, call isolation, or Force Quit restoration.

## Public direct-distribution gates

Before distributing a downloadable app outside the Mac App Store, the release owner must complete all of the following:

- choose a stable version and changelog entry;
- build the exact artifact that will be distributed;
- sign all distributed executables with a Developer ID certificate;
- enable the Hardened Runtime with only the exceptions actually required;
- package the app as a ZIP or DMG;
- submit the distribution artifact to Apple's notary service;
- staple the notarization ticket to the distributable artifact where supported;
- verify the final artifact with `codesign`, `spctl`, and `stapler` checks;
- test the packaged artifact on a clean or second Mac when possible;
- run the live acceptance checklist on supported output devices;
- publish a privacy note and known-limitations summary with the release.

The current project intentionally has no Developer ID identity, notarization credentials, or release automation committed to the repository. Credentials must remain outside source control and should be provided to CI through the platform's secret store if release automation is added later.

See [References](REFERENCES.md) for the Apple distribution documentation that defines these gates.

## Release acceptance record

Every release candidate should record:

```text
Version:
Commit:
macOS tested:
Architecture tested:
Automated tests:
Release build:
Code signature:
Notarization:
Staple:
Clean-machine launch:
System Audio Recording permission:
Chrome live test:
WhatsApp live test:
Output-device matrix:
Restore after normal stop:
Restore after Force Quit:
Known limitations:
```
