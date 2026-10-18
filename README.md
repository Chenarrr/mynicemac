<div align="center">

<img src="docs/images/logo.png" width="112" alt="Nex logo">

# Nex

**One menu bar app doing the job of a dozen paid Mac utilities.**
Notch, app switching, battery care, clipboard, monitors, windows, displays and more, all running on your Mac.

![macOS 14+](https://img.shields.io/badge/macOS-14%2B-black?logo=apple)
![Apple Silicon](https://img.shields.io/badge/Apple%20Silicon-native-black)
![Swift](https://img.shields.io/badge/Swift-AppKit%20%2B%20SwiftUI-F05138?logo=swift&logoColor=white)
![Dependencies](https://img.shields.io/badge/dependencies-none-success)
![Privacy](https://img.shields.io/badge/telemetry-none-success)

<img src="docs/images/notch.png" width="760" alt="The Nex notch, open on the focus timer">

</div>

## Why Nex

- **Install only what you use.** 68 features, each its own install from Settings → Features. A feature you don't install never loads.
- **Private by design.** No account, no telemetry, no subscription. Nothing leaves your Mac unless a feature needs it, like weather.
- **Fast and light.** Plain Swift and AppKit, no dependencies, no Electron. Each feature's cost is shown in Settings (*Nothing at rest*, *Listens to the mouse*).
- **Yours to change.** Accent colour, app icon, corners, density, glass, animation speed and a settings page for every feature.

## Install

Get the notarized DMG from [Releases](../../releases) and drag Nex to Applications. With Homebrew, once the tap is published:

```sh
brew install --cask Chenarrr/nex/nex
```

## Highlights

<table>
<tr>
<td width="50%" valign="top">

### Edge Rail
Rings on the side of the screen: Claude and Codex limits, CPU, GPU, memory, battery, disk, network, temperature, fan, volume, Keep Awake, music and the focus timer. Hover a ring for details; click it to open or toggle what it stands for. You pick each ring, its order and its colour.

</td>
<td width="50%" align="center"><img src="docs/images/edge-rail.png" width="260" alt="Edge Rail"></td>
</tr>
<tr>
<td align="center"><img src="docs/images/quick-switch.png" width="260" alt="Quick Switch"></td>
<td valign="top">

### Quick Switch
Middle mouse button or a tap of right ⌥, then a letter: the app is in front. It matches first letters, initials and letters in order, learns your habits and opens apps that aren't running. Wheel, list, row or fan layout.

</td>
</tr>
<tr>
<td valign="top">

### Menu bar panel
Keep Awake, displays, mixer, system, network, disk, power, fans, tools, quick toggles, Claude usage and wallpapers in one panel. Every section can be hidden or reordered.

</td>
<td align="center"><img src="docs/images/panel.png" width="260" alt="Menu bar panel"></td>
</tr>
</table>

## All features

| Area | What you get |
|---|---|
| **Notch** | Music with synced lyrics, calendar, Reminders, weather, notes, favourite apps, Screen Time, Bluetooth, a file shelf with AirDrop and zip, clipboard, translation, a focus timer, Claude, and a developer view (Xcode builds, Codex, Docker, pull requests). Live activities next to the camera. Size, shape, trigger and every card can be changed |
| **Battery Care** | Charge limit with a sailing range, discharge while plugged in, top up, heat protection, calibration, MagSafe light, Shortcuts actions |
| **Clipboard** | History with previews, pins, type chips, text from screenshots, `@type` / `@app` / `#category` search, ⌃⌘1–9 quick paste, Apple Intelligence rewrite, snippets |
| **Windows** | Layouts from halves to sixths, edge snapping, saved layouts, Dock previews, an app switcher with live previews, quit on close |
| **Displays** | DDC brightness per display, extra dimming, resolutions, HiDPI, virtual displays, rotation, colour profiles, Night Shift and True Tone toggles |
| **Input** | Key remapping on a picture of your keyboard, smooth scrolling, scroll inversion, mouse buttons, focus follows mouse, debounce |
| **Sound** | Per-app volume mixer, output switching, several outputs at once, mic mute, mechanical typing sounds (12 switch types or your own) |
| **System** | CPU, GPU, memory, disk, network and power monitors in the menu bar, fan control, alerts |
| **Tools** | Uninstaller, Homebrew, screenshots, screen recorder, scratchpad, command bar, colour picker, Circle to Search, passwords from Bitwarden, Vaultwarden or 1Password |
| **Desktop** | Nexwall video wallpapers, Nexfold lid fold animation, Nexpad app grid |
| **Automation** | Shortcuts, Spotlight and Siri actions, a Focus filter, *Clean URL* service, settings backup to iCloud Drive |

<div align="center"><img src="docs/images/settings.png" width="760" alt="Nex settings, Features page"></div>

## Build from source

Needs macOS 14+, Apple Silicon and the Xcode Command Line Tools. No Xcode project, no packages to fetch.

```sh
./Tools/setup-signing.sh    # once: a local signing identity so permission grants survive rebuilds
./build.sh                  # build
./build.sh --test           # run the test suites
./build.sh --install        # install to /Applications and launch
```

`./build/Nex --selftest` prints `SELFTEST OK` as a quick health check. Full Xcode also builds Nexpad (`Sources/Nexpad`); without it the app builds without the grid.

## Project layout

```
Sources/Nex/App        lifecycle, menu bar, feature runtime
Sources/Nex/Core       feature catalog, defaults, localisation
Sources/Nex/Services   one folder per feature
Sources/Nex/UI         panel, notch, settings and feature views
Tests/                 app suite and the wallpaper engine suite
Tools/                 icon generator, signing, release scripts
```

Read more in [docs/](docs/): [architecture](docs/ARCHITECTURE.md), [permissions](docs/PERMISSIONS.md), [privacy](docs/PRIVACY.md), [troubleshooting](docs/TROUBLESHOOTING.md), [roadmap](docs/ROADMAP.md).

## Contributing

Issues and pull requests are welcome.

1. Run `./build.sh --test` before you open a PR. It must pass.
2. Keep each feature in its own folder under `Sources/Nex/Services`, and register it in `Core/FeatureCatalog.swift`.
3. A feature must cost nothing when it is not installed.

## Releasing

```sh
./build.sh && Tools/release.sh 0.23.6    # notarized, stapled DMG with a SHA-256
```

Pushing a `v*` tag does the same in CI ([release.yml](.github/workflows/release.yml)).

## Linux

The same keyboard setup on Ubuntu: `sh linux/install.sh` ([linux/README.md](linux/README.md)).
