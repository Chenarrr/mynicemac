# Changelog

## [Unreleased]

## [1.0.0] - 2026-12-09

The first release of Nex: dozens of Mac utilities in one menu bar app. macOS 14 or later, Apple silicon and Intel.
70 features, each one on or off. No account, no telemetry.

### Highlights

- **Notch**: hover to open. Pages for Home, media with lyrics, calendar, Shelf, clipboard, focus timer, to-dos,
  weather, notes, apps, Bluetooth, displays, windows and more. Live activities, volume and brightness on any screen,
  an island on Macs with a camera cutout, and a notch on every display if you want one.
- **Ask Claude**: ⌃⌥⌘/ opens the notch on Ask and answers stream in. Uses your own Claude API key, kept in the
  keychain (Settings › Notch › Ask Claude). Questions go only to Anthropic.
- **Home cards**: Water with an optional reminder, Moon phase and a Countdown, beside media, week, weather and more.
- **Smooth notch**: pages slide in from their tab, the notch swells under the pointer, and content fades with the
  shape. Reduce Motion is respected.
- **Command Bar**: ⌥Space finds apps, files and actions, does math and units, and converts money
  (`100 usd to eur`, daily rates from Exchange Rate API).
- **Claude Code**: every session live in the notch; allow or deny requests from there.
- **Your pet**: Sprocket, Bleep or Dot Matrix in ten colors, living in the notch.
- **Clipboard**: history, OCR, pins, paste plain, a bar over selected text, links to the right browser.
- **Windows**: layouts by dragging to the notch, snapping, title bar swipes, Dock previews, a switcher.
- **Displays**: sharp HiDPI text on any monitor without a restart, resolution and refresh rate, brightness,
  contrast, volume and input over DDC.
- **Wallpaper**: living video and stills per display, lock screen video, rotation.
- **Input**: key remap, super key, click anything with the keyboard, smooth scroll, typing sounds from 13 real
  recorded switches.
- **Tools**: screenshots, recorder, downloader, world clock, cleaner, uninstaller, Homebrew, passwords.
- **Monitor**: CPU, GPU, memory, network, disk, power and fans in the menu bar.

### Install

Download `Nex-1.0.0.dmg`, open it and drag **Nex** to Applications. If macOS says it cannot check the app,
right-click Nex in Applications and choose Open once.

## Development history

### New in this round

- **Settings, regrouped**: seven groups instead of nine, about 40 pages instead of 50, Tools first. Files (Shelf,
  cut and paste, rename), Quitting, Keyboard and Power each gather what was spread over several pages; brightness
  moved to Displays. Layout is the one place for what shows where: the Notch, Edge Rail and General pages no
  longer repeat its editors, and feature pages lost their own menu bar switches.
- **Less text everywhere**: pages show a title only, rows and panel switches a name only; the explanation moved
  into a tooltip. A caption stays visible only when something needs doing, such as a missing permission.
- **Panel controls always open**: the Windows, Input and Files groups no longer fold, so Shelf and Cut & Paste
  are in sight.
- **Edge Rail hover**: moving between rings slides the card instead of flickering, and a rail with many rings
  shrinks to fit the screen. It folds at once when switched to Peek and hides over full screen apps on notched Macs.
- **Menu bar editor, by click**: Shown, Hidden and Off rows. A click hides or shows an icon; its − removes it; a
  click under Off adds Nex's icons, Control Center's (Wi-Fi, Bluetooth, Sound…) or a switched-off app back.
  Removing no longer ⌘-drags: that switched off every icon of the app on macOS 26, Nex's own included.
  The hiding arrow is a switch now, off unless turned on; without it a click removes. Icons the bar has no room
  for are dimmed. A Nex icon switched back on starts in sight instead of under the notch or behind the arrow,
  and Show menu bar icon brings Nex's icon out from behind the arrow.
- **One Nex at a time**: a second copy (a build copy, the Developer variant) quits at launch when the installed
  app runs, and build copies are no longer registered with macOS, so a link can't start one.
