import AppKit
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
                linkField
                NexSegmented(options: VideoDownloadFormat.allCases.map { ($0.rawValue, $0.title) }, selection: $formatRaw)
                    .disabled(downloader.isBusy)
                primaryButton
                status
            } else {
                installCard
            }
            if !downloader.recent.isEmpty { recentList }
            Text("Saves to \(VideoDownloader.folder.lastPathComponent). Download only what you have the right to keep.")
                .font(.nex(size: 10))
                .foregroundStyle(.secondary)
        }
        .onAppear(perform: fillFromClipboard)
    }

    private var linkField: some View {
        HStack(spacing: 8) {
            Image(systemName: page == nil ? "link" : "checkmark.circle.fill")
                .foregroundStyle(page == nil ? Color.secondary : Color.green)
                .font(.nex(size: 13, weight: .medium))
            TextField("Paste or drop a video link", text: $link)
                .textFieldStyle(.plain)
                .font(.nex(size: 13))
                .onSubmit(start)
            if link.isEmpty {
                Button { link = NSPasteboard.general.string(forType: .string) ?? "" } label: {
                    Image(systemName: "doc.on.clipboard")
                }
                .buttonStyle(.nexPress)
                .help("Paste")
                .accessibilityLabel("Paste")
            } else {
                Button { link = ""; downloader.reset() } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.nexPress)
                .help("Clear")
                .accessibilityLabel("Clear")
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 38)
        .background(RoundedRectangle(cornerRadius: NexRadius.scaled(10), style: .continuous)
            .fill(Color.primary.opacity(0.06)))
        .overlay(RoundedRectangle(cornerRadius: NexRadius.scaled(10), style: .continuous)
            .strokeBorder(targeted ? Theme.accent : Color.primary.opacity(0.08), lineWidth: targeted ? 2 : 1))
        .overlay(alignment: .bottomLeading) {
            if let host = page?.host {
                Text(host.replacingOccurrences(of: "www.", with: ""))
                    .font(.nex(size: 10))
                    .foregroundStyle(.secondary)
                    .offset(x: 34, y: 14)
            }
        }
        .padding(.bottom, page == nil ? 0 : 8)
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
            Label(downloader.isBusy ? "Cancel" : "Download",
                  systemImage: downloader.isBusy ? "stop.fill" : "arrow.down")
                .font(.nex(size: 13, weight: .semibold))
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .tint(downloader.isBusy ? .secondary : Theme.accent)
        .keyboardShortcut(.defaultAction)
        .disabled(!downloader.isBusy && page == nil)
    }

    private var installCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("One step first", systemImage: "shippingbox")
                .font(.nex(size: 13, weight: .semibold))
            Text("The downloader runs on yt-dlp, the open-source engine. Nex installs it through Homebrew when you have it.")
                .font(.nex(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Install") { downloader.install() }
                .buttonStyle(.borderedProminent)
                .tint(Theme.accent)
            if case let .failed(reason) = downloader.state {
                Label(reason, systemImage: "exclamationmark.triangle.fill")
                    .font(.nex(size: 11))
                    .foregroundStyle(.orange)
            }
        }
        .panelCard()
    }

    @ViewBuilder
    private var status: some View {
        switch downloader.state {
        case .idle:
            EmptyView()
        case .installing:
            ProgressView("Updating the engine…").controlSize(.small)
        case let .downloading(fraction, title):
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(title.isEmpty ? "Starting…" : title)
                        .font(.nex(size: 12, weight: .medium))
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Text("\(Int(fraction * 100))%")
                        .font(.nex(size: 12, weight: .semibold).monospacedDigit())
                        .contentTransition(.numericText())
                }
                ProgressView(value: fraction)
            }
            .panelCard()
        case .done:
            EmptyView()
        case let .failed(reason):
            Label(reason, systemImage: "exclamationmark.triangle.fill")
                .font(.nex(size: 11))
                .foregroundStyle(.orange)
                .lineLimit(3)
        }
    }

    private var recentList: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Recent")
                    .font(.nex(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Clear") { downloader.forgetRecent() }
                    .buttonStyle(.link)
                    .font(.nex(size: 11))
            }
            ForEach(downloader.recent, id: \.self) { file in
                DownloaderRecentRow(file: file, fresh: downloader.state == .done(file))
            }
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

/// One saved file: its icon and name open it, the magnifier shows it.
private struct DownloaderRecentRow: View {
    let file: URL
    let fresh: Bool

    var body: some View {
        HStack(spacing: 8) {
            Button { NSWorkspace.shared.open(file) } label: {
                HStack(spacing: 8) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: file.path))
                        .resizable()
                        .frame(width: 22, height: 22)
                    Text(file.deletingPathExtension().lastPathComponent)
                        .font(.nex(size: 12))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if fresh {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.nex(size: 11))
                            .foregroundStyle(.green)
                    }
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.nexPress)
            .help("Open")
            Button { NSWorkspace.shared.activateFileViewerSelecting([file]) } label: {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            }
            .buttonStyle(.nexPress)
            .help("Show in Finder")
            .accessibilityLabel("Show \(file.lastPathComponent) in Finder")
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
