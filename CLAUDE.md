# PulseBar

macOS menu bar system monitor (Swift Package, SwiftUI + AppKit, macOS 14+).

- Build: `swift build`. Test: `swift test`. Package a release .app: `./scripts/package-app.sh`.
- The SourceKit "Cannot find X in scope" errors in the editor are a stale index; trust `swift build`.

## Releasing

After a change is pushed or merged to `main`, release it with the `release` skill (`.claude/skills/release/SKILL.md`). Always ask the user for the version number first; never choose it yourself. The skill runs `./scripts/release.sh <version>`, which tags `v<version>` and waits for `.github/workflows/release.yml` to publish.

Commit subjects become the "What's New" list in the app's update window, so write them for users. Don't add Claude `Co-Authored-By` trailers to commits.

## Usage counts

`UsageReporter` sends anonymous pings to `https://hevar.net/pulsebar/ping`. That endpoint and the stats page live in the separate HevarNet Laravel repo (`PulseBarPingController`, `/backend/analytics/pulsebar`). If you change the ping format, change both, and keep the README's Privacy section accurate.