- **Displays keep their size**: macOS can bring back an old size for a display when another one connects or a
  sharp-text stand-in is made. Each display is now put back at the size it was set to, while a size changed in
  System Settings with the same displays connected becomes the one kept. On by default, in All displays.
- **Sharp text only where it helps**: a monitor that already offers HiDPI sizes of its own runs them natively,
  with no stand-in display between the desktop and the panel. Picking such a size on a sharpened monitor
  switches to it, and a monitor kept sharp that gains its own sizes leaves sharp mode on its next connect.
- **Typing sounds, recorded**: thirteen real switches recorded on real boards instead of sounds made in code:
  Cream, Alpaca, MX Black, Black Ink, Red Ink and Tealios linears, Holy Panda and MX Brown tactiles, MX Blue, Box
  Navy, Blue Alps and buckling spring clickies, and Topre. Every row of keys has its own recording, as do the space
  bar, return and backspace, and every key's release. Settings is down to on, volume and a switch to tap and hear.
  The recordings are MIT licensed; the licence is in `Resources/KeySounds/LICENSE`.
- **Displays menu bar item**: every display one click away, laid out like Control Center: one slider for its light
  that darkens past the screen's lowest at the far end, one for its size that says plainly whether it is HiDPI, its
  pixels and how large text reads, switches as tiles with their state, and the rest folded away.
- **Displays, all of it**: Sharp text gives any monitor HiDPI at once, with no restart: a virtual display at twice
  the pixels stands in for it and the monitor mirrors it, at any size from its native resolution halved to the full
  one. It tries for 15 seconds and goes back unless kept. The restart-time route writes HiDPI sizes from half to full
  native now (it stopped at half before) and can be removed again. Each display shows what it is (size, density,
  shape, rate), picks its refresh rate, dims past the monitor's own lowest, inverts colors, and on a notched laptop
  can end below the notch. Monitor contrast, volume and input sit beside brightness; brightness can move every
  display together; a chosen main display is made main again whenever displays reconnect; and Shortcuts can set
  every display's brightness.
- **Layouts from the notch**: drag any window and five layouts drop out of the notch; let go on a tile to
  place the window there, full-size and tiled windows included. Hovering the notch with a button held no longer
  opens it.
- **Wallpaper**: living wallpapers are one page of Settings now, library, lock screen and playback together, in
  the same look as the rest of Nex. The separate window is gone, and a standalone wallpaper app still running is
  asked to quit so one app plays the same library. Players no longer keep the display awake, start without
  buffering, and draw at full pixel density, in HDR where the display has it.
- **Faster builds and start**: `./build.sh --install` builds on the last run, from ten minutes down to about
  ten seconds; tests rebuild only what changed and skip suites whose code did not. Nex starts in about 250 ms,
  with the notch first and everything off screen a beat later.
- **Depth**: the new default window style for Settings and the panel. The desktop frosted under graphite that
  deepens toward the bottom, soft light from the top, cards lit along their top edge.
- **Yours to shape**: the first run offers Compact, Essentials or Everything, or any feature one by one. Pet is a
  feature of its own. Right-click the notch, Pet, the rail or a panel tab to remove it, or use Uninstall at the top of
  its Settings page. New features arrive uninstalled and marked New, so an update never changes your setup.
- **Lighter**: features that are not installed are never loaded, not at launch, not by the notch, the rings or the
  menu bar icon, and not even at quit. With the pointer at rest Pet plays a loop the window server runs, and the
  closed notch's music bars dance the same way: both cost next to nothing (Pet in the notch: about 5% CPU before).
  Now Playing is followed by one helper that sleeps until something changes, instead of a new process every 5 seconds,
  and lyrics are fetched only while they are on screen.
- **The notch stays when you want it**: it no longer closes under the pointer a second after opening on hover. A
  click opens it and keeps it open; Pet is its pin. "Needs you" is gone: Claude Code waiting for your next message is
  not a question, and the notch opens on its own only for a permission to answer.
