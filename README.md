<p align="center">
  <img src="docs/banner.png" alt="PulseBar: your Mac's vital signs, live in the menu bar" width="100%">
</p>

<p align="center">
  A free, local-only system monitor for the macOS menu bar.<br>
  CPU, memory and temperature at a glance, a live dashboard one click away, and 14 Mac tools built in.
</p>

<p align="center">
  <a href="https://github.com/Hevarh1/PulseBar/releases/latest/download/PulseBar.app.zip"><b>⬇&nbsp; Download PulseBar</b></a>
  &nbsp;·&nbsp;
  <a href="https://github.com/Hevarh1/PulseBar/releases">All releases</a>
</p>

<p align="center">
  <a href="https://github.com/Hevarh1/PulseBar/releases/latest"><img src="https://img.shields.io/github/v/release/Hevarh1/PulseBar?label=release&color=0a84ff" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-0a84ff" alt="macOS 14+">
  <img src="https://img.shields.io/badge/Apple%20Silicon-native-555" alt="Apple Silicon">
  <img src="https://img.shields.io/badge/notarized-by%20Apple-2ea44f" alt="Notarized by Apple">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-2ea44f" alt="MIT license"></a>
</p>

<p align="center">
  <img src="docs/demo.gif" alt="PulseBar opening its dashboard from the menu bar, and over Xcode with Control-Command-P" width="720">
</p>

## Why PulseBar

- **See it at a glance.** Temperature, memory and CPU sit in your menu bar and update live.
- **Open it from anywhere.** Click a reading, or press **⌃⌘P** in any app, to drop down the full dashboard.
- **Do the small jobs in one click.** Keep the Mac awake, lock it, hide the Dock, wipe the screen, and more.
- **Keep your data.** No accounts and no tracking. Your stats never leave your Mac.

## What's inside

<table>
<tr>
<td valign="top">

**In the menu bar**
Temperature, memory and CPU by default. Network rate, battery level and uptime are one switch away in Settings.

**The dashboard**
Live graphs for CPU (user and system), memory, network and GPU, plus storage, fan speed and battery. MacBook Pros and other Macs with fans get a Fan tile showing each fan's RPM and how hard it's working; fanless Macs like the MacBook Air don't show it. On a MacBook, the Battery tile shows time left or time to full, how many watts the Mac is drawing, battery health, cycle count and battery temperature. Hover over it for full-charge capacity against design capacity. Every section can be shown or hidden.

**What's using it**
Click the CPU, Memory or Storage tile to see which apps use the most CPU, memory or disk. An app's helper processes are counted with it, so a browser is one row instead of thirty. Click the row to see each of them. Point at an app and click **Quit** to close it; it can still ask you to save your work.

**Honest numbers**
Memory is counted the way Activity Monitor counts it. Battery health is the same Maximum Capacity that System Settings shows, and the time left is macOS's own estimate. Temperature and fan speed come straight from the Mac's System Management Controller (AppleSMC), not a rough thermal state. GPU use comes from the GPU driver's own statistics.

**Native design**
On macOS 26 the dashboard's Liquid Glass tiles float over the desktop like Control Center. macOS 14 and 15 get a frosted panel.

**Safe updates**
Settings can check GitHub Releases and install a new version for you. Before it replaces the app, PulseBar checks that the download is signed with PulseBar's Developer ID.

</td>
<td valign="top" width="340">
<img src="docs/dashboard.png" alt="The PulseBar dashboard: CPU, memory, network, GPU, storage and fan tiles above a grid of 14 utility buttons" width="320">
</td>
</tr>
</table>

### 14 one-click tools

| Tool | What it does |
|------|--------------|
| **Meeting Mode** | Hides desktop icons and keeps the Mac awake for an hour |
| **Keep Awake** | Stops the Mac sleeping for 30 minutes, 1 hour, or until you turn it off |
| **Dark Mode** | Switches the system between light and dark |
| **Lock Screen** | Locks the Mac right away |
| **Hide Dock** | Turns Dock auto-hide on or off |
| **Hide Desktop** | Hides or shows the icons on your desktop |
| **Screen Saver** | Starts the screen saver |
| **Screenshots** | Opens your screenshots folder |
| **Clean Screen** | Turns every display black so smudges are easy to see and wipe. Hold **Esc** for 2 seconds to exit |
| **Clean Keyboard** | Blocks key presses so you can wipe the keyboard. Hold **Esc** for 2 seconds to exit |
| **Copy IP** | Copies your local IP address |
| **Clear Clipboard** | Empties the clipboard |
| **Eject Volumes** | Ejects all external drives, after asking first |
| **Empty Trash** | Empties the Trash |

### Light on your Mac

A system monitor shouldn't be what slows your Mac down. This is what PulseBar itself uses:

| | In the menu bar | Dashboard open |
|---|---|---|
| **CPU** (share of one core) | About 1–2% | About 1–2% |
| **Memory** | About 20–45 MB | About 100 MB |

