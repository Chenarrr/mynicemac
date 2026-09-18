# Changelog

## [Unreleased]

### Window layout

- A repeated shortcut cycles sizes, the way Rectangle does: Left Half again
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

### Key remapping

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

### Claude usage

- The keychain is asked on your own cadence: weekly, monthly, every three
  months, or only when you press refresh.
- Waking the Mac, logging back in and the screens waking all refresh the
  panel, so the numbers are today's by the time it is opened. That refresh
  reads the keychain only when the cadence allows, so it adds no password
  dialogs.
- How often the panel asks the API is a setting, from 15 seconds to 15 minutes.

### The mark

- The mark is drawn the way `Nex.dev/assets/nex-app-icon.svg` draws it. The
  app's own rendering pushed the accent dot 15% of its own width down and to
  the right of where the source puts it, which is what made it sit low and
  adrift — onboarding, the command bar, the shelf, the radial menu, everywhere
  it is drawn live. The icon files themselves were always right.

### Under the hood

- The display controls answer from the last scan instead of asking the system
  again on every redraw: rotation support no longer walks IOKit's display
  services, the HiDPI override no longer touches the disk, and the ambient
  light sensor is asked once per scan. The panel redraws every second, so each
  of those was happening every second.

### Settings

- Named profiles: save a whole set of settings under a name and switch between
  them. Switching replaces every setting and relaunches, as importing a backup
  does.
- The sidebar is grouped again: Essentials, Hardware, Windows, Input,
  Launchers, Capture & clipboard, App management and App. Utilities no longer
  holds nine unrelated pages.
- Monitor alerts pick how long a reading has to hold before alerting —
  straight away, or up to a minute.
