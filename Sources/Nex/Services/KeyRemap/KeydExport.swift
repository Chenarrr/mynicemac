import Foundation

/// Writes one keyboard's rules as a keyd config for Linux, wrapped in a shell
/// script that installs keyd and the config. keyd matches the keyboard by the
/// same vendor and product id Nex uses, so only that keyboard changes there too.
///
/// Assumes the Linux layout is English (US), which is what keyd expects for
/// typed text. Shortcuts are translated to what does the same job on Linux:
/// ⌘ becomes Ctrl, ⌘V Shift+Insert (pastes in terminals too), the area
/// screenshot Print, Mission Control and Spotlight Super.
enum KeydExport {
    /// Stands for the Linux user in a config; the installer fills it in.
    static let userPlaceholder = "NEX_USER"

    /// The config alone, as keyd reads it from /etc/keyd.
    static func config(deviceID: String,
                       deviceName: String,
                       rules: [KeyRemapRule],
                       bindings: [KeyRemapBinding],
                       mouse: [String: KeyRemapShortcut] = [:]) -> String {
        guard let ids = keydID(deviceID) else { return "" }
        var main: [String] = []
        var shift: [String] = []
        var altGr: [String] = []
        var skipped: [String] = []

        let deviceRules = KeyRemapSupport.rules(rules, forDevice: deviceID)
        let deviceBindings = bindings.filter { $0.deviceID == deviceID }
        let bound = Set(deviceBindings.map(\.source))
        for rule in deviceRules where !bound.contains(rule.source) {
            line(source: rule.source, output: .key(rule.destination), into: &main, skipped: &skipped)
        }
        for binding in deviceBindings.sorted(by: { $0.source < $1.source }) {
            if let output = binding.normal {
                line(source: binding.source, output: output, into: &main, skipped: &skipped)
            }
            if let output = binding.shift {
                line(source: binding.source, output: output, into: &shift, skipped: &skipped)
            }
            if let output = binding.altGr {
                line(source: binding.source, output: output, into: &altGr, skipped: &skipped)
            }
        }

        // Mouse buttons, by keyd's name for them; the mouse on the same
        // receiver shares the keyboard's id.
        for (button, shortcut) in mouse.sorted(by: { $0.key < $1.key }) {
            if let value = linuxShortcut(shortcut) { main.append("\(button) = \(value)") }
        }

        var text = "# \(safeName(deviceName)), from Nex. Linux layout: English (US).\n"
        for note in skipped { text += "# skipped: \(note)\n" }
        text += mouse.isEmpty ? "\n[ids]\n\(ids)\n\n[main]\n" : "\n[ids]\nk:\(ids)\nm:\(ids)\n\n[main]\n"
        text += main.joined(separator: "\n") + (main.isEmpty ? "" : "\n")
        if !shift.isEmpty { text += "\n[shift]\n" + shift.joined(separator: "\n") + "\n" }
        if !altGr.isEmpty { text += "\n[altgr]\n" + altGr.joined(separator: "\n") + "\n" }
        return text
    }

