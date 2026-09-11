import Foundation

/// Filesystem access as a protocol, so the components that write into macOS's own
/// wallpaper directory can be tested without touching a real system file.
public protocol FileStore: Sendable {
    func exists(_ url: URL) -> Bool
    func read(_ url: URL) throws -> Data
    func write(_ data: Data, to url: URL) throws
    func copy(from source: URL, to destination: URL) throws
    func remove(_ url: URL) throws
    func contentsOfDirectory(_ url: URL) throws -> [URL]
    func size(of url: URL) throws -> Int
}

public struct DiskFileStore: FileStore {
    public init() {}

    public func exists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
    }

    public func read(_ url: URL) throws -> Data {
        try Data(contentsOf: url)
    }

    public func write(_ data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }

    public func copy(from source: URL, to destination: URL) throws {
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        if exists(destination) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.copyItem(at: source, to: destination)
    }

    public func remove(_ url: URL) throws {
        try FileManager.default.removeItem(at: url)
    }

    public func contentsOfDirectory(_ url: URL) throws -> [URL] {
        try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)
    }

    public func size(of url: URL) throws -> Int {
        (try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
    }
}

/// Test double. Single-threaded by design.
public final class InMemoryFileStore: FileStore, @unchecked Sendable {
    public var files: [URL: Data] = [:]

    public init() {}

    public func exists(_ url: URL) -> Bool { files[url] != nil }

    public func read(_ url: URL) throws -> Data {
        guard let data = files[url] else {
            throw NSError(domain: NSCocoaErrorDomain, code: NSFileNoSuchFileError)
        }
        return data
    }

    public func write(_ data: Data, to url: URL) throws { files[url] = data }

    public func copy(from source: URL, to destination: URL) throws {
        files[destination] = try read(source)
    }

    public func remove(_ url: URL) throws { files[url] = nil }

    public func contentsOfDirectory(_ url: URL) throws -> [URL] {
        // deletingLastPathComponent() leaves a trailing slash, so compare normalised paths.
        let wanted = url.standardizedFileURL.path
        return files.keys.filter {
            $0.deletingLastPathComponent().standardizedFileURL.path == wanted
        }
    }

    public func size(of url: URL) throws -> Int { try read(url).count }
}