- **Displays**: drag the displays into place, the way they sit on your desk; a dropped display joins the nearest
  edge and the main display keeps the menu bar. Picking a colour profile can no longer close Nex: only RGB profiles
  are offered, the change runs in a helper, and one macOS refuses goes back to the display's own.
- **No surprise prompts**: a clean install no longer stops at launch on a Bluetooth prompt (device moments, Bluetooth
  on sleep); Bluetooth, location and calendar are asked for only from the switch or button that needs them.
- **Pet**, Nex's own electric character: shaded depth, moods that ease into each other, eyes that glide after the pointer and perk up when it comes close. It types along while you type, poses for screenshots and hops when you copy. Pick its colour, its spark colour and how much it crackles. Its own Settings page with moods, reactions, desktop size and sounds.
- **Pet app icons**: three new Dock icons with Pet, beside the four of the mark.
- **Claude Code live**: Pet large beside the session that matters most and its last steps, every session in the notch, and Allow, Deny, Always or Terminal for each permission.
- **No more sound crashes**: Pet's chirps and typing sounds play through one mixer that skips a sound instead of crashing when the audio output stalls (sleep, AirPods).
- **Dictation**: hold right ⌃, speak, let go; on device, with hands-free and Esc to cancel.
- **Layout page**: every surface arranged with chips, starters, export and import.
- **Moments, gestures and idle wings** on the closed notch; seek in music.
- **Edge Rail**: drag to move, hides in full screen, right-click actions; 29 rings.
- **Typing Sounds** in stereo, lighter fast runs, quiet in calls; **Battery Care** history; **Keep Awake** while downloading.
- One look everywhere: plain colours, one segmented control, quiet group titles.

### New features

- **Notch, more modules.** To-dos from Reminders, weather (Open-Meteo, your
  location or a city), notes, favourite apps, Screen Time, Bluetooth quick
  connect, translation (on device, macOS 15), a developer view with Xcode
  builds, Codex limits, Docker and pull requests, track progress with synced
  lyrics, a day ring with the day's quote. Drop actions turn a dragged file
  into a shelf item, an AirDrop, a zip, a PNG or a trashed file. The closed
  notch shows an Xcode build's result and a 20-20-20 eye break, and the
  notch can open on every display.
- **Clipboard.** Categories with `#tag` search, a card grid, ⌃⌘↓ pastes one
  clip after another, macOS screenshots join the history, clips drag out of
  the notch, and Apple Intelligence rewrites a clip on macOS 26.
- **Battery Care.** Calibration, the MagSafe light, stop charging while
  asleep, a menu bar item and Shortcuts actions.
- **Quick Switch.** Double tap ⌥, ⌃ or ⇧ to open it; web apps show up.
- **Typing Sounds.** Six more switch types and your own sound folder.
- **Quick toggles.** Night Shift and True Tone.
- **Sound.** Play through several outputs at once.
- **Circle to Search.** Select anything on screen from the notch and search
  its text.
- **Look.** Window style: Glow, Black or Glass.

- **Notch.** The notch opens on hover into music, a calendar week with the
  next events, a shelf for dropped files, recent clips, system rings, a
  focus timer with a day streak and Claude usage. While closed it shows
  the playing track's artwork and a waveform, or the timer, beside the
  camera. Liquid Glass or solid, with tint, gradient, bottom edge and depth
  sliders; every module can be hidden and reordered. Works on screens
  without a notch too.
- **Quick Switch.** Press the middle mouse button or tap right ⌘ and type:
  a first letter, initials, or letters in order. Tapping the same letter
  cycles. Ranking learns from every switch; apps that are not running open
  too. List, row or fan layout, and your own letter per app.
- **Battery Care.** Stop charging at a limit, sail a few percent below it,
  run on battery while plugged in, top up once, pause when the battery is
  warm. A small root tool with a four-command sudoers rule does the
  switching; charging is handed back on quit.
- **Typing Sounds.** Six synthesized mechanical switch types with their own
  voice for keys, space, return, delete and modifiers.