    /// The installer: installs keyd when missing, writes the config, reloads.
    static func script(deviceID: String,
                       deviceName: String,
                       rules: [KeyRemapRule],
                       bindings: [KeyRemapBinding],
                       mouse: [String: KeyRemapShortcut] = [:]) -> String {
        let conf = config(deviceID: deviceID, deviceName: deviceName, rules: rules, bindings: bindings, mouse: mouse)
        // The name comes from the device itself and the script runs as root,
        // so it only ever lands in comments, and the heredoc delimiter is one
        // the config cannot contain.
        let name = safeName(deviceName)
        let delimiter = "NEX_KEYD_" + UUID().uuidString.replacingOccurrences(of: "-", with: "")
        let file = "/etc/keyd/nex-\(keydID(deviceID)?.replacingOccurrences(of: ":", with: "-") ?? "keyboard").conf"
        let needsCompose = conf.split(separator: "\n").contains {
            !$0.hasPrefix("#") && $0.unicodeScalars.contains { !$0.isASCII }
        }
        var script = """
        #!/bin/sh
        # Makes \(name) behave on Linux the way Nex set it up on the Mac.
        # Run: sh \(scriptFileName(deviceName: deviceName))
        set -eu
        if [ "$(id -u)" -ne 0 ]; then exec sudo sh "$0" "$@"; fi

        if ! command -v keyd >/dev/null 2>&1; then
            echo "Installing keyd..."
            apt-get update -qq || true
            if ! apt-get install -y keyd; then
                # Older releases do not package keyd; build the tagged release.
                apt-get install -y git make gcc
                tmp=$(mktemp -d)
                git clone --depth 1 --branch v2.5.0 https://github.com/rvaiya/keyd "$tmp/keyd"
                make -C "$tmp/keyd"
                make -C "$tmp/keyd" install
                rm -rf "$tmp"
            fi
        fi

        mkdir -p /etc/keyd
        cat > \(file) <<'\(delimiter)'
        \(conf)\(delimiter)
        # Opened links go to the person who ran the installer.
        sed -i "s/\(userPlaceholder)/${SUDO_USER:-root}/g" \(file)
        \(conf.contains(" = \(clipboardKeys)") ? clipboardInstaller(file: file) : "")
        systemctl enable --now keyd
        keyd reload

        """
        if needsCompose {
            script += """
            # Symbols outside US English (such as £ and €) are typed through
            # keyd's compose file.
            user="${SUDO_USER:-}"
            if [ -n "$user" ]; then
                home=$(getent passwd "$user" | cut -d: -f6)
                if [ ! -e "$home/.XCompose" ]; then
                    ln -s /usr/share/keyd/keyd.compose "$home/.XCompose"
                    chown -h "$user" "$home/.XCompose"
                elif ! grep -q keyd.compose "$home/.XCompose"; then
                    echo "Add this line to $home/.XCompose for symbols like £ and €:"
                    echo 'include "/usr/share/keyd/keyd.compose"'
                fi
            fi

            """
        }
        script += """
        echo "Done: \(file). Log out and back in if a symbol does not type yet."

        """
        return script
    }

    /// Letters, digits, spaces and plain punctuation only: no line breaks,
    /// no quotes, nothing a shell would read.
    static func safeName(_ deviceName: String) -> String {
        let kept = deviceName.unicodeScalars.filter {
            CharacterSet.alphanumerics.contains($0) || " -_.()".unicodeScalars.contains($0)
        }
        let name = String(String.UnicodeScalarView(kept)).trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? "Keyboard" : String(name.prefix(60))
    }

    /// What Nex's clipboard history becomes: the Clipboard Indicator GNOME
    /// extension, whose menu opens with Ctrl+F9.
    static let clipboardKeys = "C-f9"

    /// Installs Clipboard Indicator when extensions.gnome.org has a build for
    /// the running GNOME, or CopyQ instead, rewriting the key to match.
    static func clipboardInstaller(file: String) -> String {
        """
        # Clipboard history, like Nex's on the Mac.
        user="${SUDO_USER:-root}"
        uid=$(id -u "$user")
        as_user() { runuser -u "$user" -- env DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$uid/bus" "$@"; }
        ext=clipboard-indicator@tudmotu.com
        shell=$(gnome-shell --version 2>/dev/null | grep -o '[0-9]*' | head -1 || true)
        apt-get install -y curl python3 >/dev/null 2>&1 || true
        url=""
        if [ -n "$shell" ]; then
            url=$(curl -fsS "https://extensions.gnome.org/extension-info/?uuid=$ext&shell_version=$shell" \\
                | python3 -c 'import sys,json; d=json.load(sys.stdin); v=sys.argv[1]; print(d["download_url"] if v in d["shell_version_map"] else "")' "$shell" 2>/dev/null || true)
        fi
        if [ -n "$url" ]; then
            curl -fsSL "https://extensions.gnome.org$url" -o /tmp/nex-clipboard.zip
            as_user gnome-extensions install --force /tmp/nex-clipboard.zip
            enabled=$(as_user gsettings get org.gnome.shell enabled-extensions)
            case "$enabled" in *"$ext"*) ;; *)
                as_user gsettings set org.gnome.shell enabled-extensions \\
                    "$(echo "$enabled" | sed "s/@as //; s/]$/, '$ext']/; s/\\[, /[/")" ;;
            esac
            rm -f /tmp/nex-clipboard.zip
        else
            apt-get install -y copyq
            home=$(getent passwd "$user" | cut -d: -f6)
            mkdir -p "$home/.config/autostart"
            cp /usr/share/applications/com.github.hluk.copyq.desktop "$home/.config/autostart/" 2>/dev/null || true
            chown -R "$user" "$home/.config/autostart"
            sed -i "s/= \(clipboardKeys)$/= command(systemd-run --user --machine=$user@ copyq toggle)/" \(file)
        fi

        """
    }

    static func scriptFileName(deviceName: String) -> String {
        let safe = deviceName.lowercased().map { $0.isLetter || $0.isNumber ? $0 : "-" }
        let name = String(safe).split(separator: "-").joined(separator: "-")
        return "nex-keyd-\(name.isEmpty ? "keyboard" : name).sh"
    }

