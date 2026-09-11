# Nex

One menu bar icon doing the job of a dozen paid Mac apps. Runs entirely on your Mac — no account, no telemetry, no subscription.

## Build

```sh
./build.sh                  # build the bundle
./build/Nex --selftest      # health check → SELFTEST OK
./build.sh --install        # install to /Applications and launch
```

Needs macOS 14+, Apple Silicon, Xcode Command Line Tools. Plain `swiftc`, no Xcode project, no dependencies.

Run `./Tools/setup-signing.sh` once before developing — it makes a local self-signed identity so Accessibility and Screen Recording grants survive rebuilds.

## What it does

Per-app volume mixer, system monitor (CPU/GPU/RAM/disk/network/power), app switcher with live previews, window snapping, Dock previews, clipboard history, text snippets, file shelf, app uninstaller, and more. Install only the features you want from Settings → Features; uninstalled ones stop loading entirely.
