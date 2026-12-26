# Security policy

## Supported releases

Report security vulnerabilities in the current stable releases of Ultimate Lemmings and Ultimate Lemmix. The products share engine source but have independent release schedules. See the [release page](https://github.com/ErikVeland/Lemmings/releases/latest) for the current direct Mac release and the [project README](README.md) for the App Store products.

If a vulnerability also affects an older release, include the oldest affected version you can establish. Archived builds are supplied for historical purposes and do not receive routine security patches.

## Report a vulnerability privately

Use [GitHub private vulnerability reporting](https://github.com/ErikVeland/Lemmings/security/advisories/new). Do not post exploit details, private data, or an unpatched vulnerability as a public issue.

Include, where possible:

- the product, affected version or commit, platform and operating system;
- the affected component and steps to reproduce the issue using test data;
- the impact, including any required access or user interaction;
- any proposed mitigation or relevant diagnostic details, with personal data and credentials removed.

Please test only on systems and data you are authorised to use. Avoid accessing other players' data, disrupting services or distributing working exploits. If private reporting is unavailable, open an issue asking for a private contact method without including vulnerability details.

Maintainers will review reports, coordinate a fix where possible, and discuss publication with the reporter. Response and remediation times depend on severity and available resources; this project does not offer a paid bug bounty.

## Verify downloads

Download the direct macOS app from the official GitHub Releases page and Ultimate Lemmix from its official App Store listing. Check the macOS code signature and Gatekeeper assessment before running an unfamiliar download. Direct stable releases are signed and notarised. Do not disable Gatekeeper to run an untrusted package or run scripts copied from an unverified source.

See [GitHub's commit signature verification documentation](https://docs.github.com/en/authentication/managing-commit-signature-verification/about-commit-signature-verification) for source verification. New maintainer commits and tags should use verified signing where available; older commits and existing release tags are retained without rewriting published history.