- **Clipboard.** Each clip knows its type and the app it came from;
  screenshots are searchable by the text in them; chips and `@link`,
  `@image`, `@color`, `@code` or `@safari` filter the list; ⌃⌘1 to ⌃⌘9 paste.
- **Settings.** Every page opens with a large title and a one-line summary;
  the new pages use rows of icon, title, description and control.

### 1.0.0

- Nex starts its own versioning at 1.0.0; updates, links and the Homebrew
  formula point at github.com/Chenarrr/mynicemac.

### Design

- Liquid Glass is on by default on macOS 26. Settings › General adds
  Corners, Density, Surfaces (clear, glass, solid) and Animations (off, fast,
  standard); every card, panel and hand-picked radius follows them, and
  Reduce Motion and Reduce Transparency always win.
- Panel numbers roll to their new value; switches give a light tap on a
  Force Touch trackpad.

### Menu bar

- Every Nex icon behaves the same: click for its panel, right-click for its
  own actions, Settings, Hide from Menu Bar and Quit. The Claude icon opens
  the full usage panel instead of only refreshing.

### Claude

- The usage endpoint rate-limits hard; Nex now asks at most once a minute,
  backs off on a 429 (Retry-After, else 2 doubling to 15 minutes) and keeps
  the last reading on screen instead of an error.
- A notification when Claude Code finishes a turn or waits for you, with the
  project and the start of the reply; clicking it brings the terminal back.
  Nex adds two hooks to ~/.claude/settings.json (the original is kept as
  settings.json.before-nex) and removes them when switched off.

### Passwords

- Choose the source: Bitwarden, Bitwarden EU, your own Vaultwarden, 1Password
  (through its CLI, each use approved in 1Password) or Apple Passwords, which
  the shortcut opens since other apps cannot read it.

### Nexpad

- Nexpad lives in Sources/Nexpad; its own updater and update page are gone,
  Nex updates it.

### Key remapping: layers and actions

- A key can do something else when pressed on its own, with Shift, or with
  Alt Gr: another key, typed text, a shortcut, or opening an app, file or URL.
  Only the chosen keyboard changes. The mapping table sends such a key as a
  spare key (F16 to F20, keypad equals, the JIS keys) on that keyboard alone,
  and an event tap turns the spare key into the output.
- Plain swaps stay in the system table and still hold in password fields;
  layers and actions need Accessibility and pause in secure input. On quit,
  or without Accessibility, bound keys fall back to plain keys.
- A ProtoArc EKM04 picture, and a preset for UK ISO boards that types the
  printed symbols (`"` `£` `@` `#` `~` `€` `¬`).
- Export for Ubuntu writes a script that installs keyd and the same keyboard
  setup, matched by the same vendor and product id.

### Cleaner: Disk, Projects, Installers, Optimize

- Cleaner has four new tabs. **Disk** sizes a folder's contents, biggest first,
  and opens folders on click. **Projects** finds rebuildable folders
  (`node_modules`, `target`, `Pods`, `.build`, venvs…) beside a project file;
  recent ones start unchecked. **Installers** lists leftover `.dmg` and `.pkg`
  files in Downloads and Desktop. **Optimize** runs seven user level
  maintenance tasks and has a Touch ID for sudo switch (asks for your password
  once). Every removal goes to the Trash after a confirm.

### Clipboard

- Clipboard history marks entries that arrived through Universal Clipboard.

### Shortcuts, Spotlight and Siri

- Nex now ships its App Intents metadata. Until now `build.sh` never produced
  it, so Shortcuts could not see even the Nexwall actions.
- New actions: Keep Mac Awake (with minutes), Let Mac Sleep, Is Mac Kept Awake,
  and Arrange Front Window (halves, thirds, quarters, maximize, centre,
  restore, previous and next display). They also show up in Spotlight.
- A Focus filter: add Nex to a Focus and the Mac stays awake while it is on.
- A Services menu entry, Clean URL with Nex, for a selected link in any app.
- Settings › Advanced can save your setup to iCloud Drive and restore it on
  another Mac.
