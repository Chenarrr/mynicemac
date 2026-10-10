import Foundation

/// Pure rules for the Disk, Projects and Optimize tools of the Cleaner. Kept
/// free of AppKit and the file system so the unit tests can pin them. The
/// project rules follow the same idea as an earlier tool's purge (,
/// GPL-3.0): a folder is only an artifact when a project file beside it says
/// it can be rebuilt. This is an independent Swift implementation, no Nex
/// code is copied.
enum StorageToolsSupport {
    /// Artifact folder name → project files, one of which must sit beside it.
    /// An empty list means the name alone is proof (it is always a cache).
    static let artifactMarkers: [String: [String]] = [
        "node_modules": ["package.json"],
        ".next": ["package.json"],
        ".nuxt": ["package.json"],
        ".parcel-cache": ["package.json"],
        ".turbo": ["package.json"],
        "target": ["Cargo.toml", "pom.xml"],
        ".gradle": ["build.gradle", "build.gradle.kts", "settings.gradle", "settings.gradle.kts"],
        "build": ["build.gradle", "build.gradle.kts"],
        "Pods": ["Podfile"],
        ".build": ["Package.swift"],
        "venv": ["requirements.txt", "pyproject.toml", "setup.py"],
        ".venv": ["requirements.txt", "pyproject.toml", "setup.py"],
        "__pycache__": [],
    ]

    /// Folders the project walk never enters: they are either artifacts
    /// already found or huge trees that never hold a project.
    static let skippedWalkNames: Set<String> = [
        ".git", "node_modules", "Pods", ".build", "target", "venv", ".venv",
        "Library", ".Trash", ".cache", ".npm", ".cargo", ".rustup",
    ]

    static let maxWalkDepth = 5
    /// Artifacts touched within this many days start unchecked: the project is
    /// probably in use.
    static let recentDays = 7

    static func isArtifact(name: String, siblings: Set<String>) -> Bool {
        guard let markers = artifactMarkers[name] else { return false }
        return markers.isEmpty || markers.contains { siblings.contains($0) }
    }

    static func isRecent(_ modified: Date?, now: Date = Date()) -> Bool {
        guard let modified else { return true }
        return now.timeIntervalSince(modified) < Double(recentDays) * 86_400
    }

    /// Last line of defense before a Trash move: never a root, always deep
    /// enough to be inside a project.
    static func isSafeToRemove(_ path: String, home: String = NSHomeDirectory()) -> Bool {
        let components = (path as NSString).pathComponents
        guard components.count >= 4 else { return false }
        let protected: Set<String> = [
            "/", "/Applications", "/Library", "/System", "/Users", "/usr", "/bin",
            "/sbin", "/etc", "/var", "/private", "/opt", home, home + "/Library",
            home + "/Documents", home + "/Desktop", home + "/Downloads",
            home + "/Pictures", home + "/Music", home + "/Movies",
        ]
        return !protected.contains(path)
    }

    /// Saved application states older than this are stale.
    static let savedStateDays = 30

    /// Installer files left behind after the app is installed.
    static let installerExtensions: Set<String> = ["dmg", "pkg", "iso", "xip", "mpkg"]

    static func isInstaller(_ name: String) -> Bool {
        installerExtensions.contains((name as NSString).pathExtension.lowercased())
    }

    /// Whether a sudo_local file already turns Touch ID on.
    static func touchIDEnabled(in sudoLocal: String) -> Bool {
        sudoLocal.split(separator: "\n").contains { line in
            let t = line.trimmingCharacters(in: .whitespaces)
            return !t.hasPrefix("#") && t.contains("pam_tid.so")
        }
    }
}
