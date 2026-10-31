import SwiftUI

/// Media tools › Download: paste a page link, pick video or sound, and the
/// file lands in Downloads.
///
/// ponytail: English only, like the rest of what this fork adds.
struct VideoDownloaderPane: View {
    @ObservedObject private var downloader = VideoDownloader.shared
    @AppStorage(DefaultsKey.videoDownloadFormat) private var formatRaw = VideoDownloadFormat.best.rawValue
    @State private var link = ""

    private var page: URL? {
        let trimmed = link.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme), url.host != nil else { return nil }
        return url
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "link").foregroundStyle(.secondary)
                    TextField("Paste a video page link", text: $link)
                        .textFieldStyle(.plain)
                        .font(.nex(size: 13))
                        .onSubmit(start)
                }
                NexSegmented(options: VideoDownloadFormat.allCases.map { ($0.rawValue, $0.title) }, selection: $formatRaw)
            }
            .panelCard()

            HStack(spacing: 10) {
                if downloader.isInstalled {
                    Button(downloader.isBusy ? "Cancel" : "Download") {
                        downloader.isBusy ? downloader.cancel() : start()
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!downloader.isBusy && page == nil)
                } else {
                    Button("Install the Downloader") { downloader.install() }
                        .disabled(downloader.isBusy)
                    Text("yt-dlp, the open-source engine, through Homebrew when you have it")
                        .font(.nex(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }

            status
            Text("Download only what you have the right to keep.")
                .font(.nex(size: 10))
                .foregroundStyle(.secondary)
        }
        .onAppear {
            if link.isEmpty, let copied = NSPasteboard.general.string(forType: .string),
               copied.hasPrefix("http"), !copied.contains("\n") {
                link = copied
            }
        }
    }

    @ViewBuilder
    private var status: some View {
        switch downloader.state {
        case .idle:
            EmptyView()
        case .installing:
            ProgressView("Installing…").controlSize(.small)
        case let .downloading(fraction, title):
            VStack(alignment: .leading, spacing: 6) {
                Text(title.isEmpty ? "Starting…" : title)
                    .font(.nex(size: 12, weight: .medium))
                    .lineLimit(1)
                ProgressView(value: fraction)
                Text("\(Int(fraction * 100))%")
                    .font(.nex(size: 11).monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .panelCard()
        case let .done(file):
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                Text(file.lastPathComponent).font(.nex(size: 12)).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 4)
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([file]) }
            }
            .panelCard()
        case let .failed(reason):
            Label(reason, systemImage: "exclamationmark.triangle.fill")
                .font(.nex(size: 11))
                .foregroundStyle(.orange)
        }
    }

    private func start() {
        guard let page else { return }
        downloader.download(page, format: VideoDownloadFormat(rawValue: formatRaw) ?? .best)
    }
}
