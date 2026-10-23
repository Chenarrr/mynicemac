import AppKit
import Foundation
import Observation

/// Single source of truth for the UI. Wires `NexwallCore` decisions to the AppKit layer.
@MainActor
@Observable
final class AppModel {
    var library: Library
    var preferences: Preferences
    var targets: [DisplayTarget] = []

    var renderProgress: Double = 0
    var renderLabel = ""
    var lastError: String?

    /// Every encode goes through here. Nothing is ever dropped for being second in line.
    let renders = RenderQueue()

    var isRendering: Bool { renders.isBusy }

    /// Display id → short status shown in the UI.
    var statuses: [UInt32: String] = [:]

    let controller = WallpaperController()
    private let prefsStore = PreferencesStore()
    private let libraryStore = LibraryStore()
    private let importer = ImportService()

    /// The one instance. Shortcuts actions run in the app's process and need a way in.
    private(set) static weak var shared: AppModel?

    init() {
        library = libraryStore.load()
        preferences = prefsStore.load()
        targets = WallpaperController.currentTargets()

        controller.resolve = { [weak self] target in self?.media(for: target) }
        controller.rules = preferences.rules
        controller.onStatusChange = { [weak self] in
            guard let self else { return }
            self.statuses = self.controller.statusByDisplay
        }
        // A display appeared or changed resolution: show something immediately from what we
        // already have, then quietly render the exact fit in the background.
        controller.onDisplaysChanged = { [weak self] targets in
            guard let self else { return }
            self.targets = targets
            self.fitMissingVariants(for: targets)
        }

        controller.onThermalChange = { [weak self] in self?.renders.reconsiderConcurrency() }
        renders.onBattery = { WallpaperController.powerState().onBattery }
        renders.perform = { [weak self] request, progress in
            try await self?.runRender(request, progress: progress)
        }
        renders.onProgress = { [weak self] _, value in self?.renderProgress = value }
        renders.onFinish = { [weak self] _, error in
            guard let self else { return }
            self.renderProgress = 0
            if !self.renders.isBusy { self.renderLabel = "" }
            if let error { self.lastError = self.friendlyMessage(for: error) }
        }

        pruneMissingFiles()
        if preferences.isEnabled { controller.start() }

        // Heal anything a previous run left broken, then fill in missing fits.
        Task { @MainActor in
            await discardUnplayableVariants()
            fitMissingVariants(for: targets)
        }

        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshTargets() }
        }

        // macOS already knows when it is night. Following its appearance gets sunrise,
        // sunset, schedules and manual overrides without asking for a location.
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("AppleInterfaceThemeChangedNotification"),
            object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.applyAppearance() }
        }

        restartRotation()
        Self.shared = self
    }

    // MARK: - Displays

    func refreshTargets() {
        targets = WallpaperController.currentTargets()
    }

    /// What plays on a display: the explicit choice when it has a native variant,
    /// otherwise the closest-shaped variant anywhere in the library.
    /// How this display wants its copy cut. A spanning entry overrides the per-display
    /// fit, because a slice of a panorama is not a fit choice.
    func style(for target: DisplayTarget) -> VariantStyle {
        if let spanning = preferences.spanningEntryID,
           preferences.assignments[target.id] == spanning,
           let slice = panoramaSlices[target.id] {
            return VariantStyle(span: slice)
        }
        return VariantStyle(fit: preferences.fits[target.id] ?? .fill,
                            anchor: preferences.anchors[target.id] ?? .center)
    }

    /// Recomputed from the live arrangement rather than stored: a slice saved against an
    /// old monitor layout would cut the wrong third of the frame.
    var panoramaSlices: [UInt32: PanoramaSlice] {
        PanoramaLayout.slices(for: WallpaperController.panoramaDisplays())
    }

    func media(for target: DisplayTarget) -> (url: URL, kind: MediaKind)? {
        if let assigned = preferences.assignments[target.id],
           let entry = library.entry(assigned) {
            if let exact = library.variant(of: assigned,
                                           forWidth: target.pixelWidth,
                                           height: target.pixelHeight,
                                           style: style(for: target)) {
                return (exact, entry.kind)
            }
            if let match = AssetMatcher.best(for: target, from: library.assets(of: assigned)) {
                return (match.url, entry.kind)
            }
            return nil
        }
        let all = library.entries.flatMap { library.assets(of: $0.id) }
        guard let match = AssetMatcher.best(for: target, from: all) else { return nil }
        return (match.url, match.kind)
    }

    func assignedEntry(for target: DisplayTarget) -> LibraryEntry? {
        preferences.assignments[target.id].flatMap { library.entry($0) }
    }

    func hasNativeVariant(_ entryID: UUID, for target: DisplayTarget) -> Bool {
        library.variant(of: entryID,
                        forWidth: target.pixelWidth,
                        height: target.pixelHeight,
                        style: style(for: target)) != nil
    }

    // MARK: - Enable / disable

    var isEnabled: Bool { preferences.isEnabled }

    func setEnabled(_ enabled: Bool) {
        preferences.isEnabled = enabled
        persistPreferences()
        if enabled { controller.start() } else { controller.stop() }
        statuses = controller.statusByDisplay
    }

    // MARK: - Adaptive fitting

    /// Throws away variants AVFoundation cannot open, so a bad or interrupted encode heals
    /// itself instead of leaving a black wallpaper forever.
    func discardUnplayableVariants() async {
        // Only what is about to be on a screen. Probing the whole cross-product of
        // entries and geometries put dozens of AVAsset loads on the launch path.
        let inUse = Set(library.variantsInUse(assignments: preferences.assignments,
                                              geometryKeys: Set(targets.map(\.geometryKey))))
        var repaired = false
        for entry in library.entries {
            for (geometry, url) in entry.variants where inUse.contains(url) {
                let playable = (try? await MediaProbe.isPlayable(url)) ?? false
                guard !playable else { continue }
                try? FileManager.default.removeItem(at: url)
                if let index = library.entries.firstIndex(where: { $0.id == entry.id }) {
                    library.entries[index].variants[geometry] = nil
                }
                repaired = true
            }
        }
        guard repaired else { return }
        persistAll()
        controller.rebuild()
        fitMissingVariants(for: targets)
    }

    /// Renders the exact variant for any display that lacks one, newest display first.
    ///
    /// Playback already started from the closest-shaped variant, so this is invisible
    /// catch-up work — it never blocks what the user is looking at.
    func fitMissingVariants(for targets: [DisplayTarget]) {
        // Pin down what each display is showing first, so a later import cannot change
        // the fallback out from under a screen the user has already seen.
        var pinnedSomething = false
        for target in targets where preferences.assignments[target.id] == nil {
            if let entryID = fallbackEntryID(for: target) {
                preferences.assignments[target.id] = entryID
                pinnedSomething = true
            }
        }
        if pinnedSomething { persistPreferences() }

        for target in targets {
            guard let entryID = preferences.assignments[target.id],
                  let entry = library.entry(entryID),
                  !hasNativeVariant(entryID, for: target) else { continue }
            // A display with nothing on it is what the user is looking at: jump the queue.
            requestVariant(for: entry, target: target,
                           blocking: controller.statusByDisplay[target.id] == nil)
        }
    }

    /// Asks for one display-native variant. The queue de-duplicates, so a burst of screen
    /// notifications cannot start the same encode twice.
    func requestVariant(for entry: LibraryEntry, target: DisplayTarget, blocking: Bool) {
        // Keyed by the output, style included: the same display cut two ways is two jobs.
        let key = Library.key(target.pixelWidth, target.pixelHeight, style: style(for: target))
        renders.submit(RenderRequest(
            id: RenderRequest.id(entry: entry.id, geometryKey: key),
            entryID: entry.id,
            geometryKey: key,
            displayID: target.id,
            isBlocking: blocking))
    }

    // MARK: - How a display cuts its copy

    func setFit(_ fit: RenderPlan.Fit, for target: DisplayTarget) {
        preferences.fits[target.id] = fit
        preferences.spanningEntryID = nil
        persistPreferences()
        refit(target)
    }

    func setAnchor(_ anchor: RenderPlan.Anchor, for target: DisplayTarget) {
        preferences.anchors[target.id] = anchor
        preferences.spanningEntryID = nil
        persistPreferences()
        refit(target)
    }

    /// Stretches one entry across every display, one slice each.
    func spanAcrossDisplays(entryID: UUID) {
        preferences.spanningEntryID = entryID
        for target in targets { preferences.assignments[target.id] = entryID }
        persistPreferences()
        for target in targets { refit(target) }
    }

    var isSpanning: Bool { preferences.spanningEntryID != nil }

    func stopSpanning() {
        preferences.spanningEntryID = nil
        persistPreferences()
        for target in targets { refit(target) }
    }

    private func refit(_ target: DisplayTarget) {
        guard let entryID = preferences.assignments[target.id],
              let entry = library.entry(entryID) else { return }
        if hasNativeVariant(entryID, for: target) {
            controller.sync()
        } else {
            requestVariant(for: entry, target: target, blocking: true)
        }
    }

    /// The entry the matcher would fall back to for a display with no explicit choice.
    private func fallbackEntryID(for target: DisplayTarget) -> UUID? {
        let all = library.entries.flatMap { library.assets(of: $0.id) }
        return AssetMatcher.best(for: target, from: all)?.id
    }

    // MARK: - Import

    /// Imports several files in one go — a multi-file drop is one gesture, not five.
    func importMedia(at urls: [URL]) async {
        for url in urls {
            await importMedia(at: url)
        }
    }

    /// Imports a file and immediately puts it on every display — one drop, done.
    func importMedia(at url: URL) async {
        guard let kind = MediaKind.of(url) else {
            lastError = "Wallpaper can't read that kind of file."
            return
        }

        // Same bytes as something already in the library: reuse that entry rather than
        // encoding the identical file a second time.
        let hash = try? ContentHash.of(url)
        if let hash, let existing = library.entry(matchingHash: hash) {
            assignToAllDisplays(entryID: existing.id)
            return
        }

        renderLabel = kind == .video ? "Preparing video…" : "Preparing image…"

        do {
            let probed = try await MediaProbe.probe(url)
            let entry = LibraryEntry(id: probed.id,
                                     displayName: url.deletingPathExtension().lastPathComponent,
                                     originalURL: url,
                                     kind: probed.kind,
                                     sourceWidth: probed.pixelWidth,
                                     sourceHeight: probed.pixelHeight,
                                     sourceDuration: probed.duration,
                                     sourceHash: hash)
            library.entries.append(entry)
            for target in targets { preferences.assignments[target.id] = entry.id }
            persistAll()

            // The encodes are queued rather than awaited: a second drop lands in the same
            // queue instead of being refused while this one runs.
            for target in targets {
                requestVariant(for: entry, target: target, blocking: true)
            }

            if let thumbnail = await importer.makeThumbnail(for: probed),
               let index = library.entries.firstIndex(where: { $0.id == probed.id }) {
                library.entries[index].thumbnailURL = thumbnail
                persistAll()
            }
        } catch {
            lastError = friendlyMessage(for: error)
            library.entries.removeAll { $0.originalURL == url && $0.variants.isEmpty }
        }
    }

    func assign(entryID: UUID, to target: DisplayTarget) {
        preferences.assignments[target.id] = entryID
        persistPreferences()
        controller.sync()

        guard !hasNativeVariant(entryID, for: target),
              let entry = library.entry(entryID) else { return }
        requestVariant(for: entry, target: target, blocking: true)
    }

    /// Puts one item on every display at once.
    func assignToAllDisplays(entryID: UUID) {
        for target in targets {
            assign(entryID: entryID, to: target)
        }
    }

    func clearAssignment(for target: DisplayTarget) {
        preferences.assignments[target.id] = nil
        persistPreferences()
        controller.sync()
    }

    /// Executes one queued request. The queue owns the ordering; this owns the encode.
    private func runRender(_ request: RenderRequest,
                           progress: @Sendable @escaping (Double) -> Void) async throws {
        guard let entry = library.entry(request.entryID),
              let target = targets.first(where: { $0.id == request.displayID })
                  ?? targets.first(where: { $0.geometryKey == request.geometryKey })
        else { return }   // the display went away while this waited its turn

        renderLabel = "Fitting to \(target.resolutionLabel)…"
        let asset = try await sourceAsset(for: entry)
        let variants = try await importer.makeVariants(for: asset,
                                                       targets: [target],
                                                       styles: [target.id: style(for: target)],
                                                       progress: progress)
        for (rendered, variantStyle, output) in variants {
            library.addVariant(output, to: entry.id,
                               width: rendered.pixelWidth, height: rendered.pixelHeight,
                               style: variantStyle)
        }
        persistAll()
        controller.sync()
    }

    /// Geometry recorded at import, so a re-fit does not re-probe the file it already
    /// measured. Falls back to probing for entries written before those fields existed.
    private func sourceAsset(for entry: LibraryEntry) async throws -> MediaAsset {
        guard entry.sourceWidth > 0, entry.sourceHeight > 0 else {
            let probed = try await MediaProbe.probe(entry.originalURL)
            return MediaAsset(id: entry.id, url: entry.originalURL, kind: entry.kind,
                              pixelWidth: probed.pixelWidth, pixelHeight: probed.pixelHeight,
                              duration: probed.duration, codec: probed.codec)
        }
        return MediaAsset(id: entry.id, url: entry.originalURL, kind: entry.kind,
                          pixelWidth: entry.sourceWidth, pixelHeight: entry.sourceHeight,
                          duration: entry.sourceDuration, codec: "source")
    }

    // MARK: - Rotation

    private var rotationTask: Task<Void, Never>?

    func updateRotation(_ settings: RotationSettings) {
        preferences.rotation = settings
        persistPreferences()
        restartRotation()
    }

    /// One timer for every display. Rotation is a background nicety — it never preempts
    /// what the user just chose, it only moves on when the interval elapses.
    private func restartRotation() {
        rotationTask?.cancel()
        guard preferences.rotation.isActive else { return }
        let interval = preferences.rotation.interval
        rotationTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(interval))
                guard !Task.isCancelled else { return }
                self?.rotateNow()
            }
        }
    }

    /// Advances every display to the next wallpaper in the library.
    func rotateNow() {
        let ids = library.entries.map(\.id)
        guard ids.count > 1 else { return }
        for target in targets {
            guard let next = Rotation.next(after: preferences.assignments[target.id],
                                           in: ids,
                                           settings: preferences.rotation) else { continue }
            assign(entryID: next, to: target)
        }
    }

    // MARK: - Light and dark pairs

    func setAppearanceHalf(_ entryID: UUID, isDark: Bool, for target: DisplayTarget) {
        var pair = preferences.appearancePairs[target.id] ?? AppearancePair()
        if isDark { pair.dark = entryID } else { pair.light = entryID }
        preferences.appearancePairs[target.id] = pair
        persistPreferences()
        applyAppearance()
    }

    func clearAppearancePair(for target: DisplayTarget) {
        preferences.appearancePairs[target.id] = nil
        persistPreferences()
    }

    /// Puts the matching half of every pair on screen. Called on launch and whenever
    /// macOS switches between light and dark.
    func applyAppearance() {
        let isDark = NSApp.effectiveAppearance
            .bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        for target in targets {
            guard let pair = preferences.appearancePairs[target.id],
                  let entryID = Appearance.entry(for: pair, isDark: isDark),
                  preferences.assignments[target.id] != entryID else { continue }
            assign(entryID: entryID, to: target)
        }
    }

    // MARK: - First run

    var needsOnboarding: Bool { !preferences.hasSeenOnboarding }

    func markOnboardingSeen() {
        preferences.hasSeenOnboarding = true
        persistPreferences()
    }

    // MARK: - Tags

    func setTags(_ tags: [String], on entry: LibraryEntry) {
        guard let index = library.entries.firstIndex(where: { $0.id == entry.id }) else { return }
        library.entries[index].tags = tags
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        persistAll()
    }

    // MARK: - Library maintenance

    func remove(_ entry: LibraryEntry) {
        for url in entry.variants.values {
            try? FileManager.default.removeItem(at: url)
        }
        if let thumbnail = entry.thumbnailURL {
            try? FileManager.default.removeItem(at: thumbnail)
        }
        library.remove(entry.id)
        for (displayID, assigned) in preferences.assignments where assigned == entry.id {
            preferences.assignments[displayID] = nil
        }
        persistAll()
        controller.rebuild()
    }

    func rename(_ entry: LibraryEntry, to name: String) {
        guard let index = library.entries.firstIndex(where: { $0.id == entry.id }),
              !name.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        library.entries[index].displayName = name
        persistAll()
    }

    /// A redacted snapshot for a bug report.
    func diagnostics() -> DiagnosticsReport {
        DiagnosticsReport(
            version: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—",
            systemVersion: ProcessInfo.processInfo.operatingSystemVersionString,
            displays: targets,
            entryCount: library.entries.count,
            variantCount: library.entries.reduce(0) { $0 + $1.variants.count },
            variantBytes: Int64(totalVariantBytes()),
            rules: preferences.rules,
            lockScreenReplacements: AerialStore().replacedEntryIDs().count)
    }

    func totalVariantBytes() -> Int {
        library.entries
            .flatMap { $0.variants.values }
            .compactMap {
                try? FileManager.default.attributesOfItem(atPath: $0.path)[.size] as? Int
            }
            .reduce(0, +)
    }

    /// Drops entries whose files the user has deleted or moved.
    private func pruneMissingFiles() {
        let missing = library.entries.filter { entry in
            !FileManager.default.fileExists(atPath: entry.originalURL.path)
                && entry.variants.values.allSatisfy {
                    !FileManager.default.fileExists(atPath: $0.path)
                }
        }
        guard !missing.isEmpty else { return }
        for entry in missing { library.remove(entry.id) }
        try? libraryStore.save(library)
    }

    // MARK: - Rules

    func updateRules(_ rules: PlaybackRules) {
        preferences.rules = rules
        controller.apply(rules: rules)
        persistPreferences()
    }

    /// Remembers which aerial slot the lock screen video went into.
    func setLockScreenSlot(_ id: String?) {
        preferences.lockScreenEntryID = id
        persistPreferences()
    }

    // MARK: - Persistence

    private func persistPreferences() {
        do { try prefsStore.save(preferences) } catch { lastError = friendlyMessage(for: error) }
    }

    private func persistAll() {
        persistPreferences()
        do { try libraryStore.save(library) } catch { lastError = friendlyMessage(for: error) }
    }

    private func friendlyMessage(for error: Error) -> String {
        switch error {
        case MediaProbeError.noVideoTrack:
            return "That file has no video Wallpaper can read."
        case MediaProbeError.unreadableImage:
            return "That image couldn't be read."
        case MediaProbeError.unsupportedFile:
            return "Wallpaper can't read that kind of file."
        case TranscodeError.noVideoTrack:
            return "That file has no video Wallpaper can read."
        case let TranscodeError.writerFailed(detail):
            return "Encoding failed: \(detail)"
        case let TranscodeError.readerFailed(detail):
            return "Reading the video failed: \(detail)"
        case TranscodeError.pixelBufferPoolUnavailable:
            return "The encoder ran out of buffers. Try again."
        case StillRenderError.unreadableImage:
            return "That image couldn't be read."
        case StillRenderError.encodeFailed:
            return "Saving the fitted image failed."
        case AerialStoreError.noDownloadedVideo:
            return "That aerial isn't downloaded yet."
        case AerialStoreError.missingBackup:
            return "No backup exists — nothing to restore."
        case AerialStoreError.manifestUnavailable:
            return "No Apple aerials are downloaded yet."
        default:
            return error.localizedDescription
        }
    }
}
