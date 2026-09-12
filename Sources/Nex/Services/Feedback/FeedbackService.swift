
import AppKit
import Foundation

enum FeedbackKind: String, Codable, CaseIterable {
    case bug
    case feature
}

struct FeedbackDiagnostics: Codable {
    let appVersion: String
    let appBuild: String
    let macOS: String
    let macModel: String?
    let language: String
    let isBeta: Bool
    let updateChannel: String

    static func current() -> FeedbackDiagnostics {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        let isBeta = AppInfo.isBeta
        let channel = AppInfo.isDeveloperBuild ? "developer" : (isBeta ? "beta" : (UpdateService.shared.includeBetaUpdates ? "beta-opt-in" : "stable"))
        return FeedbackDiagnostics(
            appVersion: AppInfo.version,
            appBuild: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0",
            macOS: "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)",
            macModel: modelIdentifier,
            language: L10n.shared.language.rawValue,
            isBeta: isBeta,
            updateChannel: channel
        )
    }

    private static let modelIdentifier: String? = {
        var size = 0
        guard sysctlbyname("hw.model", nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname("hw.model", &buffer, &size, nil, 0) == 0 else { return nil }
        return String(cString: buffer)
    }()
}

private struct FeedbackSubmission: Codable {
    let kind: FeedbackKind
    let message: String
    let diagnostics: FeedbackDiagnostics?
}

enum FeedbackError: Error {
    case unavailable
    case rateLimited
    case rejected
    case invalidResponse
}

@MainActor
final class FeedbackService {
    static let shared = FeedbackService()

    private let encoder = JSONEncoder()

    private init() {}

    /// Opens a prefilled issue on the repository. It used to POST to a feedback
    /// server; that server belonged to the project this was forked from, so
    /// every report — diagnostics included — would have gone to a stranger.
    /// An issue is the one place a report reaches the person who can fix it.
    func submit(kind: FeedbackKind,
                message: String,
                diagnostics: FeedbackDiagnostics?) async throws {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.utf16.count >= 10, trimmed.utf16.count <= 2_000 else {
            throw FeedbackError.rejected
        }
        var body = trimmed
        if let diagnostics,
           let data = try? encoder.encode(diagnostics),
           let json = String(data: data, encoding: .utf8) {
            body += "\n\n<details><summary>Diagnostics</summary>\n\n```json\n\(json)\n```\n</details>"
        }
        let title = kind == .bug ? "Bug: " : "Feature: "
        var components = URLComponents(url: AppInfo.newIssueURL, resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "title", value: title + String(trimmed.prefix(72))),
            URLQueryItem(name: "body", value: body),
            URLQueryItem(name: "labels", value: kind == .bug ? "bug" : "enhancement"),
        ]
        guard let url = components.url, NSWorkspace.shared.open(url) else {
            throw FeedbackError.unavailable
        }
    }
}
