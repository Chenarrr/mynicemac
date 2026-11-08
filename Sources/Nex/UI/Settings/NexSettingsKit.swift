import SwiftUI

/// The building blocks every Settings page is drawn with: a large title,
/// groups of rounded cards, and rows that read icon, title, one grey line
/// of explanation, then the control on the right.
struct NexSettingsPage<Content: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder var content: Content
    @ObservedObject private var appearance = AppAppearanceController.shared
    @Environment(\.nexSettingsEmbedded) private var embedded

    var body: some View {
        if embedded {
            // One part of a page that holds several: a heading, no scroll of its own.
            VStack(alignment: .leading, spacing: 26 * appearance.layoutDensity.scale) {
                Text(title).font(.nex(size: 20, weight: .bold)).padding(.top, 6)
                content
            }
        } else {
            page
        }
    }

    private var page: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26 * appearance.layoutDensity.scale) {
                SettingsHero(title: title, subtitle: subtitle)
                content
            }
            .padding(.horizontal, 32)
            .padding(.top, 18)
            .padding(.bottom, 28)
            // Wide enough to use a big window, narrow enough to read.
            .frame(maxWidth: 1000, alignment: .leading)
            // Plain controls left inside a page read as rows too: the label on
            // the left, the switch or value on the right.
            .toggleStyle(NexRowToggleStyle())
            .labeledContentStyle(NexRowLabeledContentStyle())
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .scrollContentBackground(.hidden)
        .scrollIndicators(.automatic)
    }
}

struct NexSettingsGroup<Content: View, Header: View, Footer: View>: View {
    let title: String?
    let content: Content
    let header: Header
    let footer: Footer
    /// Read so a window style change redraws the card fill at once.
    @AppStorage(DefaultsKey.windowStyle) private var windowStyle = NexWindowStyle.depth.rawValue
    @ObservedObject private var appearance = AppAppearanceController.shared

    /// Surfaces: clear cards barely lift, solid ones stand out.
    private var cardFill: AnyShapeStyle {
        switch appearance.glassStyle {
        case .clear: AnyShapeStyle(SettingsShellStyle.cardFill.opacity(0.45))
        case .regular: AnyShapeStyle(SettingsShellStyle.cardFill)
        case .solid: AnyShapeStyle(Color(nsColor: .controlBackgroundColor))
        }
    }

    init(_ title: String? = nil, @ViewBuilder content: () -> Content)
    where Header == EmptyView, Footer == EmptyView {
        self.title = title
        self.content = content()
        self.header = EmptyView()
        self.footer = EmptyView()
    }

    init(_ title: String? = nil, @ViewBuilder content: () -> Content, @ViewBuilder header: () -> Header)
    where Footer == EmptyView {
        self.title = title
        self.content = content()
        self.header = header()
        self.footer = EmptyView()
    }

    init(_ title: String? = nil, @ViewBuilder content: () -> Content, @ViewBuilder footer: () -> Footer)
    where Header == EmptyView {
        self.title = title
        self.content = content()
        self.header = EmptyView()
        self.footer = footer()
    }

    init(_ title: String? = nil, @ViewBuilder content: () -> Content,
         @ViewBuilder header: () -> Header, @ViewBuilder footer: () -> Footer) {
        self.title = title
        self.content = content()
        self.header = header()
        self.footer = footer()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title {
                Text(title)
                    .font(.nex(size: 14, weight: .semibold))
                    .padding(.leading, 6)
            }
            if Header.self != EmptyView.self {
                header
                    .font(.nex(size: 14, weight: .semibold))
                    .padding(.leading, 6)
            }
            VStack(spacing: 0) {
                if #available(macOS 15.0, *) {
                    Group(subviews: content) { rows in
                        ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                            let isRow = row.containerValues.nexIsRow
                            if index > 0 {
                                Rectangle().fill(SettingsShellStyle.hairline).frame(height: 1)
                                    .padding(.leading, 54).padding(.trailing, 18)
                            }
                            // Anything that is not already a row (a list, an
                            // editor, a status line) is inset to line up.
                            if isRow {
                                row
                            } else {
                                row
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 18)
                                    .padding(.vertical, 12)
                            }
                        }
                    }
                } else {
                    content
                }
            }
            // The group is the card: panel cards placed inside it drop their own.
            .environment(\.panelGrouped, true)
            .background(
                RoundedRectangle(cornerRadius: appearance.cornerStyle.panel, style: .continuous)
                    .fill(cardFill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: appearance.cornerStyle.panel, style: .continuous)
                    .strokeBorder(SettingsShellStyle.edge)
            )
            if Footer.self != EmptyView.self {
                footer
                    .font(.nex(size: 12))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
            }
        }
    }
}

struct NexSettingsRow<Control: View>: View {
    @ObservedObject private var appearance = AppAppearanceController.shared
    let icon: String
    var image: NSImage?
    let title: String
    let subtitle: String?
    @ViewBuilder var control: Control

    init(_ title: String, icon: String, subtitle: String? = nil, @ViewBuilder control: () -> Control) {
        self.title = title
        self.icon = icon
        self.subtitle = subtitle
        self.control = control()
    }

    /// A row led by a real image, such as an app's icon.
    init(_ title: String, image: NSImage, subtitle: String? = nil, @ViewBuilder control: () -> Control) {
        self.title = title
        self.icon = ""
        self.image = image
        self.subtitle = subtitle
        self.control = control()
    }