- Two more first-run starting points, Developer and Designer.

### Releases

- `Tools/release.sh <version>` packs the built app into a DMG, signs and
  notarizes it with a Developer ID, staples the ticket and writes a SHA-256.
- `.github/workflows/release.yml` does the same for a pushed `v*` tag and
  publishes a GitHub Release whose notes are this section.
- `Tools/homebrew/nex.rb` is the Homebrew cask for a tap.

### Window layout

- A repeated shortcut cycles sizes: Left Half again
  makes a third, again makes two thirds, again comes back to the half. The
  right side and the centre cycle the same way, and Settings picks between
  cycling, pushing the window onto the next display, and doing nothing.
- An ignore list for apps that manage their own windows. Shortcuts, the layout
  menu and edge snapping all skip them, and a shortcut says so rather than
  reaching past the app in front for whatever was there before.
- Todo mode: a chosen app keeps a strip down one side of the screen — which
  side and how wide are settings — and every other placement happens in what
  is left. The layout menu carries the switch.
- How close to an edge a drag has to come before it snaps is now a setting,
  from tight to wide.
- How long a double-click zoom takes is a setting too, from none to slow.

### Displays

- A Displays page in Settings, with every display's controls in one place.
- Mirror every display onto the main one or give each its own picture, and
  choose which display the menu bar lives on.
- Rotation, for a display whose driver offers it. Few do on Apple silicon, so
  the row appears only where it works and a refusal is reported, never hidden.
- A colour profile per display, from the profiles installed on this Mac.
- The automatic brightness switch, for a display with an ambient light sensor.
- A switch to show every mode a display reports, including the ones macOS
  marks unusable for the desktop.
- Force HiDPI on an external monitor that hides its HiDPI sizes: one button
  writes the display override, which needs your password and a restart.
- Virtual displays — somewhere to park windows, a desktop for a Mac with no
  screen — saved and made again at every launch.
- Any display can be shown live in a floating window, Picture in Picture for a
  screen. Closing the window stops the capture.

### Passwords

- A Bitwarden-protocol client inside Nex, for a Vaultwarden or bitwarden.com
  account you also use from your phone and other computers. Sign in with the
  master password and a second step if the account has one; the vault is
  pulled encrypted, decrypted on this Mac only, and kept encrypted on disk
  so it opens offline.
- A shortcut opens a picker filtered to the app or site in front. Return
  types the username, a tab and the password into the field that had focus;
  Option-Return types the password alone; Command-C copies it and the
  clipboard forgets it again after thirty seconds. Authenticator codes show
  next to the logins that carry one.
- Locks on its own after a while, when the Mac sleeps and when the screen
  locks; unlocks with the master password or Touch ID. New logins can be
  made from Settings and land in the other apps through the server.
- Logins also appear in the command bar, under Passwords. Ships uninstalled.

### Key remapping

- Every keyboard is drawn as it is: eleven shapes from MacBook to full-size
  ANSI and ISO, chosen once per keyboard. Click a key on the picture, say
  what it sends, and the cap shows it; pressing a real key lights its cap.

- A key can arrive as another key, chosen per keyboard: caps lock as escape,
  right command as F13, a key switched off entirely. It goes through the
  system's own mapping table rather than an event tap, so it needs no
  permission and holds in password fields and inside apps that read keys
  themselves. Rules stay through a quit and are written again at launch, so a
  restart brings them back, and entries another app owns are never
  overwritten. Every keyboard gets its own section, and a tester on the page
  shows which key actually arrives.
- The keys with a picture rather than a letter can be a destination too:
  Mission Control, Show Desktop, Launchpad, Spotlight, brightness, and the
  media and volume keys.

### The mark

- The mark now sits in every window that lacked it, at the top of the
  Settings sidebar with the version, and the menu bar icon comes in five
  drawn choices with previews. Three more app icons, light, mono and on the
  accent, can be picked for the Dock.

