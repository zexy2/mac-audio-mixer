# References

The repository structure and claims below are based on the following primary documentation. These links are intentionally kept close to the code-facing docs so that future changes can be checked against the same sources.

## Apple platform references

- [Capturing system audio with Core Audio taps](https://developer.apple.com/documentation/coreaudio/capturing-system-audio-with-core-audio-taps) — process taps, aggregate-device routing, and the `NSAudioCaptureUsageDescription` permission boundary.
- [AudioHardwareCreateProcessTap](https://developer.apple.com/documentation/coreaudio/audiohardwarecreateprocesstap%28_%3A_%3A%29) — process-tap creation API.
- [Notarizing macOS software before distribution](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution) — Developer ID signing, Hardened Runtime, notarization, and Gatekeeper expectations.
- [Packaging Mac software for distribution](https://developer.apple.com/documentation/xcode/packaging-mac-software-for-distribution) — packaging, stapling, and testing the exact distributable artifact.
- [Hardened Runtime](https://developer.apple.com/documentation/security/hardened-runtime) — runtime protection and minimal-exception guidance.

## Swift and GitHub references

- [Swift PackageDescription](https://docs.swift.org/package-manager/PackageDescription/PackageDescription.html) — package manifest, tools version, products, targets, dependencies, and deployment platforms.
- [GitHub repository README guidance](https://docs.github.com/en/repositories/creating-and-managing-repositories/customizing-your-repository/about-readmes) — README purpose, relative links, and keeping the README focused.
- [GitHub repository best practices](https://docs.github.com/en/repositories/creating-and-managing-repositories/best-practices-for-repositories) — README, license, security features, and repository hygiene.
- [GitHub community profiles](https://docs.github.com/en/communities/setting-up-your-project-for-healthy-contributions/about-community-profiles-for-public-repositories?apiVersion=2022-11-28) — README, license, contributing, code of conduct, security policy, and templates.
- [GitHub issue and pull-request templates](https://docs.github.com/en/communities/using-templates-to-encourage-useful-issues-and-pull-requests/about-issue-and-pull-request-templates) — structured contributor input.
- [GitHub citation files](https://docs.github.com/en/repositories/managing-your-repositorys-settings-and-features/customizing-your-repository/about-citation-files?apiVersion=2022-11-28) — `CITATION.cff` support.
