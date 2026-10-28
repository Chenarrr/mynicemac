import AppKit
import SwiftUI

extension StorageToolsStrings {
    static var current: StorageToolsStrings { localized(L10n.shared.language) }
}

private var t: StorageToolsStrings { .current }

private func bytes(_ value: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: value, countStyle: .file)
}

private func home(_ url: URL) -> String {
    url.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")
}

/// Disk tool: biggest items first, click a folder to open it.
struct DiskToolView: View {
    @ObservedObject private var disk = DiskAnalyzer.shared
    @State private var pending: DiskAnalyzer.Entry?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button { disk.goUp() } label: { Image(systemName: "chevron.up") }
                    .disabled(!disk.canGoUp || disk.scanning)
                    .help(t.text(.upOne))
                Text(home(disk.folder)).font(.headline).lineLimit(1).truncationMode(.head)
                Spacer()
                if disk.scanning { ProgressView().controlSize(.small) }
                else { Text(bytes(disk.total)).foregroundStyle(.secondary).monospacedDigit() }
                Button(t.text(.home)) { disk.scan(URL(fileURLWithPath: NSHomeDirectory())) }
                Button(t.text(.rescan)) { disk.scan() }.disabled(disk.scanning)
            }
            .padding(.horizontal, 24).padding(.vertical, 12)
            Divider()
            List(disk.entries) { entry in
                HStack(spacing: 10) {
                    Image(systemName: entry.isDirectory ? "folder.fill" : "doc")
                        .foregroundStyle(entry.isDirectory ? Theme.accent : .secondary)
                        .frame(width: 20)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(entry.name).lineLimit(1)
                        GeometryReader { geo in
                            Capsule().fill(Theme.accent.opacity(0.35))
                                .frame(width: geo.size.width * CGFloat(Double(entry.size) / Double(max(disk.largest, 1))),
                                       height: 4)
                        }.frame(height: 4)
                    }
                    Text(bytes(entry.size)).monospacedDigit().foregroundStyle(.secondary)
                        .frame(width: 80, alignment: .trailing)
                    Button { disk.reveal(entry) } label: { Image(systemName: "magnifyingglass") }
                        .buttonStyle(.borderless).help(t.text(.showInFinder))
                    Button { pending = entry } label: { Image(systemName: "trash") }
                        .buttonStyle(.borderless).help(t.text(.moveToTrash))
                }
                .contentShape(Rectangle())
                .accessibilityAddTraits(.isButton)
                .onTapGesture { if entry.isDirectory { disk.scan(entry.url) } }
            }
            .overlay { if disk.entries.isEmpty && !disk.scanning { Text(t.text(.empty)).foregroundStyle(.secondary) } }
        }
        .onAppear { if disk.entries.isEmpty && !disk.scanning { disk.scan() } }
        .confirmationDialog(t.text(.trashPrompt, name: pending?.name ?? ""),
                            isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                            presenting: pending) { entry in
            Button(t.text(.moveToTrash), role: .destructive) { disk.trash(entry) }
        } message: { entry in
            Text(t.text(.trashMessage, size: bytes(entry.size)))
        }
    }
}