### Super key

- A tap on its own can open Mission Control, so the key you hold for modifiers
  shows every window when you only tap it. The Dock is asked directly, which
  happens at once rather than after a launch.
- Both Command keys can be the super key together, so the tap works whichever
  one your hand is on.

### Keep awake

- Closed lid now stands on its own: with an external display attached it holds
  whether or not a keep awake session runs, so closing the Mac on battery
  leaves that display working just as it does on the charger. Unplug the
  display, or fall under the battery protection limit, and normal sleep comes
  straight back.
- One button, "Stay awake with lid closed", in the panel and the quick
  launcher: it turns the lid rule on and starts a session that runs until you
  stop it, so a terminal job keeps going with the Mac shut. The administrator
  password is asked once, the first time, for the sudoers rule. fn+F4 starts
  and stops the same session (a switch in Settings turns the key off), and
  while it runs the built-in display goes to zero and the keyboard light off,
  both back when it ends.

### Nexpad

- Opens faster: the apps are scanned once at launch and the icons decoded in
  the background, so the first open draws from memory. The grid is a
  non-activating panel that fades in and out, so a full screen app behind it
  keeps its focus.

### Nexpad

- Nexpad is its own app now, built from Sources/Nexpad with Nex's name,
  icon and accent and bundled inside Nex as a helper app. The shortcut, the
  panel button and the menu bar button open it, with folders, fuzzy search
  and Launchpad import. Needs full Xcode to build.

### Passwords

- A fill or copy that asks for the master password now does what was asked
  after it, copy included, and the username never asks. A refusal from an
  earlier try no longer lingers on the next prompt.
- A 401 gets one token refresh and a retry before the session is declared
  gone; signing out while a sync was in flight no longer lets its answer land.
- The picker holds off the idle lock while it is on screen, and nothing is
  typed if another app came to the front while the keys were held.

### Nexfold

- The fold quad stays finite once the picture lag saturates, the hinge sensor
  is matched to Apple's own device and reads at most 180°, and a fold with
  nothing to draw ends instead of retrying every frame.

### Claude usage

- The Claude Code token is read the way Claude Code writes it, with the
  `security` tool, so the panel never raises a keychain password dialog and
  refreshes on its own. The "Ask keychain" cadence setting is gone; it had
  nothing left to guard.
- Waking the Mac, logging back in and the screens waking all refresh the
  panel, so the numbers are today's by the time it is opened.
- How often the panel asks the API is a setting, from 15 seconds to 15 minutes.

### The mark

- The mark is drawn the way `Nex.dev/assets/nex-app-icon.svg` draws it. The
  app's own rendering pushed the accent dot 15% of its own width down and to
  the right of where the source puts it, which is what made it sit low and
  adrift — onboarding, the command bar, the shelf, the radial menu, everywhere
  it is drawn live. The icon files themselves were always right.
- The slash has rounded corners now, the same arcs in the app icon, the menu
  bar glyph and every live drawing, with a faint top-to-bottom gradient on the
  icon. `swift Tools/MakeBrandAssets.swift Resources/Brand` regenerates the
  masters.

### Under the hood

- The display controls answer from the last scan instead of asking the system
  again on every redraw: rotation support no longer walks IOKit's display
  services, the HiDPI override no longer touches the disk, and the ambient
  light sensor is asked once per scan. The panel redraws every second, so each
  of those was happening every second.
- Fewer stalls on the main thread: launch-at-login repair, the keyboard walk,
  the browser list and the clipboard image digest run in the background, and
  the wallpaper thumbnails are decoded once instead of on every redraw.

### Settings

- Named profiles: save a whole set of settings under a name and switch between
  them. Switching replaces every setting and relaunches, as importing a backup
  does.
- The sidebar is grouped again: Essentials, Hardware, Windows, Input,
  Launchers, Capture & clipboard, App management and App. Utilities no longer
  holds nine unrelated pages.
- Monitor alerts pick how long a reading has to hold before alerting —
  straight away, or up to a minute.
