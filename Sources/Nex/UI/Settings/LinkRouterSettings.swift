import SwiftUI

/// Settings › Link Router.
///
/// ponytail: English only, like the rest of what this fork adds.
struct LinkRouterSettings: View {
    @AppStorage(DefaultsKey.linkRouterRules) private var rulesRaw = ""
    @AppStorage(DefaultsKey.linkRouterFallback) private var fallback = ""
    @AppStorage(DefaultsKey.linkRouterAskWhenUnmatched) private var askWhenUnmatched = false
    @AppStorage(DefaultsKey.linkRouterCleans) private var cleans = true
    @State private var isDefault = LinkRouter.isDefault
    @State private var newPattern = ""

    var body: some View {
        let browsers = LinkRouter.browsers
        NexSettingsPage(title: "Link Router", subtitle: "Every link opens in the right browser, by rules you set") {
            NexSettingsGroup("Links") {
                NexSettingsRow("Default browser", icon: "link",
                               subtitle: isDefault ? "Nex receives links and sends each on" : "Links go straight to your browser") {
                    Button(isDefault ? "Hand Back" : "Make Nex the Link Router") {
                        isDefault ? LinkRouter.shared.resignDefault() : LinkRouter.shared.becomeDefault()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { isDefault = LinkRouter.isDefault }
                    }
                }
                NexSettingsRow("Otherwise", icon: "safari", subtitle: "Where links go when no rule matches") {
                    browserPicker(selection: Binding(get: { LinkRouter.fallback }, set: { fallback = $0 }), browsers)
                }
                NexToggleRow(title: "Ask when no rule matches", icon: "questionmark.circle",
                             subtitle: "Holding ⌥ while clicking a link always asks", isOn: $askWhenUnmatched)
                if AppFeature.urlCleaner.isAvailable {
                    NexToggleRow(title: "Take tracking off", icon: "wand.and.stars",
                                 subtitle: "The URL cleaner tidies every link before it opens", isOn: $cleans)
                }
            }
            NexSettingsGroup("Rules") {
                let rules = LinkRouterSupport.load()
                ForEach(rules) { rule in
                    NexSettingsRow(rule.pattern.isEmpty ? "Any link" : rule.pattern, icon: "arrow.turn.down.right",
                                   subtitle: rule.sourceApp.map { "Clicked in \(Self.appName($0))" }) {
                        HStack(spacing: 8) {
                            browserPicker(selection: Binding(get: { rule.browser }, set: { update(rule) { $0.browser = $1 }($0) }),
                                          browsers)
                            Button { save(rules.filter { $0.id != rule.id }) } label: { Image(systemName: "minus.circle") }
                                .buttonStyle(.borderless)
                                .accessibilityLabel("Remove rule")
                        }
                    }
                }
                NexSettingsRow("New rule", icon: "plus.circle", subtitle: "A site such as figma.com or github.com/work") {
                    HStack(spacing: 8) {
                        TextField("Site", text: $newPattern)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 180)
                            .onSubmit(addRule)
                        Button("Add", action: addRule).disabled(newPattern.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }
        }
        .id(rulesRaw)
        .onAppear { isDefault = LinkRouter.isDefault }
    }

    private func browserPicker(selection: Binding<String>, _ browsers: [(id: String, name: String, url: URL)]) -> some View {
        Picker("", selection: selection) {
            ForEach(browsers, id: \.id) { Text($0.name).tag($0.id) }
        }
        .labelsHidden()
        .frame(width: 170)
    }

    private func addRule() {
        let pattern = newPattern.trimmingCharacters(in: .whitespaces)
        guard !pattern.isEmpty else { return }
        save(LinkRouterSupport.load() + [LinkRule(pattern: pattern, sourceApp: nil, browser: LinkRouter.fallback)])
        newPattern = ""
    }

    private func update(_ rule: LinkRule, _ change: @escaping (inout LinkRule, String) -> Void) -> (String) -> Void {
        { value in
            save(LinkRouterSupport.load().map { existing in
                guard existing.id == rule.id else { return existing }
                var changed = existing
                change(&changed, value)
                return changed
            })
        }
    }

    private func save(_ rules: [LinkRule]) {
        LinkRouterSupport.save(rules)
    }

    private static func appName(_ id: String) -> String {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
            .map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") } ?? id
    }
}