    /// Rows carry no symbol of their own, as in the system's settings: the
    /// sidebar has the symbols, the rows have words. A real image, such as
    /// an app's icon, still leads its row, since there it names the thing.
    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            if let image {
                Image(nsImage: image).resizable().frame(width: 22, height: 22)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.nex(size: 14, weight: .medium))
                if let subtitle {
                    Text(subtitle)
                        .font(.nex(size: 12))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 12)
            control
        }
        .padding(.horizontal, 18 * appearance.layoutDensity.scale)
        .padding(.vertical, 13 * appearance.layoutDensity.scale)
        .contentShape(Rectangle())
        .nexRowMarked()
    }
}

/// Tells a `NexSettingsGroup` that a child already lays itself out as a
/// row, so the group does not inset it a second time.
struct NexRowMarker: ContainerValueKey {
    static let defaultValue = false
}

@available(macOS 15.0, *)
extension ContainerValues {
    var nexIsRow: Bool {
        get { self[NexRowMarker.self] }
        set { self[NexRowMarker.self] = newValue }
    }
}

extension View {
    @ViewBuilder
    func nexRowMarked() -> some View {
        if #available(macOS 15.0, *) {
            containerValue(\.nexIsRow, true)
        } else {
            self
        }
    }
}

/// A switch row, the most common row there is.
struct NexToggleRow: View {
    let title: String
    let icon: String
    var subtitle: String?
    @Binding var isOn: Bool

    var body: some View {
        NexSettingsRow(title, icon: icon, subtitle: subtitle) {
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.nexSwitch)
        }
    }
}

/// A 0...1 slider with its value read out as a percentage.
struct NexPercentSliderRow: View {
    let title: String
    let icon: String
    var subtitle: String?
    @Binding var value: Double

    var body: some View {
        NexSettingsRow(title, icon: icon, subtitle: subtitle) {
            HStack(spacing: 12) {
                Slider(value: $value, in: 0...1)
                    .frame(width: 200)
                Text("\(Int((value * 100).rounded()))%")
                    .font(.nex(size: 13, weight: .medium).monospacedDigit())
                    .frame(width: 44, alignment: .trailing)
                    .contentTransition(.numericText())
            }
        }
    }
}

/// A segmented control: a quiet track with a raised neutral pill that
/// slides to the chosen option, the way the Mac's own segmented controls
/// show a choice; the accent stays for switches and actions. Its words are never squeezed into each other: when
/// the row is too narrow it tightens, and if even that does not fit it
/// becomes a menu.
struct NexSegmented<Value: Hashable>: View {
    let options: [(value: Value, title: String)]
    @Binding var selection: Value
    var minWidth: CGFloat = 0
    @Namespace private var pill
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ViewThatFits(in: .horizontal) {
            track(padding: 14, size: 13).fixedSize()
            track(padding: 9, size: 12).fixedSize()
            menu
        }
    }

    private func track(padding: CGFloat, size: CGFloat) -> some View {
        HStack(spacing: 2) {
            ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                let selected = option.value == selection
                Button {
                    choose(option.value)
                } label: {
                    Text(option.title)
                        .font(.nex(size: size, weight: selected ? .semibold : .medium))
                        .lineLimit(1)
                        .fixedSize()
                        .foregroundStyle(selected ? Color.primary : Color.secondary)
                        .padding(.horizontal, padding)
                        .padding(.vertical, 6)
                        .frame(minWidth: minWidth)
                        .background {
                            if selected {
                                Capsule()
                                    .fill(colorScheme == .dark ? Color.white.opacity(0.2) : Color.white)
                                    .shadow(color: .black.opacity(colorScheme == .dark ? 0 : 0.14), radius: 1, y: 0.5)
                                    .matchedGeometryEffect(id: "pill", in: pill)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.nexPress)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Capsule().fill(SettingsShellStyle.track))
    }

    private var menu: some View {
        Menu {
            ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                Button {
                    choose(option.value)
                } label: {
                    if option.value == selection {
                        Label(option.title, systemImage: "checkmark")
                    } else {
                        Text(option.title)
                    }
                }
            }
        } label: {
            Text(options.first { $0.value == selection }?.title ?? "")
                .font(.nex(size: 13, weight: .medium))
                .lineLimit(1)
        }
        .menuStyle(.button)
        .fixedSize()
    }

    private func choose(_ value: Value) {
        if selection != value { NexHaptic.tap() }
        withAnimation(AppAppearanceController.shared.motion.spring) { selection = value }
    }
}


/// A switch with its label on the left and the switch on the right, the
/// way every row in the app reads.
struct NexRowToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .center, spacing: 12) {
            configuration.label
                .font(.nex(size: 14))
                .frame(maxWidth: .infinity, alignment: .leading)
            Toggle("", isOn: configuration.$isOn)
                .labelsHidden()
                .toggleStyle(.nexSwitch)
        }
    }
}

/// `LabeledContent` laid out like a row: label left, value right.
struct NexRowLabeledContentStyle: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .center, spacing: 12) {
            configuration.label
                .font(.nex(size: 14))
            Spacer(minLength: 12)
            configuration.content
        }
    }
}

private struct NexSettingsEmbeddedKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Drawn inside another settings page, as one of its parts.
    var nexSettingsEmbedded: Bool {
        get { self[NexSettingsEmbeddedKey.self] }
        set { self[NexSettingsEmbeddedKey.self] = newValue }
    }
}

extension View {
    func nexEmbedded() -> some View { environment(\.nexSettingsEmbedded, true) }
}
