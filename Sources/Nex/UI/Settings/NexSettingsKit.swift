import SwiftUI

/// The building blocks every Settings page is drawn with: a large title,
/// groups of rounded cards, and rows that read icon, title, one grey line
/// of explanation, then the control on the right.
struct NexSettingsPage<Content: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.system(size: 28, weight: .bold))
                    Text(subtitle)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                content
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 24)
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollContentBackground(.hidden)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

struct NexSettingsGroup<Content: View>: View {
    let title: String?
    @ViewBuilder var content: Content

    init(_ title: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .padding(.leading, 4)
            }
            VStack(spacing: 0) {
                if #available(macOS 15.0, *) {
                    Group(subviews: content) { rows in
                        ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                            if index > 0 {
                                Divider().padding(.leading, 50)
                            }
                            row
                        }
                    }
                } else {
                    content
                }
            }
            .background(
                RoundedRectangle(cornerRadius: NexRadius.scaled(14), style: .continuous)
                    .fill(Color.primary.opacity(0.045))
            )
            .overlay(
                RoundedRectangle(cornerRadius: NexRadius.scaled(14), style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.06))
            )
        }
    }
}

struct NexSettingsRow<Control: View>: View {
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

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            Group {
                if let image {
                    Image(nsImage: image).resizable().frame(width: 22, height: 22)
                } else {
                    Image(systemName: icon)
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 12)
            control
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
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
                    .font(.system(size: 13, weight: .medium).monospacedDigit())
                    .frame(width: 44, alignment: .trailing)
                    .contentTransition(.numericText())
            }
        }
    }
}