    /// keyd writes ids as four lowercase hex digits each.
    static func keydID(_ deviceID: String) -> String? {
        guard let device = KeyRemapSupport.device(fromID: deviceID) else { return nil }
        return String(format: "%04x:%04x", device.vendorID, device.productID)
    }

    // MARK: - Lines

    private static func line(source: UInt64, output: KeyRemapOutput,
                             into lines: inout [String], skipped: inout [String]) {
        guard let key = keyName(source) else {
            skipped.append(KeyRemapSupport.keyName(source) ?? "unknown key")
            return
        }
        guard let value = expression(output) else {
            skipped.append("\(KeyRemapSupport.keyName(source) ?? key) (no Linux equivalent)")
            return
        }
        lines.append("\(key) = \(value)")
    }

    static func expression(_ output: KeyRemapOutput) -> String? {
        switch output {
        case .key(let usage):
            if usage == KeyRemapSupport.disabledUsage { return "noop" }
            return linuxSystemKeys[usage] ?? keyName(usage)
        case .text(let text):
            let tokens = text.map(token)
            guard !tokens.isEmpty else { return nil }
            return tokens.count == 1 ? tokens[0] : "macro(\(tokens.joined(separator: " ")))"
        case .shortcut(let shortcut):
            return linuxShortcut(shortcut)
        case .open(let target):
            // keyd runs commands as root; systemd-run hands the URL to the
            // signed-in user's session. Mac apps and paths have no Linux twin.
            guard let url = URL(string: target), let scheme = url.scheme?.lowercased(),
                  ["http", "https", "mailto"].contains(scheme),
                  !target.contains(")"), !target.contains("\n"), !target.contains("'")
            else { return nil }
            return "command(systemd-run --user --machine=\(userPlaceholder)@ xdg-open '\(target)')"
        case .run(let command):
            let keys = command.linuxKeys?.trimmingCharacters(in: .whitespaces) ?? ""
            if !keys.isEmpty, !keys.contains("\n") { return keys }
            let linux = command.linux.trimmingCharacters(in: .whitespaces)
            guard !linux.isEmpty, !linux.contains(")"), !linux.contains("\n") else { return nil }
            return "command(systemd-run --user --machine=\(userPlaceholder)@ \(linux))"
        }
    }

    /// Mac system keys as the Linux desktop (GNOME) does the same job.
    private static let linuxSystemKeys: [UInt64: String] = [
        KeyRemapSupport.usage(0x69): "brightnessdown",  // F14, the Mac's brightness down
        KeyRemapSupport.usage(0x6A): "brightnessup",    // F15, brightness up
        KeyRemapSupport.appleUsage(0x0010): "leftmeta", // Mission Control: activities overview
        KeyRemapSupport.appleUsage(0x0001): "leftmeta", // Spotlight: activities search
        KeyRemapSupport.appleUsage(0x0004): "M-a",      // Launchpad: app grid
        KeyRemapSupport.appleUsage(0x0011): "M-d",      // Show Desktop
    ]

    /// A Mac shortcut as the Linux one that does the same thing, or nil when
    /// Linux has none. Shortcuts Nex itself answers are matched first.
    static func linuxShortcut(_ shortcut: KeyRemapShortcut) -> String? {
        let u = KeyRemapSupport.usage
        let mods = (shortcut.control, shortcut.option, shortcut.shift, shortcut.command)
        switch (shortcut.usage, mods) {
        case (u(0x19), (false, false, false, true)):
            return "S-insert" // paste, in terminals too
        case (u(0x20), (_, false, true, true)), (u(0x21), (_, false, true, true)),
             (u(0x22), (false, false, true, true)):
            return "print" // screenshot picker
        case (u(0x28), (true, true, false, false)):
            return "M-up" // Nex maximize
        case (u(0x14), (true, false, false, true)):
            return "M-l" // lock screen
        case (u(0x2B), (false, false, false, true)):
            return "A-tab" // switch apps
        case (u(0x19), (false, true, false, false)):
            return clipboardKeys // Nex clipboard history
        case (u(0x06), (false, false, false, true)):
            return "C-insert" // copy, in terminals too
        default:
            break
        }
        guard let key = keyName(shortcut.usage) else { return nil }
        let control = shortcut.control || shortcut.command
        return (control ? "C-" : "") + (shortcut.option ? "A-" : "") + (shortcut.shift ? "S-" : "") + key
    }

