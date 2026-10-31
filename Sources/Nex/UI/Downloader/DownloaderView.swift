import AppKit
import QuickLookThumbnailing
import SwiftUI
import UniformTypeIdentifiers

/// Downloader: paste or drop a page link, pick the quality, and the video or
/// its sound lands in the save folder. The same view sits in the panel and in
/// Settings.
///
/// ponytail: English only, like the rest of what this fork adds.
struct DownloaderView: View {
    @ObservedObject private var downloader = VideoDownloader.shared
    @AppStorage(DefaultsKey.videoDownloadFormat) private var formatRaw = VideoDownloadFormat.best.rawValue
    @State private var link = ""
    @State private var targeted = false

    private var page: URL? {
        let trimmed = link.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme), url.host != nil else { return nil }
        return url
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if downloader.isInstalled || downloader.state == .installing {
                HStack(spacing: 8) {
                    linkField
                    primaryButton
                }
                HStack(spacing: 10) {
                    NexSegmented(options: VideoDownloadFormat.allCases.map { ($0.rawValue, $0.title) }, selection: $formatRaw)
                        .fixedSize()
                        .disabled(downloader.isBusy)
                    Spacer(minLength: 8)
                    Button { NSWorkspace.shared.open(VideoDownloader.folder) } label: {
                        Label(VideoDownloader.folder.lastPathComponent, systemImage: "folder")
                            .font(.nex(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.nexPress)
                    .help("Open the save folder")
                }
                status
            } else {
                installCard
            }
            if !downloader.recent.isEmpty { recentList }
        }
        .animation(.smooth(duration: 0.25), value: downloader.state)
        .animation(.smooth(duration: 0.25), value: downloader.recent)
        .onAppear(perform: fillFromClipboard)
    }

    private var linkField: some View {
        HStack(spacing: 7) {
            Image(systemName: "link")
                .font(.nex(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
            TextField("Paste or drop a link", text: $link)
                .textFieldStyle(.plain)
                .font(.nex(size: 13))
                .onSubmit(start)
            if !link.isEmpty {
                Button { link = ""; downloader.reset() } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                }
                .buttonStyle(.nexPress)
                .help("Clear")
                .accessibilityLabel("Clear")
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.06)))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
            .strokeBorder(targeted ? Color.accentColor : .clear, lineWidth: 2))
        .onDrop(of: [.url, .plainText], isTargeted: $targeted) { providers in
            guard let provider = providers.first else { return false }
            _ = provider.loadObject(ofClass: NSString.self) { text, _ in
                guard let text = text as? String else { return }
                DispatchQueue.main.async { link = text }
            }
            return true
        }
    }

    private var primaryButton: some View {
        Button {
            downloader.isBusy ? downloader.cancel() : start()
        } label: {
            Text(downloader.isBusy ? "Cancel" : "Download")
                .frame(minWidth: 70)
        }
        .buttonStyle(.borderedProminent)
        .tint(downloader.isBusy ? .gray : .accentColor)
        .keyboardShortcut(.defaultAction)
        .disabled(!downloader.isBusy && page == nil)
    }

    private var installCard: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "arrow.down.circle")
                .font(.nex(size: 22, weight: .light))
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 6) {
                Text("Install the download engine")
                    .font(.nex(size: 13, weight: .semibold))
                Text("yt-dlp, open source. Through Homebrew when you have it.")
                    .font(.nex(size: 11))
                    .foregroundStyle(.secondary)
                if case let .failed(reason) = downloader.state {
                    Text(reason).font(.nex(size: 11)).foregroundStyle(.orange)
                }
            }
            Spacer(minLength: 8)
            Button("Install") { downloader.install() }
                .buttonStyle(.borderedProminent)
        }
    }

    @ViewBuilder
    private var status: some View {
        switch downloader.state {
        case .idle, .done:
            EmptyView()
        case .installing:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Updating the engine").font(.nex(size: 11)).foregroundStyle(.secondary)
            }
        case let .downloading(fraction, title, detail):
            VStack(alignment: .leading, spacing: 5) {
                ProgressView(value: fraction).progressViewStyle(.linear)
                HStack(spacing: 6) {
                    Text(title.isEmpty ? "Starting" : title)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 8)
                    Text(detail.isEmpty ? "\(Int(fraction * 100))%" : "\(Int(fraction * 100))% · \(detail)")
                        .monospacedDigit()
                        .contentTransition(.numericText())
                }
                .font(.nex(size: 11))
                .foregroundStyle(.secondary)
            }
            .transition(.opacity)
        case let .failed(reason):
            Label(reason, systemImage: "exclamationmark.triangle.fill")
                .font(.nex(size: 11))
                .foregroundStyle(.orange)
                .lineLimit(3)
        }
    }

    private var recentList: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Recent")
                    .font(.nex(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Clear") { downloader.forgetRecent() }
                    .buttonStyle(.plain)
                    .font(.nex(size: 11))
                    .foregroundStyle(.secondary)
            }
            VStack(spacing: 0) {
                ForEach(downloader.recent, id: \.self) { file in
                    DownloaderRecentRow(file: file)
                    if file != downloader.recent.last { Divider().padding(.leading, 62) }
                }
            }
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.04)))
        }
    }

    private func fillFromClipboard() {
        guard link.isEmpty, !downloader.isBusy,
              let copied = NSPasteboard.general.string(forType: .string)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
              copied.hasPrefix("http"), !copied.contains("\n") else { return }
        link = copied
    }

    private func start() {
        guard let page else { return }
        downloader.download(page, format: VideoDownloadFormat(rawValue: formatRaw) ?? .best)
    }
}