/// Projects tool: rebuildable folders across your code folders.
struct ProjectsToolView: View {
    @ObservedObject private var purger = ProjectPurger.shared
    @State private var confirm = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(purger.roots.isEmpty ? t.text(.noFolders)
                     : purger.roots.map { home($0) }.joined(separator: "  "))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                Spacer()
                Button(t.text(.addFolder)) { chooseFolder() }
            }
            .padding(.horizontal, 24).padding(.vertical, 12)
            Divider()
            switch purger.phase {
            case .idle:
                centered(t.text(.projectsIntro),
                         button: t.text(.scan)) { purger.scan() }
            case .scanning:
                VStack(spacing: 10) { ProgressView(); Text(t.text(.scanning)).foregroundStyle(.secondary) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .results:
                if purger.items.isEmpty {
                    centered(t.text(.nothingToClean), button: t.text(.rescan)) { purger.scan() }
                } else {
                    List(purger.items) { item in
                        HStack(spacing: 10) {
                            Toggle("", isOn: Binding(get: { item.include },
                                                     set: { purger.setInclude($0, for: item.id) }))
                                .labelsHidden()
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(item.project)/\(item.name)").lineLimit(1)
                                Text(home(item.url) + (item.include ? "" : "  ·  " + t.text(.usedRecently)))
                                    .font(.caption).foregroundStyle(.secondary)
                                    .lineLimit(1).truncationMode(.middle)
                            }
                            Spacer()
                            Text(bytes(item.size)).monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                    Divider()
                    HStack {
                        Text(t.text(.selectedLine, n: purger.selectedCount, size: bytes(purger.selectedSize)))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button(t.text(.rescan)) { purger.scan() }
                        Button(t.text(.moveToTrash)) { confirm = true }
                            .buttonStyle(.borderedProminent).disabled(purger.selectedCount == 0)
                    }.padding(.horizontal, 24).padding(.vertical, 12)
                }
            case .cleaning:
                VStack(spacing: 10) { ProgressView(); Text(t.text(.movingToTrash)).foregroundStyle(.secondary) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case let .done(freed, failed):
                centered(t.text(.freed, size: bytes(freed)) + (failed > 0 ? " · " + t.text(.failedSuffix, n: failed) : "")
                         + ". " + t.text(.reinstallHint),
                         button: t.text(.done)) { purger.reset() }
            }
        }
        .confirmationDialog(t.text(.projectsConfirm, n: purger.selectedCount), isPresented: $confirm) {
            Button(t.text(.moveToTrash), role: .destructive) { purger.cleanSelected() }
        } message: {
            Text(t.text(.projectsMessage, size: bytes(purger.selectedSize)))
        }
    }

    private func centered(_ text: String, button: String, action: @escaping () -> Void) -> some View {
        VStack(spacing: 14) {
            Text(text).multilineTextAlignment(.center).foregroundStyle(.secondary).frame(maxWidth: 360)
            Button(button, action: action).buttonStyle(.borderedProminent)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = t.text(.addFolder).replacingOccurrences(of: "…", with: "")
        if panel.runModal() == .OK, let url = panel.url { purger.addRoot(url) }
    }
}

/// Installers tool: leftover .dmg and .pkg files.
struct InstallersToolView: View {
    @ObservedObject private var cleaner = InstallerCleaner.shared
    @State private var confirm = false

    var body: some View {
        VStack(spacing: 0) {
            switch cleaner.phase {
            case .idle:
                centered(t.text(.installersIntro), button: t.text(.scan)) { cleaner.scan() }
            case .scanning:
                VStack(spacing: 10) { ProgressView(); Text(t.text(.scanning)).foregroundStyle(.secondary) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .results:
                if cleaner.items.isEmpty {
                    centered(t.text(.noInstallers), button: t.text(.rescan)) { cleaner.scan() }
                } else {
                    List(cleaner.items) { item in
                        HStack(spacing: 10) {
                            Toggle("", isOn: Binding(get: { item.include },
                                                     set: { cleaner.setInclude($0, for: item.id) }))
                                .labelsHidden()
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name).lineLimit(1).truncationMode(.middle)
                                Text(home(item.url) + (item.include ? "" : "  ·  " + t.text(.addedRecently)))
                                    .font(.caption).foregroundStyle(.secondary)
                                    .lineLimit(1).truncationMode(.middle)
                            }
                            Spacer()
                            Text(bytes(item.size)).monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                    Divider()
                    HStack {
                        Text(t.text(.selectedLine, n: cleaner.selectedCount, size: bytes(cleaner.selectedSize)))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button(t.text(.rescan)) { cleaner.scan() }
                        Button(t.text(.moveToTrash)) { confirm = true }
                            .buttonStyle(.borderedProminent).disabled(cleaner.selectedCount == 0)
                    }.padding(.horizontal, 24).padding(.vertical, 12)
                }
            case .cleaning:
                VStack(spacing: 10) { ProgressView(); Text(t.text(.movingToTrash)).foregroundStyle(.secondary) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case let .done(freed, failed):
                centered(t.text(.freed, size: bytes(freed)) + (failed > 0 ? " · " + t.text(.failedSuffix, n: failed) : ""),
                         button: t.text(.done)) { cleaner.reset() }
            }
        }
        .confirmationDialog(t.text(.installersConfirm, n: cleaner.selectedCount), isPresented: $confirm) {
            Button(t.text(.moveToTrash), role: .destructive) { cleaner.cleanSelected() }
        } message: {
            Text(t.text(.installersMessage, size: bytes(cleaner.selectedSize)))
        }
    }

    private func centered(_ text: String, button: String, action: @escaping () -> Void) -> some View {
        VStack(spacing: 14) {
            Text(text).multilineTextAlignment(.center).foregroundStyle(.secondary).frame(maxWidth: 360)
            Button(button, action: action).buttonStyle(.borderedProminent)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Optimize tool: pick tasks, run, see each result.
struct OptimizeToolView: View {
    @ObservedObject private var optimizer = SystemOptimizer.shared
    @State private var selected = Set(SystemOptimizer.Job.allCases.filter { $0 != .restartDock && $0 != .restartFinder })
    @State private var touchID = TouchIDSudo.enabled
    @State private var touchError: String?

    var body: some View {
        VStack(spacing: 0) {
            List(SystemOptimizer.Job.allCases) { job in
                HStack(spacing: 12) {
                    Toggle("", isOn: Binding(get: { selected.contains(job) },
                                             set: { if $0 { selected.insert(job) } else { selected.remove(job) } }))
                        .labelsHidden().disabled(optimizer.running)
                    Image(systemName: job.symbol).frame(width: 22).foregroundStyle(Theme.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(job.title(t))
                        Text(job.detail(t)).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    switch optimizer.outcome(job) {
                    case .pending: EmptyView()
                    case .running: ProgressView().controlSize(.small)
                    case let .ok(text): Label(text, systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    case let .failed(text): Label(text, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    }
                }
            }
            if TouchIDSudo.supported {
                Divider()
                HStack {
                    Image(systemName: "touchid").foregroundStyle(Theme.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(t.text(.touchTitle))
                        Text(touchError ?? t.text(.touchCaption))
                            .font(.caption).foregroundStyle(touchError == nil ? Color.secondary : Color.orange)
                    }
                    Spacer()
                    Toggle("", isOn: Binding(get: { touchID }, set: { on in
                        touchError = TouchIDSudo.set(on)
                        touchID = TouchIDSudo.enabled
                    })).labelsHidden()
                }.padding(.horizontal, 24).padding(.vertical, 10)
            }
            Divider()
            HStack {
                Text(t.text(.noAdmin)).foregroundStyle(.secondary)
                Spacer()
                Button(t.text(.runTasks, n: selected.count)) {
                    optimizer.run(SystemOptimizer.Job.allCases.filter(selected.contains))
                }
                .buttonStyle(.borderedProminent).disabled(selected.isEmpty || optimizer.running)
            }.padding(.horizontal, 24).padding(.vertical, 12)
        }
    }
}
