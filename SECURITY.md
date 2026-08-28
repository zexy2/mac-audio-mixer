# Security policy

## Supported versions

| Version | Security fixes |
| --- | --- |
| `0.1.x` | Best effort during active development |

Older or locally modified builds are not supported.

## Reporting a vulnerability

Please do not open a public issue for a suspected vulnerability. Use GitHub's private vulnerability reporting or a private contact channel for the repository owner when available. Include:

- the affected version or commit;
- macOS version and architecture;
- a minimal reproduction that does not contain private audio or browser data;
- impact and any required permissions;
- a suggested mitigation, if known.

If private vulnerability reporting is not enabled on the repository, contact the maintainer through the GitHub account associated with the project and wait for a private response. Do not publish the details until a fix or coordinated disclosure date has been agreed.

## Sensitive local data

The optional Chrome isolation flow copies browser profile data. Treat those copies as sensitive. Never attach them, cookies, tokens, or raw `Local State` content to an issue, pull request, or diagnostic archive.
