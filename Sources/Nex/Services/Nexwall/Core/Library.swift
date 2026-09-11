import Foundation

public struct LibraryEntry: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public var displayName: String
    public var originalURL: URL
    public var kind: MediaKind
    /// Rendered variants keyed by "<width>x<height>".
    public var variants: [String: URL]
    public var sourceWidth: Int
    public var sourceHeight: Int
    public var sourceDuration: Double
    public var thumbnailURL: URL?
    /// SHA-256 of the original file's bytes. Nil for entries imported before this existed.
    public var sourceHash: String?
    public var tags: [String] = []

    public init(id: UUID = UUID(),
                displayName: String,
                originalURL: URL,
                kind: MediaKind = .video,
                variants: [String: URL] = [:],
                sourceWidth: Int = 0,
                sourceHeight: Int = 0,
                sourceDuration: Double = 0,
                thumbnailURL: URL? = nil,
                sourceHash: String? = nil) {
        self.id = id
        self.displayName = displayName
        self.originalURL = originalURL
        self.kind = kind
        self.variants = variants
        self.sourceWidth = sourceWidth
        self.sourceHeight = sourceHeight
        self.sourceDuration = sourceDuration
        self.thumbnailURL = thumbnailURL
        self.sourceHash = sourceHash
    }

    /// Older library files predate `kind`; treat them as video.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        displayName = try container.decode(String.self, forKey: .displayName)
        originalURL = try container.decode(URL.self, forKey: .originalURL)
        kind = try container.decodeIfPresent(MediaKind.self, forKey: .kind) ?? .video
        variants = try container.decodeIfPresent([String: URL].self, forKey: .variants) ?? [:]
        sourceWidth = try container.decodeIfPresent(Int.self, forKey: .sourceWidth) ?? 0
        sourceHeight = try container.decodeIfPresent(Int.self, forKey: .sourceHeight) ?? 0
        sourceDuration = try container.decodeIfPresent(Double.self, forKey: .sourceDuration) ?? 0
        thumbnailURL = try container.decodeIfPresent(URL.self, forKey: .thumbnailURL)
        sourceHash = try container.decodeIfPresent(String.self, forKey: .sourceHash)
        tags = try container.decodeIfPresent([String].self, forKey: .tags) ?? []
    }

    public var sourceLabel: String {
        sourceWidth > 0 ? "\(sourceWidth) × \(sourceHeight)" : "unknown size"
    }
}

/// What the library list is narrowed to right now.
public struct LibraryFilter: Equatable, Sendable {
    public var query: String
    public var kind: MediaKind?
    public var tag: String?

    public init(query: String = "", kind: MediaKind? = nil, tag: String? = nil) {
        self.query = query
        self.kind = kind
        self.tag = tag
    }

    public var isEmpty: Bool { query.isEmpty && kind == nil && tag == nil }
}

public struct Library: Codable, Equatable, Sendable {
    public var entries: [LibraryEntry]

    public init(entries: [LibraryEntry] = []) { self.entries = entries }

    public static func key(_ width: Int, _ height: Int,
                           style: VariantStyle = VariantStyle()) -> String {
        "\(width)x\(height)\(style.keySuffix)"
    }

    public func entry(_ id: UUID) -> LibraryEntry? {
        entries.first { $0.id == id }
    }

    /// The entry already holding these exact bytes, if any.
    public func entry(matchingHash hash: String) -> LibraryEntry? {
        entries.first { $0.sourceHash == hash }
    }

    /// The variants that are about to be on a screen — the only ones worth validating
    /// before the first frame. Everything else is checked lazily, when something asks.
    public func variantsInUse(assignments: [UInt32: UUID],
                              geometryKeys: Set<String>) -> [URL] {
        let assigned = Set(assignments.values)
        return entries
            .filter { assigned.contains($0.id) }
            .flatMap { entry in
                entry.variants
                    .filter { geometryKeys.contains($0.key) }
                    .map(\.value)
            }
            .sorted { $0.path < $1.path }
    }

    public func variant(of id: UUID, forWidth width: Int, height: Int,
                        style: VariantStyle = VariantStyle()) -> URL? {
        entry(id)?.variants[Self.key(width, height, style: style)]
    }

    public mutating func addVariant(_ url: URL, to id: UUID, width: Int, height: Int,
                                    style: VariantStyle = VariantStyle()) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[index].variants[Self.key(width, height, style: style)] = url
    }

    public mutating func remove(_ id: UUID) {
        entries.removeAll { $0.id == id }
    }

    /// Name search plus kind and tag narrowing, in library order.
    public func entries(matching filter: LibraryFilter) -> [LibraryEntry] {
        guard !filter.isEmpty else { return entries }
        let needle = filter.query.trimmingCharacters(in: .whitespaces)
        return entries.filter { entry in
            if let kind = filter.kind, entry.kind != kind { return false }
            if let tag = filter.tag, !entry.tags.contains(tag) { return false }
            guard !needle.isEmpty else { return true }
            return entry.displayName.range(of: needle,
                                           options: [.caseInsensitive, .diacriticInsensitive])
                != nil
        }
    }

    /// Every tag in use, sorted, for the filter menu.
    public var allTags: [String] {
        Array(Set(entries.flatMap(\.tags))).sorted()
    }

    /// Every variant of an entry as a `MediaAsset`, for aspect matching.
    public func assets(of id: UUID) -> [MediaAsset] {
        guard let entry = entry(id) else { return [] }
        return entry.variants.compactMap { key, url in
            let parts = key.split(separator: "x").compactMap { Int($0) }
            guard parts.count == 2 else { return nil }
            return MediaAsset(id: entry.id, url: url, kind: entry.kind,
                              pixelWidth: parts[0], pixelHeight: parts[1],
                              duration: entry.sourceDuration, codec: "native")
        }
    }
}

public struct LibraryStore: Sendable {
    public static var defaultURL: URL {
        PreferencesStore.supportDirectory.appendingPathComponent("library.json")
    }

    let url: URL
    let files: FileStore

    public init(url: URL = LibraryStore.defaultURL, files: FileStore = DiskFileStore()) {
        self.url = url
        self.files = files
    }

    public func load() -> Library {
        guard let data = try? files.read(url),
              let library = try? JSONDecoder().decode(Library.self, from: data) else {
            return Library()
        }
        return library
    }

    public func save(_ library: Library) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try files.write(try encoder.encode(library), to: url)
    }
}
