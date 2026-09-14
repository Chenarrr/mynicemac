import SwiftUI

/// Opens (or closes) the floating window that shows this display live.
///
/// ponytail: English only, like the rest of what this fork adds.
struct DisplayStreamButton: View {
    let displayID: CGDirectDisplayID
    let name: String
    @ObservedObject private var service = DisplayStreamService.shared

    var body: some View {
        Button {
            service.toggle(displayID, name: name)
        } label: {
            Image(systemName: service.isShowing(displayID) ? "pip.exit" : "pip.enter")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(service.isShowing(displayID) ? Color.accentColor : .secondary)
        }
        .buttonStyle(.plain)
        .help(service.isShowing(displayID)
              ? "Close the window showing this display"
              : "Show this display in a floating window")
    }
}
