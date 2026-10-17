import Foundation

/// The 1Password command line tool, `op`. With "Integrate with 1Password
/// CLI" on in the 1Password app, every call is approved there (Touch ID or
/// the account password), so Nex never sees the account's secrets, only the
/// field it asked for.
enum OnePasswordCLI {
    enum Failure: LocalizedError {
        case notInstalled
        case failed(String)

        var errorDescription: String? {
            switch self {
            case .notInstalled: "1Password CLI is not installed. Install it with: brew install 1password-cli"
            case .failed(let text): text.isEmpty ? "1Password did not answer." : text
            }
        }
    }

    /// Homebrew on Apple silicon, then Intel and the package installer.
    static var path: String? {
        ["/opt/homebrew/bin/op", "/usr/local/bin/op"].first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// Runs `op` off the main thread. A long timeout, since the first call
    /// waits for the person to approve it in 1Password.
    static func run(_ arguments: [String], timeout: TimeInterval = 90) async throws -> Data {
        guard let path else { throw Failure.notInstalled }
        return try await Task.detached(priority: .userInitiated) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: path)
            process.arguments = arguments
            let output = Pipe(), errors = Pipe()
            process.standardOutput = output
            process.standardError = errors
            try process.run()
            let deadline = DispatchWorkItem { if process.isRunning { process.terminate() } }
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: deadline)
            let data = output.fileHandleForReading.readDataToEndOfFile()
            let message = String(data: errors.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            process.waitUntilExit()
            deadline.cancel()
            guard process.terminationStatus == 0 else {
                throw Failure.failed(message.trimmingCharacters(in: .whitespacesAndNewlines))
            }
            return data
        }.value
    }

    static func listLogins() async throws -> [PasswordItem] {
        OnePasswordParser.items(from: try await run(["item", "list", "--categories", "Login", "--format", "json"]))
    }

    static func password(itemID: String) async throws -> String {
        text(try await run(["item", "get", itemID, "--fields", "label=password", "--reveal"]))
    }

    static func oneTimeCode(itemID: String) async throws -> String {
        text(try await run(["item", "get", itemID, "--otp"]))
    }

    private static func text(_ data: Data) -> String {
        (String(data: data, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
