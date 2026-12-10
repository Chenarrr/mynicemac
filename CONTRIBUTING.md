# Contributing to Nex

Thanks for helping. Nex is a native macOS app in Swift and SwiftUI, with no
third-party dependencies, no telemetry and no account.

## Get set up

| | |
|---|---|
| Needs | macOS 14+ to run; Xcode 26 or its Command Line Tools (the macOS 26 SDK) to build |
| Build a dev copy | `./build.sh --dev` → `build/stage/Nex (Developer).app` |
| Run every test | `./build.sh --test` |
| Install over your own copy | `./build.sh --install` (builds on the last run: seconds, not minutes) |
| Start from nothing | add `--clean`; releases (`--universal`) always do |
| See every screen | `Tools/snapshot-gallery.sh build/gallery all`, then open `build/gallery/index.html` |

The developer copy uses its own preferences domain (`com.nex.app.dev`), so
it never touches the settings of the Nex you use every day.

## Ground rules

1. **Write it yourself.** Never copy code, art or sounds from another app, even
   an open-source one. Inspiration is fine; the code has to be new.
2. **Nothing leaves the Mac** unless the person turned on a feature that says
   so in its own words. No analytics, no crash reporters, no remote config.
3. **Every feature is installable.** A new capability gets its own
   `AppFeature` case, added at the end. Its service starts only when the
   feature is installed and switched on, and tears down fully when it is not.
   It ships uninstalled: existing setups never change on update. Other code
   asks `isAvailable` before touching its `shared` instance.
4. **Ask for a permission only when it is used,** never at launch.
5. **Fast first.** Nothing is polled while nothing is on screen. A timer
   needs a reason, a tolerance, and a way to stop. Something that moves for
   minutes at a time (Pet, the music bars) is played by Core Animation, not
   redrawn by SwiftUI; `Nex --pet-bench` prints what each setup costs.

## The look

| Rule | How |
|---|---|
| One type scale | `Font.nex(size:weight:)`, never a raw `.system(size:)` |
| One accent, only on controls | `Theme.accent` for switches, selections and buttons |
| Colour only for state | `NexTone`: plain, then orange near a limit, red at it |
| No decorative gradients or glows | Ink (`NexInk`) for the notch, rail and HUDs, glass for the panel and Settings |
| Monochrome icons | SF Symbols in `.primary` or `.secondary` |
| Corners and spacing | `NexRadius.scaled(_:)` and the density setting |
| Motion | `AppAppearanceController.shared.motion.spring`; respect Reduce Motion |

If you change how something looks, attach before and after renders from the
snapshot gallery to your pull request.

## Code

- Match the file you are in: its naming, its comment density, its idiom.
- Comments say *why*, in plain sentences.
- Logic that can break (parsing, ranking, money, security, files) gets a check
  in `Tests/` that fails when it does.
- Preferences keys live in `Core/Defaults.swift`; once shipped, a key or a
  stored raw value is never renamed.
- Strings shown to people are sentence case, with a verb on every button.

## Adding a feature

1. Add a case at the end of `AppFeature` in `Core/FeatureCatalog.swift`. The
   compiler then asks for everything else it needs: group, symbol, enable keys,
   permissions, energy label, Settings page and the words in Settings › Features.
2. Give it a binding in `App/FeatureRuntime.swift` that starts its service when
   it is installed and switched on, and stops everything when it is not.
3. Anywhere else, ask `isAvailable` before touching its `shared` instance.
4. It ships uninstalled and shows as New in Settings › Features. Add it to
   Essentials only if it needs no permission and costs nothing at rest.

## Commits and pull requests

- One feature or fix per commit, in the style `feat(notch): …`, `fix(rail): …`,
  `style(panel): …`, `docs: …`.
- Keep pull requests small and focused, and say what you tested.
- `./build.sh --test` must pass.

## Reporting

- Bugs and ideas: [open an issue](../../issues/new/choose).
- Security problems: see [SECURITY.md](SECURITY.md), not a public issue.

By contributing you agree that your work is released under the
[GPL-3.0 License](LICENSE), and you follow the [Code of Conduct](CODE_OF_CONDUCT.md).
