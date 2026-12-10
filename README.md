<div align="center">

<img src="assets/logo.png" width="104" alt="Nex"> <img src="assets/logo-sprocket.png" width="104" alt="Sprocket"> <img src="assets/logo-bleep.png" width="104" alt="Bleep"> <img src="assets/logo-dot-matrix.png" width="104" alt="Dot Matrix">

# Nex

**Dozens of Mac utilities. One menu bar app.**

[![macOS 14+](https://img.shields.io/badge/macOS-14%2B-black?logo=apple)](#install)
![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)
![No dependencies](https://img.shields.io/badge/dependencies-none-black)
![No telemetry](https://img.shields.io/badge/telemetry-none-black)
[![License: GPL-3.0](https://img.shields.io/badge/license-GPL--3.0-blue)](LICENSE)

[Install](#install) · [Features](#features) · [Shortcuts](#shortcuts) · [Build](#build-from-source) · [FAQ](#faq) · [Contribute](#contributing)

<img src="assets/notch.gif" width="820" alt="The Nex notch">

</div>

## Why

- **One app instead of six.** Notch, menu bar stats, battery limit, clipboard, window snapping, typing sounds.
- **Install only what you use.** 70 features, each one on or off, each one yours to tune. Start Compact, with
  Essentials or with Everything; a feature you remove stops loading.
- **Yours alone.** No account, no telemetry, everything on device.
- **Your menu bar, arranged.** Settings › Layout › Menu bar shows every icon in your menu bar as it looks;
  click an icon to remove it, anything under Off to add it. Optional hiding arrow: click hides, − removes.
- **Settings in one place.** Layout decides what shows where; each page only how it behaves. Tools (Clipboard,
  Files, Screenshot…) come first.

## Features

<table>
<tr>
<td width="50%"><img src="assets/notch-claude-code.png" alt="Claude Code"><br><b>Claude Code</b>: every session live; allow or deny from the notch</td>
<td width="50%" align="center"><img src="assets/panel.png" height="300" alt="Menu bar panel"><br><b>Menu bar panel</b>: Claude usage, keep awake, system, controls</td>
</tr>
<tr>
<td align="center"><img src="assets/edge-rail.png" height="240" alt="Edge Rail"> <img src="assets/quick-switch.png" height="240" alt="Quick Switch"><br><b>Edge Rail</b>: live rings on the screen edge · <b>Quick Switch</b>: middle click, then a letter</td>
<td><img src="assets/battery-care.png" alt="Battery Care"><br><b>Battery Care</b>: charge limit, sailing, heat, history</td>
</tr>
<tr>
<td colspan="2" align="center"><img src="assets/dictation.png" width="480" alt="Dictation"><br><b>Dictation</b>: hold right ⌃, speak, let go</td>
</tr>
</table>

| And | |
|---|---|
| ✨ **Ask Claude** | ⌃⌥⌘/ opens the notch on Ask; answers stream in. Uses your own Claude API key, kept in the keychain (Settings › Notch) |
| 📋 **Clipboard** | history · OCR · pins · paste plain · a bar over any selected text · every link to the right browser |
| 🪟 **Windows** | Tiles: drag any window into place from the notch · snapping · swipe a title bar · Dock Peek · Quick Switch |
| 🖥 **Displays** | sharp text (HiDPI) on any monitor, no restart · resolution and refresh rate · sizes kept through reconnects · brightness, contrast, volume and input over DDC · darker than the monitor goes · hide the notch · keep the main display |
| 🖼 **Wallpaper** | living video and stills per display · lock screen video · rotation |
| ⌨️ **Input** | key remap · super key · click anything with the keyboard · smooth scroll · typing sounds from 13 real recorded switches |
| 🛠 **Tools** | screenshots · recorder · downloader · world clock · Sweep · App Remover · Homebrew · passwords · Command Bar (math, units, money: `100 usd to eur`) |
| 📈 **Vitals** | CPU · GPU · memory · network · disk · power · fans |

Home cards include Water (with an optional reminder), Moon phase and a Countdown (Settings › Notch). Currency rates
come once a day from [Exchange Rate API](https://www.exchangerate-api.com).

Each notch page opens at its own size, and Tray and Clipboard grow with what they hold. Right-click a tab, card or
ring in the notch, panel or rail to remove it; arrange the rest in Settings › Layout.

Tray's shortcut opens and closes it in the notch when that module is available. Dock previews load window lists
in the background, so an app that is slow to respond does not block pointer handling. Enabling the notch leaves
other apps running.

Macs with a camera cutout get a floating island instead of a notch, and on macOS 27 it steps aside for the system's own;
any screen can wear either look (Settings › Notch › Shape). Turn on "On every display" and each screen gets its notch.
Brightness keys change the screen you are on; volume and brightness show there too, external monitors included, lid closed
or not. Touchscreens get bigger controls, tap, drag and long press; OLED screens get care for what stays on screen.

## Your pet

A little robot friend in your notch. It watches your pointer, types along with you, dances to music, poses for
screenshots and tells you when Claude Code needs you. Choose one in Settings › Pet, in any of ten colors.

<div align="center">

<img src="assets/pet-sprocket.gif" width="650" alt="Sprocket"><br>
<b>Sprocket</b> · Tightens every bolt so you can ship.

<img src="assets/pet-bleep.gif" width="650" alt="Bleep"><br>
<b>Bleep</b> · Beeps when it matters, floats when it doesn't.

<img src="assets/pet-dot-matrix.gif" width="650" alt="Dot Matrix"><br>
<b>Dot Matrix</b> · Prints a smile, one pixel at a time.

<img src="assets/pet-colours.png" width="650" alt="All three pets in ten colors">

</div>

## Install

[Download the DMG](../../releases), open it, drag **Nex** to Applications.

Or build it yourself:

```sh
git clone https://github.com/Chenarrr/mynicemac.git && cd mynicemac
./build.sh --install
```

| Needs | |
|---|---|
| Run | macOS 14 or later, Apple silicon or Intel |
| Build | Xcode 26 (macOS 26 SDK) |

## Shortcuts

| Do | Press |
|---|---|
| Open the notch | hover over it; click it to keep it open |
| Keep it open, or let it close | click your pet in the open notch |
| Quick Switch | middle click or right ⌥, then a letter |
| Dictate | hold right ⌃ |
| Clipboard history | ⌃⌥⌘V |
| Option circle | ⌃⌥⌘Space (turn on in Settings) |
| Command Bar | ⌥Space (turn on in Settings) |
| Ask Claude | ⌃⌥⌘/ |

Every shortcut can be changed in Settings.

## Build from source

```sh
./build.sh --dev       # build and run a developer copy beside your own
./build.sh --test      # run the tests
./build.sh --install   # build and replace /Applications/Nex.app (seconds after the first time)
./build.sh --clean     # add to any of these to start from nothing
NEX_REPOSITORY_URL=https://github.com/you/fork ./build.sh --install   # a fork's own updates and issues
```

Snapshot and pet-benchmark runs skip preference migrations, mouse recovery and live menu bar items.

```
Sources/Nex/
├── App/        start-up, menu bar, windows
├── Core/       settings keys, feature list, strings
├── Services/   what each feature does
└── UI/         what each feature looks like
```

## Privacy

- No telemetry, no account, no analytics.
- Clipboard, notes, dictation and passwords never leave your Mac.
- Online only for what you turn on: weather, lyrics, update checks, your Claude usage.
- Permissions are asked when a feature first needs them, never at launch.

## FAQ

**Why does it ask for Accessibility?** Window snapping, key remapping, Quick Switch and typing sounds read keys and
move windows. Nothing else uses it.

**Will it slow my Mac down?** Resource use depends on enabled features, displays and activity. Turn off features
you do not use in Settings › Features.

**Can I turn things off?** Every feature, your pet and the notch included: in Settings › Features, or right-click it where
it shows. Its settings stay for when you install it again.

**Will an update add things I did not ask for?** No. New features arrive uninstalled, marked New in Settings › Features.

## Contributing

Pull requests are welcome. Read [CONTRIBUTING.md](CONTRIBUTING.md) first.

[Code of Conduct](CODE_OF_CONDUCT.md) · [Security](SECURITY.md) · [Changelog](CHANGELOG.md)

## License

[GPL-3.0](LICENSE) © 2026 Chenar.
