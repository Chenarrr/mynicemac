# Nex

One menu bar icon doing the job of a dozen paid Mac apps. Runs entirely on your Mac — no account, no telemetry, no subscription.

## Build

```sh
./build.sh                  # build the bundle
./build.sh --test           # run every test
./build.sh --install        # install to /Applications and launch
```

Needs macOS 14+, Apple Silicon, Xcode Command Line Tools. Plain `swiftc`, no Xcode project, no dependencies. Nexpad (the app grid) is Nexpad, vendored under `Vendor/Nexpad`; full Xcode builds it. Without Xcode the app builds without the grid.

Run `./Tools/setup-signing.sh` once before developing — it makes a local self-signed identity so Accessibility and Screen Recording grants survive rebuilds.

`./build/Nex --selftest` prints `SELFTEST OK` for a quick health check.

## What it does

63 features, each installable on its own from **Settings → Features**. Uninstalled ones stop loading entirely, so the app costs only what you turn on.

| | |
|---|---|
| **Look** | Your accent colour everywhere, your choice of menu bar icon, light/dark |
| **Desktop** | Nexwall living wallpapers, Nexfold lid fold (the screen hinges over the desktop as you close the lid, on Macs with a hinge sensor), Nexpad app grid (Nexpad, bundled), window layouts (halves to sixths, fourths, edges, size cycling on a repeated shortcut, an ignore list, todo mode, your own saved layouts, a menu bar menu), Dock previews, app switcher with live previews |
| **Display** | Per-display brightness over DDC, extra dimming, resolution switching, colour adjustments, mirroring, main display, rotation where the display offers it, colour profiles, automatic brightness, every reported mode, forced HiDPI, virtual displays, a live window of any display (PiP) |
| **Input** | Scroll inversion, smooth scrolling, mouse buttons, key repeat, focus follows mouse, key remapping on a picture of each keyboard |
| **Clipboard** | History with previews, pinned entries, notes typed by hand, text snippets, file shelf |
| **System** | CPU/GPU/RAM/disk/network/power monitors, fan control, per-app volume mixer |
| **Tools** | App uninstaller, Homebrew, screenshots, screen recorder, scratchpad, command bar, Claude usage, Bitwarden/Vaultwarden passwords with fill-in |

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
