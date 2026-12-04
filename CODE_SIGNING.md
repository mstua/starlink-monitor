# Code signing policy

Free code signing provided by [SignPath.io](https://about.signpath.io), certificate by [SignPath Foundation](https://signpath.org)

## What is signed

Only Windows binaries built from the source code in this repository are signed:

- `Starlink Monitor.exe` — the application executable;
- `Starlink-Monitor-Windows-Setup.exe` — the installer.

All signed binaries are built automatically by
[GitHub Actions](.github/workflows/build.yml) on GitHub-hosted runners from the public source code of
this repository. Third-party (upstream) libraries bundled with the application are not signed with this
certificate.

## Team roles

| Role | Members |
| --- | --- |
| Committers and reviewers | [@mstua](https://github.com/mstua) |
| Approvers | [@mstua](https://github.com/mstua) |

Every change from people outside the team (pull requests) is reviewed by a team member before merging.
Every signing request is approved manually by an approver.

## Privacy policy

This program will not transfer any information to other networked systems unless specifically
requested by the user or the person installing or operating it.

Starlink Monitor only connects to the Starlink dish on the user's own local network
(`192.168.100.1`) to read its status, and only writes an event log to the user's own computer.
It does not collect, send or share any data with the authors or any third party.

## Disclaimer

Starlink Monitor is an independent open-source project. It is not affiliated with, endorsed by or
sponsored by SpaceX or Starlink. "Starlink" is a trademark of Space Exploration Technologies Corp.
