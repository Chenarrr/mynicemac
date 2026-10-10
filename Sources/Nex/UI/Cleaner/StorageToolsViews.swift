import AppKit
import SwiftUI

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
                    .help("Up one folder")
                Text(home(disk.folder)).font(.headline).lineLimit(1).truncationMode(.head)
                Spacer()
                if disk.scanning { ProgressView().controlSize(.small) }
                else { Text(bytes(disk.total)).foregroundStyle(.secondary).monospacedDigit() }
                Button("Home") { disk.scan(URL(fileURLWithPath: NSHomeDirectory())) }
                Button("Rescan") { disk.scan() }.disabled(disk.scanning)
            }
            .padding(.horizontal, 24).padding(.vertical, 12)
            Divider()
            List(disk.entries) { entry in
                HStack(spacing: 10) {
                    Image(systemName: entry.isDirectory ? "folder.fill" : "doc")
                        .foregroundStyle(entry.isDirectory ? Color.accentColor : .secondary)
                        .frame(width: 20)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(entry.name).lineLimit(1)
                        GeometryReader { geo in
                            Capsule().fill(Color.accentColor.opacity(0.35))
                                .frame(width: geo.size.width * CGFloat(Double(entry.size) / Double(max(disk.largest, 1))),
                                       height: 4)
                        }.frame(height: 4)
                    }
                    Text(bytes(entry.size)).monospacedDigit().foregroundStyle(.secondary)
                        .frame(width: 80, alignment: .trailing)
                    Button { disk.reveal(entry) } label: { Image(systemName: "magnifyingglass") }
                        .buttonStyle(.borderless).help("Show in Finder")
                    Button { pending = entry } label: { Image(systemName: "trash") }
                        .buttonStyle(.borderless).help("Move to Trash")
                }
                .contentShape(Rectangle())
                .onTapGesture { if entry.isDirectory { disk.scan(entry.url) } }
            }
            .overlay { if disk.entries.isEmpty && !disk.scanning { Text("Empty").foregroundStyle(.secondary) } }
        }
        .onAppear { if disk.entries.isEmpty && !disk.scanning { disk.scan() } }
        .confirmationDialog("Move \(pending?.name ?? "") to the Trash?",
                            isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                            presenting: pending) { entry in
            Button("Move to Trash", role: .destructive) { disk.trash(entry) }
        } message: { entry in
            Text("\(bytes(entry.size)). You can put it back from the Trash.")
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
                Text(purger.roots.isEmpty ? "No code folders found. Add one."
                     : purger.roots.map { home($0) }.joined(separator: "  "))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                Spacer()
                Button("Add folder…") { chooseFolder() }
            }
            .padding(.horizontal, 24).padding(.vertical, 12)
            Divider()
            switch purger.phase {
            case .idle:
                centered("Find node_modules, target, Pods and other folders your projects rebuild.",
                         button: "Scan") { purger.scan() }
            case .scanning:
                VStack(spacing: 10) { ProgressView(); Text("Scanning…").foregroundStyle(.secondary) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .results:
                if purger.items.isEmpty {
                    centered("Nothing to clean.", button: "Rescan") { purger.scan() }
                } else {
                    List(purger.items) { item in
                        HStack(spacing: 10) {
                            Toggle("", isOn: Binding(get: { item.include },
                                                     set: { purger.setInclude($0, for: item.id) }))
                                .labelsHidden()
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(item.project)/\(item.name)").lineLimit(1)
                                Text(home(item.url) + (item.include ? "" : "  ·  used in the last 7 days"))
                                    .font(.caption).foregroundStyle(.secondary)
                                    .lineLimit(1).truncationMode(.middle)
                            }
                            Spacer()
                            Text(bytes(item.size)).monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                    Divider()
                    HStack {
                        Text("\(purger.selectedCount) selected · \(bytes(purger.selectedSize))")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Rescan") { purger.scan() }
                        Button("Move to Trash") { confirm = true }
                            .buttonStyle(.borderedProminent).disabled(purger.selectedCount == 0)
                    }.padding(.horizontal, 24).padding(.vertical, 12)
                }
            case .cleaning:
                VStack(spacing: 10) { ProgressView(); Text("Moving to Trash…").foregroundStyle(.secondary) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case let .done(freed, failed):
                centered("Freed \(bytes(freed))" + (failed > 0 ? " · \(failed) failed" : "")
                         + ". Run the install command in a project to bring a folder back.",
                         button: "Done") { purger.reset() }
            }
        }
        .confirmationDialog("Move \(purger.selectedCount) folders to the Trash?", isPresented: $confirm) {
            Button("Move to Trash", role: .destructive) { purger.cleanSelected() }
        } message: {
            Text("\(bytes(purger.selectedSize)). Each one is rebuilt by your package manager.")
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
        panel.prompt = "Add"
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
                centered("Find .dmg and .pkg installers left in Downloads and Desktop.", button: "Scan") { cleaner.scan() }
            case .scanning:
                VStack(spacing: 10) { ProgressView(); Text("Scanning…").foregroundStyle(.secondary) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .results:
                if cleaner.items.isEmpty {
                    centered("No installers found.", button: "Rescan") { cleaner.scan() }
                } else {
                    List(cleaner.items) { item in
                        HStack(spacing: 10) {
                            Toggle("", isOn: Binding(get: { item.include },
                                                     set: { cleaner.setInclude($0, for: item.id) }))
                                .labelsHidden()
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name).lineLimit(1).truncationMode(.middle)
                                Text(home(item.url) + (item.include ? "" : "  ·  added in the last 7 days"))
                                    .font(.caption).foregroundStyle(.secondary)
                                    .lineLimit(1).truncationMode(.middle)
                            }
                            Spacer()
                            Text(bytes(item.size)).monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                    Divider()
                    HStack {
                        Text("\(cleaner.selectedCount) selected · \(bytes(cleaner.selectedSize))")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Rescan") { cleaner.scan() }
                        Button("Move to Trash") { confirm = true }
                            .buttonStyle(.borderedProminent).disabled(cleaner.selectedCount == 0)
                    }.padding(.horizontal, 24).padding(.vertical, 12)
                }
            case .cleaning:
                VStack(spacing: 10) { ProgressView(); Text("Moving to Trash…").foregroundStyle(.secondary) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case let .done(freed, failed):
                centered("Freed \(bytes(freed))" + (failed > 0 ? " · \(failed) failed" : ""),
                         button: "Done") { cleaner.reset() }
            }
        }
        .confirmationDialog("Move \(cleaner.selectedCount) installers to the Trash?", isPresented: $confirm) {
            Button("Move to Trash", role: .destructive) { cleaner.cleanSelected() }
        } message: {
            Text("\(bytes(cleaner.selectedSize)). You can put them back from the Trash.")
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
                    Image(systemName: job.symbol).frame(width: 22).foregroundStyle(Color.accentColor)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(job.title)
                        Text(job.detail).font(.caption).foregroundStyle(.secondary)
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
                    Image(systemName: "touchid").foregroundStyle(Color.accentColor)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Touch ID for sudo")
                        Text(touchError ?? "Approve Terminal sudo with your fingerprint. Asks for your password once.")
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
                Text("Tasks need no administrator password.").foregroundStyle(.secondary)
                Spacer()
                Button("Run \(selected.count) tasks") {
                    optimizer.run(SystemOptimizer.Job.allCases.filter(selected.contains))
                }
                .buttonStyle(.borderedProminent).disabled(selected.isEmpty || optimizer.running)
            }.padding(.horizontal, 24).padding(.vertical, 12)
        }
    }
}