It's a 2 MB download and takes up under 5 MB on disk. Monitoring pauses while your displays are asleep. The list of apps uses more, about 4–6% of one core, but only while you have it open.

<sub>Measured on an M4 MacBook Air with the default settings (readings update every second). One core is a tenth of that Mac's CPU, and Activity Monitor's % CPU column counts the same way. Your numbers will vary with your Mac and settings. A longer refresh interval in Settings lowers CPU use.</sub>

## Install

1. Download **[PulseBar.app.zip](https://github.com/Hevarh1/PulseBar/releases/latest/download/PulseBar.app.zip)**.
2. Unzip it and move `PulseBar.app` into **Applications**.
3. Open it. PulseBar is signed and notarized by Apple, so macOS only asks you to confirm once that you want to open an app from the internet.

Look for **TEM · MEM · CPU** in your menu bar.

**Requirements:** macOS 14 (Sonoma) or later. The download is built for Apple Silicon. On an Intel Mac, build it from source (below), and rebuild it to update.

### Permissions

PulseBar only asks for these when you first use the tool that needs them.

| Tool | Permission |
|------|------------|
| Clean Keyboard | **System Settings → Privacy & Security → Accessibility** (turn on PulseBar) |
| Dark Mode, Empty Trash, Lock Screen fallback | **Automation**, prompted on first use |

## Using PulseBar

- **Open the dashboard:** click TEM, MEM or CPU in the menu bar, or press **⌃⌘P** (Control-Command-P) in any app. Press it again to close.
- **Settings** (gear at the bottom of the dashboard): choose which readings appear in the menu bar and dashboard, the refresh intervals, °C or °F, Launch at Login, the ⌃⌘P shortcut, and automatic update checks.
- **Quit** from the button at the bottom of the dashboard.

## Privacy

- Metrics and preferences stay on your Mac.
- No accounts, tracking or crash reporters.
- PulseBar makes two kinds of network request, and you can turn either off in Settings:
  - **Update check:** asks GitHub Releases whether a newer version exists.
  - **Anonymous usage count:** once when first run and then at most once a day, PulseBar sends `hevar.net/pulsebar/ping` four values: whether it's a first run or a daily check-in, the app version, the macOS major version (for example `15`) and the chip type (`arm64` or `x86_64`). It sends no ID, so days can't be linked to one Mac. Like any web request, it passes through Cloudflare and reaches hevar.net with your IP address, but the counter stores only per-day totals and never saves the IP with them. Turn it off with **Settings → Share Anonymous Usage Counts**.
- Accessibility and Automation are only used for the tools you trigger.

## Build from source

You need Xcode or the Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/Hevarh1/PulseBar.git
cd PulseBar
./scripts/package-app.sh    # builds dist/PulseBar.app
open dist/PulseBar.app
```

Or run it straight from the package:

```bash
swift run PulseBar
```

> With `swift run`, macOS gives Accessibility to **Terminal** instead of PulseBar, so use the packaged app for Clean Keyboard and Launch at Login.

### Development

```bash
swift build                 # debug build
swift test                  # unit tests
./scripts/package-app.sh    # release .app in dist/
```

```
PulseBar/
  App/          app delegate, menu bar item, dashboard panel
  Monitoring/   CPU, memory, temperature, disk, network, GPU, battery readers
  Models/       settings and metric types
  Views/        SwiftUI dashboard and settings
  Controls/     Dock, desktop, clean modes and the other tools
  Utilities/    formatting, global shortcut, updater, usage counts
  Resources/    app icon
PulseBarTests/  unit tests
```

Optional local Xcode project (ignored by git):

```bash
python3 scripts/generate_xcodeproj.py   # writes PulseBar.xcodeproj
```

### Releasing (maintainers)

To release, run `./scripts/release.sh 1.5.2` on an up-to-date, clean `main`. The script checks that the version is newer than the last release and that the tests pass, then pushes the `v1.5.2` tag and waits for the release to publish.

Pushing a `v*` tag runs [release.yml](.github/workflows/release.yml), which:

1. Sets the app version from the tag.
2. Builds, signs with Developer ID, notarizes and staples `PulseBar.app.zip`. This needs the `DEVELOPER_ID_P12_BASE64`, `DEVELOPER_ID_P12_PASSWORD`, `NOTARY_APPLE_ID`, `NOTARY_PASSWORD` and `NOTARY_TEAM_ID` repository secrets, and the workflow refuses to publish an unsigned build.
3. Publishes a GitHub Release with notes generated from the commits since the previous tag. Each commit subject becomes a line under "What's New" in the app's update window, so write subjects for users.

Installed copies pick the release up through **Settings → Updates**. Pull requests and pushes to `main` run [ci.yml](.github/workflows/ci.yml) (`swift build` and `swift test`) and never publish a release.

## Feedback

Found a bug or want a tool added? [Open an issue](https://github.com/Hevarh1/PulseBar/issues). Pull requests are welcome.

## License

[MIT](LICENSE). Free to use, modify and share.
