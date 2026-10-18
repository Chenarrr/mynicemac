# Nex

One menu bar icon doing the job of a dozen paid Mac apps. Runs entirely on your Mac — no account, no telemetry, no subscription.

## Install

Download the notarized DMG from the Releases page and drag Nex to Applications, or:

```sh
brew install --cask Chenarrr/nex/nex     # once the tap is published (Tools/homebrew/nex.rb)
```

## Build

```sh
./build.sh                  # build the bundle
./build.sh --test           # run every test
./build.sh --install        # install to /Applications and launch
```

Needs macOS 14+, Apple Silicon, Xcode Command Line Tools. Plain `swiftc`, no Xcode project, no dependencies. Nexpad (the app grid) lives in `Sources/Nexpad`; full Xcode builds it. Without Xcode the app builds without the grid.

Run `./Tools/setup-signing.sh` once before developing — it makes a local self-signed identity so Accessibility and Screen Recording grants survive rebuilds.

`./build/Nex --selftest` prints `SELFTEST OK` for a quick health check.

## What it does

67 features, each installable on its own from **Settings → Features**. Uninstalled ones stop loading entirely, so the app costs only what you turn on.

| | |
|---|---|
| **Notch** | Hover the notch: music with progress and synced lyrics, calendar week, Reminders to-dos, weather, notes, favourite apps, Screen Time, Bluetooth quick connect, shelf with drop actions (AirDrop, zip, to PNG, trash), clipboard cards you can drag out, translation, a focus timer, Claude, and a developer view (Xcode builds, Codex limits, Docker, pull requests). Live activities beside the camera: music, timer, volume and brightness, Xcode build result, eye breaks. On every display, glass or solid, module order |
| **Quick Switch** | Middle mouse button, a tap of right ⌘ or a double tap of a modifier, then a letter: first letter, initials, letters in order; tap again to cycle. Learns your habits, opens apps and web apps that are not running, list, row or fan layout, your own letters |
| **Battery Care** | Charge limit with sailing range, discharge while plugged in, top up once, heat protection, calibration cycle, MagSafe light, stop charging while asleep, menu bar item, Shortcuts actions, health and cycles. One password prompt to set up |
| **Typing Sounds** | Mechanical keyboard sounds, twelve synthesized switch types or a folder of your own recordings, a voice per key group, release and modifier sounds |
| **Edge Rail** | Rings on the side of the screen: Claude, Codex, CPU, GPU, memory, battery, disk, network, temperature, fan, volume, Keep Awake, music, focus timer, plus panel shortcuts. Hover for details, click to open or toggle. Each ring on/off, ordered, own colour; side, screen, height, size, thickness. Same rings as a notch Home card |
| **Look** | Window style Glow, Black or Glass; Liquid Glass on macOS 26, your accent colour everywhere, corners, density, glass strength and animation speed, light/dark |
| **Desktop** | Nexwall living wallpapers, Nexfold lid fold (the screen hinges over the desktop as you close the lid, on Macs with a hinge sensor), Nexpad app grid, window layouts (halves to sixths, fourths, edges, size cycling on a repeated shortcut, an ignore list, todo mode, your own saved layouts, a menu bar menu), Dock previews, app switcher with live previews |
| **Display** | Per-display brightness over DDC, extra dimming, resolution switching, colour adjustments, mirroring, main display, rotation where the display offers it, colour profiles, automatic brightness, every reported mode, forced HiDPI, virtual displays, a live window of any display (PiP) |
| **Input** | Scroll inversion, smooth scrolling, mouse buttons, key repeat, focus follows mouse, key remapping on a picture of each keyboard: per-keyboard Shift / Alt Gr symbols, text, shortcuts, app launch, UK ISO preset, keyd export for Linux |
| **Clipboard** | History with previews, pinned entries, notes typed by hand, type chips (text, links, email, colors, code, images, files), source app, text read out of screenshots, `@type`, `@app` and `#category` search, categories, card grid, ⌃⌘1–9 and ⌃⌘↓ sequential paste, system screenshots in the history, Apple Intelligence rewrite, text snippets, file shelf |
| **System** | CPU/GPU/RAM/disk/network/power monitors, fan control, per-app volume mixer |
| **Tools** | App uninstaller, Homebrew, screenshots, screen recorder, scratchpad, command bar, Claude usage with a notification when Claude Code finishes or needs you, passwords from Bitwarden, your own Vaultwarden or 1Password (Apple Passwords opens on the shortcut) |

## Menu bar

Click an icon for its panel, right-click for its Settings, Hide and Quit.

## Automation

Nex shows up in Shortcuts, Spotlight and Siri: Keep Mac Awake, Let Mac Sleep, Arrange Front Window, Next Wallpaper and more. Add the **Nex** filter to a Focus to keep the Mac awake while it is on. Select a link anywhere → Services → *Clean URL with Nex*. Settings → Advanced can save your setup to iCloud Drive and restore it on another Mac.

## Releasing

```sh
./build.sh && Tools/release.sh 0.23.6    # DMG, notarized + stapled, with a SHA-256
```

Pushing a `v*` tag does the same in CI (`.github/workflows/release.yml`; secrets are listed in the file).

## Layout

```
Sources/Nex/App          lifecycle, menu bar, feature runtime
Sources/Nex/Core         catalog, defaults, localisation
Sources/Nex/Services     one directory per feature
Sources/Nex/UI           panel, settings, per-feature views
Tests/MetricsTests.swift the app suite (~11k checks)
Tests/NexwallCore        the wallpaper engine suite (swift-testing)
Tools/                   icon and brand generators, smoke scripts
```

More in [docs/](docs/): [architecture](docs/ARCHITECTURE.md), [Nexwall](docs/NEXWALL.md), [permissions](docs/PERMISSIONS.md), [privacy](docs/PRIVACY.md), [troubleshooting](docs/TROUBLESHOOTING.md).

## Linux

Same keyboard setup on Ubuntu: `sh linux/install.sh` (see [linux/README.md](linux/README.md)).
