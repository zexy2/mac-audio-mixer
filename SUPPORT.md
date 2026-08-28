# Support

## Before asking for help

Read the [README](README.md), [Architecture](docs/ARCHITECTURE.md), and [manual acceptance test](MANUAL-TEST.md). Confirm that the repository's automated checks pass before reporting a build problem.

## What to include

For a reproducible issue, include:

- macOS version and Mac architecture;
- MacMixer version or commit;
- output device and whether it is internal, Bluetooth, HDMI, or another route;
- whether System Audio Recording permission is enabled;
- application name and whether it is a Chrome built-in profile or isolated instance;
- exact steps and expected versus actual behavior;
- relevant redacted output from `MacMixerProbe` or the app status message;
- whether normal stop and restart restore the audio path.

Do not include audio recordings, Chrome profile directories, cookies, tokens, private call content, or unredacted usernames and local paths.

## Where to report

- Use the bug issue form for a reproducible defect.
- Use the feature request form for a scoped product proposal.
- Use a discussion or support request for usage questions when the repository enables those features.
- For suspected vulnerabilities, follow [SECURITY.md](SECURITY.md) instead of opening a public issue.