    /// One character as keyd types it on a US layout. Anything outside ASCII
    /// is written as itself, which keyd types through its compose file.
    static func token(_ character: Character) -> String {
        if let shifted = shiftedSymbols[character] { return "S-\(shifted)" }
        if let plain = plainSymbols[character] { return plain }
        if character.isASCII, character.isLetter {
            return character.isUppercase ? "S-\(character.lowercased())" : String(character)
        }
        if character.isASCII, character.isNumber { return String(character) }
        return String(character)
    }

    private static let plainSymbols: [Character: String] = [
        " ": "space", "\n": "enter", "\t": "tab", "`": "grave", "-": "minus", "=": "equal",
        "[": "leftbrace", "]": "rightbrace", "\\": "backslash", ";": "semicolon",
        "'": "apostrophe", ",": "comma", ".": "dot", "/": "slash",
    ]

    private static let shiftedSymbols: [Character: String] = [
        "~": "grave", "!": "1", "@": "2", "#": "3", "$": "4", "%": "5", "^": "6", "&": "7",
        "*": "8", "(": "9", ")": "0", "_": "minus", "+": "equal", "{": "leftbrace",
        "}": "rightbrace", "|": "backslash", ":": "semicolon", "\"": "apostrophe",
        "<": "comma", ">": "dot", "?": "slash",
    ]

    // MARK: - Key names

    static func keyName(_ usage: UInt64) -> String? { keyNames[usage] }

    /// HID usage to keyd's key name (Linux input names).
    private static let keyNames: [UInt64: String] = {
        let u = KeyRemapSupport.usage
        var map: [UInt64: String] = [:]
        for (index, letter) in "abcdefghijklmnopqrstuvwxyz".enumerated() {
            map[u(0x04 + UInt64(index))] = String(letter)
        }
        for (index, digit) in "1234567890".enumerated() {
            map[u(0x1E + UInt64(index))] = String(digit)
        }
        for index in 0..<12 { map[u(0x3A + UInt64(index))] = "f\(index + 1)" }
        for index in 0..<12 { map[u(0x68 + UInt64(index))] = "f\(index + 13)" }
        for index in 0..<9 { map[u(0x59 + UInt64(index))] = "kp\(index + 1)" }
        let named: [(UInt64, String)] = [
            (0x28, "enter"), (0x29, "esc"), (0x2A, "backspace"), (0x2B, "tab"), (0x2C, "space"),
            (0x2D, "minus"), (0x2E, "equal"), (0x2F, "leftbrace"), (0x30, "rightbrace"),
            // Linux reads the ISO key beside Return as backslash as well.
            (0x31, "backslash"), (0x32, "backslash"), (0x33, "semicolon"), (0x34, "apostrophe"),
            (0x35, "grave"), (0x36, "comma"), (0x37, "dot"), (0x38, "slash"), (0x39, "capslock"),
            (0x46, "sysrq"), (0x47, "scrolllock"), (0x48, "pause"), (0x49, "insert"),
            (0x4A, "home"), (0x4B, "pageup"), (0x4C, "delete"), (0x4D, "end"), (0x4E, "pagedown"),
            (0x4F, "right"), (0x50, "left"), (0x51, "down"), (0x52, "up"), (0x53, "numlock"),
            (0x54, "kpslash"), (0x55, "kpasterisk"), (0x56, "kpminus"), (0x57, "kpplus"),
            (0x58, "kpenter"), (0x62, "kp0"), (0x63, "kpdot"), (0x64, "102nd"), (0x65, "compose"),
            (0x67, "kpequal"),
            (0xE0, "leftcontrol"), (0xE1, "leftshift"), (0xE2, "leftalt"), (0xE3, "leftmeta"),
            (0xE4, "rightcontrol"), (0xE5, "rightshift"), (0xE6, "rightalt"), (0xE7, "rightmeta"),
        ]
        for (value, name) in named { map[u(value)] = name }
        map[KeyRemapSupport.consumerUsage(0x00CD)] = "playpause"
        map[KeyRemapSupport.consumerUsage(0x00B5)] = "nextsong"
        map[KeyRemapSupport.consumerUsage(0x00B6)] = "previoussong"
        map[KeyRemapSupport.consumerUsage(0x00E2)] = "mute"
        map[KeyRemapSupport.consumerUsage(0x00E9)] = "volumeup"
        map[KeyRemapSupport.consumerUsage(0x00EA)] = "volumedown"
        map[KeyRemapSupport.appleUsage(0x0020)] = "brightnessup"
        map[KeyRemapSupport.appleUsage(0x0021)] = "brightnessdown"
        return map
    }()
}