/// One saved file: a frame of it, its name and size. A click opens it; the
/// magnifier, shown on hover, finds it in Finder.
private struct DownloaderRecentRow: View {
    let file: URL
    @State private var thumbnail: NSImage?
    @State private var hovered = false

    private var size: String {
        let bytes = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        return ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    var body: some View {
        HStack(spacing: 10) {
            Group {
                if let thumbnail {
                    Image(nsImage: thumbnail).resizable().aspectRatio(contentMode: .fill)
                } else {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: file.path)).resizable().scaledToFit().padding(4)
                }
            }
            .frame(width: 44, height: 28)
            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text(file.deletingPathExtension().lastPathComponent)
                    .font(.nex(size: 12))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text("\(file.pathExtension.uppercased()) · \(size)")
                    .font(.nex(size: 10))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            Button { NSWorkspace.shared.activateFileViewerSelecting([file]) } label: {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            }
            .buttonStyle(.nexPress)
            .opacity(hovered ? 1 : 0)
            .help("Show in Finder")
            .accessibilityLabel("Show \(file.lastPathComponent) in Finder")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .onTapGesture { NSWorkspace.shared.open(file) }
        .onHover { hovered = $0 }
        .help("Open")
        .task(id: file) {
            let request = QLThumbnailGenerator.Request(fileAt: file, size: CGSize(width: 88, height: 56),
                                                       scale: 2, representationTypes: .thumbnail)
            thumbnail = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).nsImage
        }
    }
}

/// The panel's Downloader: the same view under a title and a close button.
struct PanelDownloaderView: View {
    var onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Label("Downloader", systemImage: "arrow.down.circle")
                    .font(.nex(size: 12, weight: .semibold))
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.nex(size: 14))
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.nexPress)
                .help("Close")
            }
            DownloaderView()
        }
        .onAppear { PanelInteractionState.shared.viewKeepsPopoverOpen = true }
        .onDisappear { PanelInteractionState.shared.viewKeepsPopoverOpen = false }
    }
}

/// Settings › Downloader.
struct DownloaderSettings: View {
    @ObservedObject private var downloader = VideoDownloader.shared
    @AppStorage(DefaultsKey.downloaderFolder) private var folderPath = ""

    var body: some View {
        NexSettingsPage(title: "Downloader", subtitle: "Save a video, or just its sound, from a page link") {
            NexSettingsGroup {
                DownloaderView().padding(14)
            }
            NexSettingsGroup("Options") {
                NexSettingsRow("Save to", icon: "folder", subtitle: VideoDownloader.folder.path) {
                    HStack(spacing: 6) {
                        if !folderPath.isEmpty {
                            Button("Downloads") { folderPath = "" }
                        }
                        Button("Change…", action: chooseFolder)
                    }
                }
                NexSettingsRow("Engine", icon: "shippingbox",
                               subtitle: downloader.isInstalled ? "yt-dlp \(downloader.engineVersion ?? "")" : "Not installed") {
                    Button(downloader.isInstalled ? "Update" : "Install") {
                        downloader.isInstalled ? downloader.update() : downloader.install()
                    }
                    .disabled(downloader.isBusy)
                }
            }
            Text("Videos come as H.264 MP4, which plays everywhere on a Mac. Download only what you have the right to keep.")
                .font(.nex(size: 11))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)
        }
        .onAppear { downloader.readVersion() }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = VideoDownloader.folder
        if panel.runModal() == .OK, let url = panel.url { folderPath = url.path }
    }
}
