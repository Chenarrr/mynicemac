import AppKit
import EventKit
import SwiftUI
import UniformTypeIdentifiers

/// The whole notch: one shape that morphs between the closed island over
/// the camera and the open control centre, with the modules inside.
struct NotchRootView: View {
    /// Another display's closed notch, drawn when the notch is on every
    /// display; nil for the notch itself.
    var screen: NotchGeometry?
    /// The notch's own panel, whose shape and clip Core Animation runs
    /// (NotchService drives them): nothing here animates frame by frame.
    var panelDriven = false
    @EnvironmentObject private var notch: NotchService
    @ObservedObject private var appearance = AppAppearanceController.shared
    @AppStorage(DefaultsKey.notchFloatingTabs) private var floatingTabs = true
    @AppStorage(DefaultsKey.notchShadow) private var shadow = true
    @AppStorage(DefaultsKey.notchBackground) private var backgroundRaw = NotchBackground.auto.rawValue
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    // Shelf, Clipboard and Claude Code pages grow with what they hold.
    @ObservedObject private var shelf = ShelfService.shared
    @ObservedObject private var clips = ClipboardHistoryService.shared
    @ObservedObject private var agents = AgentBridge.shared
    @ObservedObject private var care = OLEDCare.shared

    var body: some View {
        // The panel itself is on this display: it draws the notch here.
        if let screen, screen.screenFrame == notch.geometry?.screenFrame {
            Color.clear
        } else {
            surface
        }
    }

    @ViewBuilder private var surface: some View {
        let geometry = screen ?? notch.geometry
        let notchSize = geometry?.notchRect.size ?? CGSize(width: 190, height: 32)
        let panel = NotchMetrics.panelSize
        let open = notch.openSize
        let wing = notch.drawnWing
        let drop = notch.levelDrop
        // The pointer resting on it swells only the notch it is on.
        let swell = screen == nil ? notch.anticipationGrowth : .zero
        let closed = CGSize(width: notchSize.width + wing * 2 + swell.width,
                            height: notchSize.height + drop + swell.height)
        let expanded = screen == nil && notch.isExpanded
        let size = expanded ? open : closed
        // An island floats under the edge with every corner round; a notch
        // hangs from it with shoulders.
        let top = geometry?.islandInset ?? 0
        let island = top > 0
        let radius = expanded ? NotchMetrics.expandedCornerRadius
            : island ? notchSize.height / 2 : NotchMetrics.closedCornerRadius
        let outline = NotchOutline(width: size.width, height: size.height, bottomRadius: radius,
                                   shoulder: island ? 0 : expanded ? 14 : 6,
                                   top: top, topRadius: island ? radius : 0)
        // Driven by the panel, the open page stays while the shape closes
        // over it and leaves once it has.
        let showsOpen = panelDriven ? notch.showsContent : expanded && notch.showsContent
        let glass = (panelDriven ? showsOpen || expanded : expanded)
            && NotchBackgroundView.showsGlass(backgroundRaw, reduceTransparency: reduceTransparency)
        // Where the system has an island of its own, this one is drawn only
        // while it has something to say, so the system's shows at rest.
        let stepsAside = geometry?.systemIsland == true && !expanded && !notch.hasLiveActivity
        let cared = care.applies(to: geometry?.screenFrame)

        // Everything inside is laid out once, at its final size; only the
        // outline it is cut by moves. The black body and its shadow move in
        // the window server, so a busy moment in the app never stalls them.
        ZStack(alignment: .top) {
            ZStack(alignment: .top) {
                // Where the notch is, for the pointer: it moves at once.
                Color.clear
                    .frame(width: size.width, height: size.height)
                    .background(NotchVisibleFrame())
                    .transaction { $0.animation = nil }
                if glass {
                    NotchBackgroundView(expanded: true, revision: notch.preferencesRevision)
                        .frame(width: open.width, height: open.height)
                        .transition(.opacity.animation(.easeOut(duration: 0.22)))
                }
                if showsOpen {
                    // The shape opens first; the content follows a beat later
                    // and leaves first. A fade only: scaling it would lay the
                    // page out and draw its text again on every frame.
                    NotchExpandedView(barHeight: notchSize.height, cameraWidth: notchSize.width)
                        .frame(width: open.width, height: open.height)
                        .transition(panelDriven ? .identity : .asymmetric(
                            insertion: .opacity.animation(.easeOut(duration: 0.2).delay(0.05)),
                            removal: .opacity.animation(.easeOut(duration: 0.1))))
                } else if !expanded || panelDriven, notch.hasLiveActivity {
                    VStack(spacing: 0) {
                        NotchActivityView(cameraWidth: notchSize.width, height: notchSize.height, wing: wing)
                        if drop > 0, let hud = notch.hud {
                            NotchLevelRow(hud: hud)
                                .frame(height: drop)
                                .transition(.opacity.animation(.easeOut(duration: 0.18).delay(0.04)))
                        }
                    }
                    .frame(width: closed.width, alignment: .top)
                    // Lit points that stay put drift and dim on an OLED panel.
                    .offset(cared ? care.offset : .zero)
                    .opacity(cared && care.resting ? 0.45 : 1)
                    .transition(.opacity.animation(.easeOut(duration: 0.15)))
                }
            }
            .padding(.top, top)
            .frame(width: panel.width, height: max(open.height, closed.height) + top, alignment: .top)
            .modifier(NotchClip(outline: outline, animation: appearance.motion.morph, active: !panelDriven))
            .onDrop(of: [.fileURL, .url, .image, .plainText], isTargeted: nil) { providers in
                notch.acceptDrop(providers)
            }
            if showsOpen, floatingTabs {
                NotchTabBar(maxWidth: panel.width - 24)
                    .background(NotchVisibleFrame())
                    .padding(.top, top + open.height + NotchMetrics.tabBarGap)
                    .transition(panelDriven ? .identity : .asymmetric(
                        insertion: .opacity.animation(.easeOut(duration: 0.2).delay(0.08)),
                        removal: .opacity.animation(.easeOut(duration: 0.08))))
            }
        }
        .frame(width: panel.width, height: panel.height, alignment: .top)
        .background(alignment: .top) {
            if !panelDriven {
                NotchSurface(outline: outline, filled: !glass && !stepsAside, shadowOpacity: expanded && shadow ? 0.35 : 0,
                             spring: appearance.motion.morphSpring)
                    .frame(width: panel.width, height: panel.height)
            }
        }
        .coordinateSpace(name: NotchVisibleFrame.space)
        .onPreferenceChange(NotchVisibleFrame.Key.self) { frame in
            MainActor.assumeIsolated { if screen == nil { notch.setVisibleFrame(frame) } }
        }
        .environment(\.colorScheme, .dark)
        .nexDesign()
    }
}

/// The outline as a SwiftUI clip, for the notches SwiftUI draws whole (other
/// displays, renders); the panel's own is clipped by Core Animation.
private struct NotchClip: ViewModifier {
    let outline: NotchOutline
    let animation: Animation?
    let active: Bool

    func body(content: Content) -> some View {
        if active {
            content.animation(animation) { $0.clipShape(outline) }
        } else {
            content
        }
    }
}

/// Reports where the notch and its tab bar sit in the panel, so only that
/// part counts as inside: the rest of the panel is see-through.
private struct NotchVisibleFrame: View {
    static let space = "notchPanel"

    struct Key: PreferenceKey {
        static let defaultValue = CGRect.null
        static func reduce(value: inout CGRect, nextValue: () -> CGRect) { value = value.union(nextValue()) }
    }

    var body: some View {
        GeometryReader { proxy in
            Color.clear.preference(key: Key.self, value: proxy.frame(in: .named(Self.space)))
        }
    }
}

/// A notch outline: square top edge flush with the screen, small concave
/// shoulders where it meets the menu bar, and round bottom corners. With a
/// top radius it is an island instead: every corner round, no shoulders.
struct NotchShape: Shape {
    var bottomRadius: CGFloat
    var shoulder: CGFloat
    var topRadius: CGFloat = 0

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(bottomRadius, shoulder) }
        set {
            bottomRadius = newValue.first
            shoulder = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        if topRadius > 0 { return island(in: rect) }
        let s = min(shoulder, rect.width / 4, rect.height / 2)
        let r = min(bottomRadius, (rect.width - 2 * s) / 2, rect.height - s)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.minX + s, y: rect.minY + s),
                          control: CGPoint(x: rect.minX + s, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX + s, y: rect.maxY - r))
        path.addQuadCurve(to: CGPoint(x: rect.minX + s + r, y: rect.maxY),
                          control: CGPoint(x: rect.minX + s, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX - s - r, y: rect.maxY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX - s, y: rect.maxY - r),
                          control: CGPoint(x: rect.maxX - s, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX - s, y: rect.minY + s))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY),
                          control: CGPoint(x: rect.maxX - s, y: rect.minY))
        path.closeSubpath()
        return path
    }

    /// The same pieces in the same order at every size, so the island can
    /// morph from a pill to the open card without the path jumping.
    private func island(in rect: CGRect) -> Path {
        let t = min(topRadius, rect.width / 2, rect.height / 2)
        let b = min(bottomRadius, rect.width / 2, rect.height - t)
        // Control points for a quarter circle drawn as one cubic.
        let k: CGFloat = 0.5523
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + t, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - t, y: rect.minY))
        path.addCurve(to: CGPoint(x: rect.maxX, y: rect.minY + t),
                      control1: CGPoint(x: rect.maxX - t + t * k, y: rect.minY),
                      control2: CGPoint(x: rect.maxX, y: rect.minY + t - t * k))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - b))
        path.addCurve(to: CGPoint(x: rect.maxX - b, y: rect.maxY),
                      control1: CGPoint(x: rect.maxX, y: rect.maxY - b + b * k),
                      control2: CGPoint(x: rect.maxX - b + b * k, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + b, y: rect.maxY))
        path.addCurve(to: CGPoint(x: rect.minX, y: rect.maxY - b),
                      control1: CGPoint(x: rect.minX + b - b * k, y: rect.maxY),
                      control2: CGPoint(x: rect.minX, y: rect.maxY - b + b * k))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + t))
        path.addCurve(to: CGPoint(x: rect.minX + t, y: rect.minY),
                      control1: CGPoint(x: rect.minX, y: rect.minY + t - t * k),
                      control2: CGPoint(x: rect.minX + t - t * k, y: rect.minY))
        path.closeSubpath()
        return path
    }
}

/// Solid black, or glass darkened toward the top so the open notch still
/// reads as growing out of the camera housing. Closed, it is always black,
/// so it disappears into the hardware notch.
struct NotchBackgroundView: View {
    let expanded: Bool
    let revision: Int
    @ObservedObject private var appearance = AppAppearanceController.shared
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @AppStorage(DefaultsKey.notchBackground) private var backgroundRaw = NotchBackground.auto.rawValue
    @AppStorage(DefaultsKey.notchTintStrength) private var tint = 1.0
    @AppStorage(DefaultsKey.notchGradientReach) private var reach = 0.6
    @AppStorage(DefaultsKey.notchClearBottom) private var clearBottom = 0.3
    @AppStorage(DefaultsKey.notchGlassDepth) private var depth = 0.5

    /// Glass where the app wears glass: the Liquid Glass switch decides,
    /// unless the notch was set to one or the other on its own.
    static func showsGlass(_ raw: String, reduceTransparency: Bool) -> Bool {
        let style = NotchBackground(rawValue: raw) ?? .auto
        let glassWanted = NexGlass.wanted(reduceTransparency: reduceTransparency) != nil
        return style != .solid && (style == .glass ? LiquidGlassSupport.isSupported : glassWanted)
    }

    var body: some View {
        let glass = expanded && Self.showsGlass(backgroundRaw, reduceTransparency: reduceTransparency)
        ZStack {
            if glass {
                glassLayer
                LinearGradient(stops: [
                    .init(color: .black.opacity(tint), location: 0),
                    .init(color: .black.opacity(tint * 0.92), location: max(0.05, reach * 0.7)),
                    // Never lighter than the 35% dimming white type needs over a bright wallpaper.
                    .init(color: .black.opacity(max(0.35, depth * 0.7 * (1 - clearBottom))), location: 1),
                ], startPoint: .top, endPoint: .bottom)
            } else {
                Color.black
            }
        }
    }

    @ViewBuilder
    private var glassLayer: some View {
#if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            Color.clear.glassEffect(.regular, in: Rectangle())
        } else {
            Rectangle().fill(.ultraThinMaterial)
        }
#else
        Rectangle().fill(.ultraThinMaterial)
#endif
    }
}

// MARK: - Closed notch activities

private struct NotchActivityView: View {
    @EnvironmentObject private var notch: NotchService
    let cameraWidth: CGFloat
    let height: CGFloat
    let wing: CGFloat

    var body: some View {
        HStack(spacing: 0) {
            leading
                .padding(.leading, inset)
                .frame(width: wing, height: height, alignment: .leading)
            Spacer(minLength: cameraWidth)
            trailing
                .padding(.trailing, inset)
                .frame(width: wing, height: height, alignment: .trailing)
        }
        .padding(.horizontal, 2)
        // Empty wings (a level, whose row sits below) still keep the camera's band.
        .frame(height: height)
    }

    /// Everything sits at the outer ends of the wings, clear of the rounded
    /// corners, the way the camera's neighbours do on a phone.
    private let inset: CGFloat = 9

    @AppStorage(DefaultsKey.notchFocusLeft) private var focusLeft = NotchFocusLeft.ring.rawValue
    @AppStorage(DefaultsKey.notchFocusRight) private var focusRight = NotchFocusRight.time.rawValue
    @AppStorage(DefaultsKey.notchMusicLeft) private var musicLeft = NotchMusicLeft.artwork.rawValue
    @AppStorage(DefaultsKey.notchMusicRight) private var musicRight = NotchMusicRight.waveform.rawValue
    @AppStorage(DefaultsKey.petEnabled) private var petEnabled = true
    @AppStorage(AppFeature.pet.availabilityKey) private var petInstalled = false
    /// Installed, and wanted in the notch.
    private var petShown: Bool { petInstalled && petEnabled }

    @ViewBuilder
    private var leading: some View {
        switch notch.closedActivity {
        case .hud:
            // A level's picture, bar and number sit in the row below the camera.
            if let hud = notch.hud, !hud.isLevel {
                let device = hud.battery != nil || hud.detail != nil
                HStack(spacing: 6) {
                    // A moment gets the pet's reaction beside its symbol.
                    if case .note = hud.kind, petShown, !device { NotchPet(size: 17, greets: false) }
                    Image(systemName: hud.symbol)
                        .font(.nex(size: device ? 17 : 13, weight: .semibold))
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(hud.muted ? Color.white.opacity(0.45) : hudTint(hud))
                        .contentTransition(.symbolEffect(.replace))
                }
            }
        case .focus:
            if let endsAt = notch.focus.endsAt {
                switch NotchFocusLeft(rawValue: focusLeft) ?? .ring {
                case .ring:
                    // The session draining away, at a glance.
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        let total = Double(max(1, notch.focus.minutes * 60))
                        let left = max(0, endsAt.timeIntervalSince(context.date))
                        ZStack {
                            Circle().stroke(.white.opacity(0.15), lineWidth: 2.5)
                            Circle().trim(from: 0, to: left / total)
                                .stroke(Color.white, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                            Image(systemName: "timer").font(.nex(size: 7, weight: .bold))
                        }
                        .frame(width: 16, height: 16)
                    }
                case .icon:
                    Image(systemName: "timer").font(.nex(size: 13, weight: .semibold)).foregroundStyle(.white)
                case .none:
                    EmptyView()
                }
            }
        case .music:
            switch NotchMusicLeft(rawValue: musicLeft) ?? .artwork {
            case .artwork:
                if let artwork = notch.artwork {
                    Image(nsImage: artwork)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 20, height: 20)
                        .clipShape(RoundedRectangle(cornerRadius: NexRadius.scaled(6), style: .continuous))
                } else {
                    musicIcon
                }
            case .icon:
                musicIcon
            case .none:
                EmptyView()
            }
        case .recording:
            Image(systemName: "record.circle.fill")
                .font(.nex(size: 13, weight: .semibold))
                .foregroundStyle(.red)
                .symbolEffect(.pulse, options: .repeating)
        case .keepAwake:
            // The mark the menu bar wears while Keep awake runs.
            BrandMark(width: 11, tint: .orange, dot: .orange)
        case .agents:
            if petShown {
                NotchPet(size: 17, greets: false)
            } else {
                Image(systemName: "terminal").font(.nex(size: 12, weight: .semibold)).foregroundStyle(.white)
            }
        case nil:
            // At rest, the pet is what the closed notch shows.
            if petShown {
                NotchPet(size: 17, greets: false, resting: true)
            } else if let gauge = notch.idleLeft {
                NotchIdleItem(gauge: gauge)
            }
        }
    }


    private var musicIcon: some View {
        Image(systemName: "music.note")
            .font(.nex(size: 12, weight: .semibold))
            .foregroundStyle(.white)
    }

    @ViewBuilder
    private var trailing: some View {
        switch notch.closedActivity {
        case .hud:
            if let hud = notch.hud {
                if let until = hud.until {
                    Text(timerInterval: Date()...max(Date(), until), countsDown: true)
                        .font(.nex(size: 11, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.white)
                        .lineLimit(1)
                } else if let text = hud.text {
                    // The wing is sized to the words; only a very long title
                    // is cut, and then at the end, never shrunk.
                    HStack(spacing: 7) {
                        VStack(alignment: .trailing, spacing: 0) {
                            Text(text)
                                .font(.nex(size: 11, weight: .semibold))
                                .foregroundStyle(hudTint(hud))
                                .lineLimit(1)
                                .truncationMode(.tail)
                            if let detail = hud.detail {
                                Text(detail)
                                    .font(.nex(size: 10, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.6))
                                    .lineLimit(1)
                            }
                        }
                        if let battery = hud.battery { NotchBatteryRing(level: battery) }
                    }
                }
            }
        case .focus:
            if let endsAt = notch.focus.endsAt, NotchFocusRight(rawValue: focusRight) ?? .time == .time {
                Text(timerInterval: Date()...max(Date(), endsAt), countsDown: true)
                    .font(.nex(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        case .music:
            switch NotchMusicRight(rawValue: musicRight) ?? .waveform {
            case .waveform:
                NotchWaveform(playing: notch.isPlaying)
                    .frame(width: 18, height: 12)
            case .title:
                Text(notch.nowPlaying?.title ?? "")
                    .font(.nex(size: 10, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.8))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.horizontal, 4)
            case .none:
                EmptyView()
            }
        case .recording:
            NotchRecordingTime()
        case .agents:
            // The pet on the left says it all; no words here.
            EmptyView()
        case .keepAwake:
            NotchKeepAwakeTime()
        case nil:
            if let gauge = notch.idleRight { NotchIdleItem(gauge: gauge) }
        }
    }
}

// Each activity's reading lives in a view of its own, built only while that
// activity shows: drawing the closed notch never wakes a feature that is not
// installed, and a reading that ticks redraws only itself.

/// A ring's symbol and value, small, for the wings of an idle notch.
private struct NotchIdleItem: View {
    let gauge: RingGauge
    @ObservedObject private var rings = RingStore.shared

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: gauge.symbol)
                .font(.nex(size: 10, weight: .semibold))
                .foregroundStyle(.white.opacity(0.7))
            Text(rings.readings[gauge]?.shortText ?? "–")
                .font(.nex(size: 11, weight: .semibold).monospacedDigit())
                .foregroundStyle(rings.color(gauge))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .contentTransition(.numericText())
        }
    }
}

private struct NotchRecordingTime: View {
    @ObservedObject private var recorder = ScreenRecorderService.shared

    var body: some View {
        Text(Duration.seconds(recorder.elapsedSeconds).formatted(.time(pattern: .minuteSecond)))
            .font(.nex(size: 11, weight: .semibold).monospacedDigit())
            .foregroundStyle(.white)
            .contentTransition(.numericText())
    }
}

private struct NotchKeepAwakeTime: View {
    @ObservedObject private var keepAwake = KeepAwakeManager.shared

    var body: some View {
        if let end = keepAwake.endDate {
            Text(timerInterval: Date()...max(Date(), end), countsDown: true)
                .font(.nex(size: 11, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        } else {
            Text("On").font(.nex(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.8))
        }
    }
}

/// Under the camera while a level changes: what is being set, and a bar the
/// width of the notch that follows every step, however small, without lag.
private struct NotchLevelRow: View {
    let hud: NotchHUD

    /// A soft spring that keeps up with a held key and lets a sixty-fourth of
    /// a step still glide.
    static let motion = Animation.spring(response: 0.3, dampingFraction: 0.8)

    var body: some View {
        let level = min(1, max(0, hud.level))
        let percent = Int((level * 100).rounded())
        // The device's picture, the bar and the number, in one row.
        HStack(spacing: 12) {
            Image(systemName: hud.symbol)
                .font(.nex(size: 20, weight: .medium))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.white.opacity(0.85))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 34)
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.gray.opacity(0.3))
                    Capsule().fill(hud.muted ? Color.white.opacity(0.32) : Color.white)
                        .frame(width: max(10, geometry.size.width * level))
                }
                .clipShape(Capsule())
            }
            .frame(height: 10)
            .animation(Self.motion, value: level)
            .animation(Self.motion, value: hud.muted)
            Text(hud.muted ? "Off" : "\(percent)%")
                .font(.nex(size: 12, weight: .semibold, design: .monospaced))
                .foregroundStyle(.white.opacity(0.6))
                .contentTransition(.numericText(value: Double(percent)))
                .animation(Self.motion, value: percent)
                .frame(width: 40, alignment: .trailing)
        }
        .help(hud.title ?? "")
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
        .frame(maxHeight: .infinity, alignment: .bottom)
    }
}

/// A device's battery as a small ring: green, then yellow from a quarter,
/// red from a tenth.
private struct NotchBatteryRing: View {
    let level: Int

    var body: some View {
        let tint: Color = level <= 10 ? .red : level <= 25 ? .yellow : .green
        ZStack {
            Circle().stroke(Color.white.opacity(0.18), lineWidth: 3)
            Circle().trim(from: 0, to: CGFloat(min(100, max(0, level))) / 100)
                .stroke(tint, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: 14, height: 14)
        .padding(2)
        .help("\(level)%")
        .animation(.easeOut, value: level)
    }
}

private func hudTint(_ hud: NotchHUD) -> Color {
    switch hud.kind {
    case let .build(succeeded): return succeeded ? .green : .red
    case .eyeBreak: return .white
    case let .note(_, warn): return warn ? .orange : .white
    default: return .white
    }
}

/// The pet as the notch carries it: says hello as the notch opens, feels what
/// the Mac is doing, and can be poked.
struct NotchPet: View {
    var size: CGFloat
    /// The header's pet waves hello; the one beside a moment shows the
    /// moment's own reaction instead.
    var greets = true
    /// The closed notch's pet: it plays its loop whatever the pointer does,
    /// so a pet that is always there costs nothing to keep there.
    var resting = false
    @ObservedObject private var brain = PetBrain.shared
    @ObservedObject private var notch = NotchService.shared

    var body: some View {
        PetView(size: size, mood: brain.mood, still: resting || brain.pointerStill)
            .overlay(alignment: .topTrailing) {
                if notch.isPinned, notch.isExpanded {
                    Image(systemName: "pin.fill")
                        .font(.nex(size: max(7, size * 0.36), weight: .bold))
                        .foregroundStyle(.white.opacity(0.75))
                        .rotationEffect(.degrees(35))
                        .transition(.scale.combined(with: .opacity))
                        .accessibilityLabel("Kept open")
                }
            }
            .contentShape(Rectangle())
            .accessibilityAddTraits(.isButton)
            .onTapGesture {
                withAnimation(AppAppearanceController.shared.motion.spring) { notch.togglePin() }
                brain.react(notch.isPinned ? .happy : .idle, for: 0.8)
            }
            // Pulled down out of the notch, the pet moves to the desktop.
            .gesture(DragGesture(minimumDistance: 8).onEnded { value in
                guard value.translation.height > 40 else { return }
                NotchService.shared.collapse()
                PetDesktop.shared.release(at: NSEvent.mouseLocation)
            })
            .help("Click your pet to keep the notch open, again to let it close. Drag it down to set it loose on the desktop")
            .contextMenu {
                Button("Pet Settings…") {
                    NotchService.shared.collapse()
                    SettingsRouter.shared.page = .pet
                    appDelegate()?.openSettingsWindow()
                }
                Button("Hide Your Pet in the Notch") {
                    UserDefaults.standard.set(false, forKey: DefaultsKey.petEnabled)
                    NotchService.shared.syncWithPreferences()
                }
                Divider()
                Button("Remove Your Pet") { FeatureRuntime.shared.setAvailable(.pet, false) }
            }
            .onAppear {
                brain.appeared()
                if greets { brain.greet() }
            }
            .onDisappear { brain.disappeared() }
    }
}

/// Four bars that dance while music plays and settle when it stops. The
/// window server runs the dance: nothing in the app wakes up for it, however
/// long the music plays.
struct NotchWaveform: NSViewRepresentable {
    let playing: Bool

    func makeNSView(context: Context) -> NotchWaveformView { NotchWaveformView() }

    func updateNSView(_ view: NotchWaveformView, context: Context) { view.playing = playing }
}

final class NotchWaveformView: NSView {
    private let bars = (0..<4).map { _ in CALayer() }

    var playing = false {
        didSet { if playing != oldValue { dance() } }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        for bar in bars {
            bar.backgroundColor = NSColor.white.withAlphaComponent(0.9).cgColor
            layer?.addSublayer(bar)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        let width: CGFloat = 2.5, gap: CGFloat = 2
        var x = (bounds.width - width * 4 - gap * 3) / 2
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for bar in bars {
            bar.bounds = CGRect(x: 0, y: 0, width: width, height: bounds.height)
            bar.position = CGPoint(x: x + width / 2, y: bounds.midY)
            bar.cornerRadius = width / 2
            x += width + gap
        }
        CATransaction.commit()
        dance()
    }

    /// Each bar swings between a third and its full height at its own pace,
    /// so the four never line up; stopped, they rest low and level.
    private func dance() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (index, bar) in bars.enumerated() {
            bar.removeAnimation(forKey: "dance")
            bar.transform = CATransform3DMakeScale(1, playing ? 0.35 : 0.2, 1)
            guard playing else { continue }
            let swing = CABasicAnimation(keyPath: "transform.scale.y")
            swing.fromValue = 0.35
            swing.toValue = 1
            swing.duration = .pi / (2 * (4 + Double(index)))
            swing.autoreverses = true
            swing.repeatCount = .infinity
            swing.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            swing.timeOffset = Double(index) * 0.13
            bar.add(swing, forKey: "dance")
        }
        CATransaction.commit()
    }
}

// MARK: - Open notch

private struct NotchExpandedView: View {
    @EnvironmentObject private var notch: NotchService
    @AppStorage(DefaultsKey.notchShowBattery) private var showBattery = true
    @AppStorage(DefaultsKey.notchShowSearch) private var showSearch = true
    @AppStorage(DefaultsKey.notchShowGear) private var showGear = true
    @AppStorage(DefaultsKey.petEnabled) private var petEnabled = true
    @AppStorage(AppFeature.pet.availabilityKey) private var petInstalled = false
    /// Installed, and wanted in the notch.
    private var petShown: Bool { petInstalled && petEnabled }
    @AppStorage(DefaultsKey.notchFloatingTabs) private var floatingTabs = true
    let barHeight: CGFloat
    let cameraWidth: CGFloat
    @Namespace private var tabs

    var body: some View {
        VStack(spacing: 8) {
            header
                .frame(height: barHeight)
            ZStack {
                // The new page slides in a little from the side its tab is
                // on and the old one fades quickly, so the eye follows the
                // move without two pages ever crossing. An offset moves the
                // drawn page as it is; a scale would draw its text again on
                // every frame.
                content
                    .id(notch.activeModule)
                    .transition(.asymmetric(
                        insertion: .offset(x: 18 * notch.pageDirection).combined(with: .opacity),
                        removal: .opacity.animation(.easeOut(duration: 0.1))))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, 26 * AppAppearanceController.shared.layoutDensity.scale)
        .padding(.bottom, 14 * AppAppearanceController.shared.layoutDensity.scale)
        .foregroundStyle(.white)
    }

    /// Module tabs on both sides of the camera, actions at the far right,
    /// so nothing sits under the housing and no tab is ever cut off. When
    /// the tabs float in their own bar, only the pet and the battery stay here.
    private var header: some View {
        let modules = floatingTabs ? [] : notch.modules
        let split = (modules.count + 1) / 2
        return HStack(spacing: 0) {
            if petShown, notch.activeModule.showsPet {
                // Down a little, so its antenna never touches the screen's edge.
                NotchPet(size: 18)
                    .offset(y: 3)
                    .padding(.trailing, 4)
            }
            tabStrip(Array(modules.prefix(split)))
                .frame(maxWidth: .infinity, alignment: .leading)
            Color.clear.frame(width: cameraWidth)
            HStack(spacing: 10) {
                tabStrip(Array(modules.dropFirst(split)))
                    .layoutPriority(1)
                Spacer(minLength: 4)
                if showBattery { NotchBatteryBadge() }
                if !floatingTabs {
                    if showSearch { NotchSearchButton(size: 26) }
                    if showGear { NotchGearButton(size: 26) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    /// One run of tabs. It scrolls when even half the modules do not fit,
    /// and fades at the edges instead of cutting an icon in half.
    private func tabStrip(_ modules: [NotchModule]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 2) {
                ForEach(modules) { module in
                    Button {
                        notch.select(module)
                    } label: {
                        Image(systemName: module.symbol)
                            .font(.nex(size: 13, weight: .semibold))
                            .frame(width: 29, height: 26)
                            .foregroundStyle(notch.activeModule == module ? .white : .white.opacity(0.5))
                            .background {
                                if notch.activeModule == module {
                                    Capsule().fill(.white.opacity(0.16))
                                        .matchedGeometryEffect(id: "tab", in: tabs)
                                }
                            }
                    }
                    .buttonStyle(.nexPress)
                    .help(module.title)
                    .contextMenu {
                        Button("Hide \(module.title) from the notch") { notch.hide(module) }
                            .disabled(notch.modules.count <= 1)
                    }
                }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .fixedSize(horizontal: false, vertical: true)
        // As wide as its tabs when there is room; a scroll view alone asks
        // for no width and loses it to whatever sits beside it.
        .frame(minWidth: min(CGFloat(modules.count) * 31, 62), idealWidth: CGFloat(modules.count) * 31,
               maxWidth: CGFloat(modules.count) * 31)
        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.015),
                                     .init(color: .black, location: 0.97), .init(color: .clear, location: 1)],
                             startPoint: .leading, endPoint: .trailing))
    }

    @ViewBuilder
    private var content: some View {
        switch notch.activeModule {
        case .home: NotchHomeModule()
        case .media: NotchMediaModule(large: true)
        case .calendar: NotchCalendarModule()
        case .shelf: NotchShelfModule()
        case .clipboard: NotchClipboardModule()
        case .system: NotchSystemModule()
        case .timer: NotchFocusModule()
        case .claude: NotchClaudeModule()
        case .todos: NotchTodosModule()
        case .weather: NotchWeatherModule()
        case .notes: NotchNotesModule()
        case .apps: NotchAppsModule()
        case .developer: NotchDeveloperModule()
        case .translate: NotchTranslateModule()
        case .screenTime: NotchScreenTimeModule()
        case .bluetooth: NotchBluetoothModule()
        case .agents: NotchAgentsModule()
        case .displays: NotchDisplaysModule()
        case .windows: NotchWindowsModule()
        case .ask: NotchAskModule()
        }
    }
}

/// The tabs in a capsule of their own under the open notch: every module,
/// then Circle to Search and Settings past a divider. It scrolls when the
/// modules outgrow the notch's width.
private struct NotchTabBar: View {
    @EnvironmentObject private var notch: NotchService
    @AppStorage(DefaultsKey.notchShowSearch) private var showSearch = true
    @AppStorage(DefaultsKey.notchShowGear) private var showGear = true
    @AppStorage(DefaultsKey.notchShadow) private var shadow = true
    let maxWidth: CGFloat
    @Namespace private var tabs

    private static let tab: CGFloat = 34

    var body: some View {
        let modules = notch.modules
        let search = showSearch && AppFeature.screenOCR.isAvailable
        let actions = (search ? 1 : 0) + (showGear ? 1 : 0)
        let actionsWidth = actions == 0 ? 0 : CGFloat(actions) * (Self.tab + 2) + 17
        let stripWidth = min(CGFloat(modules.count) * (Self.tab + 2) + Self.labelWidth(notch.activeModule),
                             maxWidth - 12 - actionsWidth)
        HStack(spacing: 2) {
            ScrollViewReader { reader in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 2) {
                        ForEach(modules) { tab($0).id($0) }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                // The page on show is always in view, its name whole.
                .onAppear { reader.scrollTo(notch.activeModule, anchor: .center) }
                .onChange(of: notch.activeModule) { _, module in
                    withAnimation(AppAppearanceController.shared.motion.spring) { reader.scrollTo(module, anchor: .center) }
                }
            }
            .frame(width: stripWidth)
            if actions > 0 {
                Capsule().fill(.white.opacity(0.14)).frame(width: 1, height: 18).padding(.horizontal, 8)
                if search { NotchSearchButton(size: Self.tab) }
                if showGear { NotchGearButton(size: Self.tab) }
            }
        }
        .padding(.horizontal, 5)
        .frame(height: NotchMetrics.tabBarHeight)
        .background {
            NotchBackgroundView(expanded: true, revision: notch.preferencesRevision)
                .clipShape(Capsule())
        }
        .overlay(Capsule().strokeBorder(.white.opacity(0.09), lineWidth: 0.5))
        .shadow(color: .black.opacity(shadow ? 0.3 : 0), radius: 10, y: 4)
        .environment(\.colorScheme, .dark)
    }

    /// What the active tab's name adds to the strip.
    private static func labelWidth(_ module: NotchModule) -> CGFloat {
        let font = NSFont.systemFont(ofSize: NexType.snapped(12, weight: .semibold) * NexType.factor, weight: .semibold)
        return ceil((module.title as NSString).size(withAttributes: [.font: font]).width) + 6 + 22
    }

    private func tab(_ module: NotchModule) -> some View {
        let active = notch.activeModule == module
        return Button {
            notch.select(module)
        } label: {
            // The page on show says its name; the others stay symbols.
            HStack(spacing: 6) {
                Image(systemName: module.symbol)
                    .font(.nex(size: 14, weight: .semibold))
                if active {
                    Text(module.title)
                        .font(.nex(size: 12, weight: .semibold))
                        .lineLimit(1)
                        .fixedSize()
                        .transition(.opacity)
                }
            }
            .foregroundStyle(active ? .white : .white.opacity(0.6))
            .frame(minWidth: Self.tab, minHeight: Self.tab)
            .padding(.horizontal, active ? 11 : 0)
            .background {
                if active {
                    Capsule().fill(.white.opacity(0.17))
                        .matchedGeometryEffect(id: "tab", in: tabs)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.nexPress)
        .help(module.title)
        .accessibilityLabel(module.title)
        .accessibilityAddTraits(active ? .isSelected : [])
        .contextMenu {
            Button("Hide \(module.title) from the notch") { notch.hide(module) }
                .disabled(notch.modules.count <= 1)
        }
    }
}

/// Circle to Search, from the open notch.
private struct NotchSearchButton: View {
    let size: CGFloat

    var body: some View {
        Button {
            NotchService.shared.collapse()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                ScreenTextService.shared.captureAndSearch()
            }
        } label: {
            Image(systemName: "magnifyingglass")
                .font(.nex(size: 13, weight: .semibold))
                .foregroundStyle(.white.opacity(0.6))
                .frame(width: size, height: size)
                .contentShape(Rectangle())
        }
        .buttonStyle(.nexPress)
        .help("Circle to Search: select anything on screen and search its text")
    }
}

/// The notch's own settings page.
private struct NotchGearButton: View {
    let size: CGFloat

    var body: some View {
        Button {
            NotchService.shared.collapse()
            SettingsRouter.shared.page = .notch
            appDelegate()?.openSettingsWindow()
        } label: {
            Image(systemName: "gearshape.fill")
                .font(.nex(size: 13, weight: .semibold))
                .foregroundStyle(.white.opacity(0.6))
                .frame(width: size, height: size)
                .contentShape(Rectangle())
        }
        .buttonStyle(.nexPress)
        .help("Notch settings")
    }
}

/// A module's slot, laid straight on the notch's black: no box around it,
/// only room.
struct NotchCard<Content: View>: View {
    /// Centred in the height it is given; a page that lists things starts
    /// at the top.
    var alignment: Alignment = .leading
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(.horizontal, 4 * AppAppearanceController.shared.layoutDensity.scale)
            .padding(.vertical, 2 * AppAppearanceController.shared.layoutDensity.scale)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
    }
}

private struct NotchBatteryBadge: View {
    @ObservedObject private var monitor = SystemMonitor.shared

    var body: some View {
        if let power = monitor.snapshot.power, power.hasBattery, let percent = power.chargePercent {
            HStack(spacing: 4) {
                Text("\(percent)%")
                    .font(.nex(size: 11, weight: .semibold).monospacedDigit())
                    .contentTransition(.numericText())
                Image(systemName: power.isCharging ? "battery.100percent.bolt" : batterySymbol(percent))
                    .font(.nex(size: 13))
                    .foregroundStyle(percent <= 20 && !power.isCharging ? .red : .white)
            }
            .foregroundStyle(.white.opacity(0.85))
            .lineLimit(1)
            .fixedSize()
        }
    }

    private func batterySymbol(_ percent: Int) -> String {
        switch percent {
        case ..<13: "battery.0percent"
        case ..<38: "battery.25percent"
        case ..<63: "battery.50percent"
        case ..<88: "battery.75percent"
        default: "battery.100percent"
        }
    }
}

// MARK: - Modules

/// Home shows the cards the person picked, in their order; music takes a
/// wider slot because it carries artwork and controls.
private struct NotchHomeModule: View {
    @AppStorage(DefaultsKey.notchHomeCards) private var cardsRaw = NotchHomeCard.encode(NotchHomeCard.standard)

    var body: some View {
        let chosen = NotchHomeCard.decode(cardsRaw)
        GeometryReader { proxy in
            let cards = Self.fitting(chosen, in: proxy.size.width)
            HStack(spacing: Self.spacing) {
                ForEach(cards) { card in
                    cardView(card, cards: chosen)
                }
            }
        }
    }

    private static let spacing: CGFloat = 22

    /// The chosen cards that fit side by side, in order. One that would not
    /// fit waits for a wider notch instead of squeezing the rest until their
    /// words collide.
    static func fitting(_ cards: [NotchHomeCard], in width: CGFloat) -> [NotchHomeCard] {
        var used: CGFloat = 0
        var shown: [NotchHomeCard] = []
        for card in cards {
            let need = card.minWidth + (shown.isEmpty ? 0 : spacing)
            guard used + need <= width else { continue }
            used += need
            shown.append(card)
        }
        return shown.isEmpty ? Array(cards.prefix(1)) : shown
    }

    @ViewBuilder
    private func cardView(_ card: NotchHomeCard, cards: [NotchHomeCard]) -> some View {
        Group {
            switch card {
            case .media: NotchMediaModule(large: false)
            case .week: NotchWeekCard()
            case .weather: NotchWeatherModule(compact: true)
            case .focus: NotchFocusMini()
            case .day: NotchDayCard()
            case .todos: NotchTodosMini()
            case .battery: NotchBatteryCard()
            case .rings: NotchRingsCard()
            case .worldClock: NotchWorldClockCard()
            case .water: NotchWaterCard()
            case .moon: NotchMoonCard()
            case .countdown: NotchCountdownCard()
            }
        }
        .frame(minWidth: card.minWidth)
        .contextMenu {
            Button("Remove \(card.title) from Home") {
                cardsRaw = NotchHomeCard.encode(cards.filter { $0 != card })
            }
            .disabled(cards.count <= 1)
        }
    }
}

extension NotchHomeCard {
    /// The narrowest a card reads well at, before its words would wrap or
    /// run into the next card.
    var minWidth: CGFloat {
        switch self {
        case .media: 236
        case .week: 172
        case .weather: 150
        case .focus: 150
        case .day: 170
        case .todos: 150
        case .battery: 110
        case .worldClock: 130
        case .water: 140
        case .moon: 150
        case .countdown: 140
        case .rings:
            CGFloat(RingGauge.shown(UserDefaults.standard.string(forKey: DefaultsKey.notchRingItems) ?? "",
                                    fallback: RingGauge.notchDefault).count) * 46
        }
    }
}

/// The rings the person picked for the notch, the details of the one under
/// the pointer in a line beneath. Readings run only while it is on screen.
private struct NotchRingsCard: View {
    @AppStorage(DefaultsKey.notchRingItems) private var raw = RingGauge.notchDefault
    @AppStorage(DefaultsKey.ringThickness) private var thickness = 3.5
    @State private var hovered: RingGauge?
    @ObservedObject private var store = RingStore.shared

    private var gauges: [RingGauge] { RingGauge.shown(raw, fallback: RingGauge.notchDefault) }

    var body: some View {
        NotchCard {
            VStack(spacing: 8) {
                HStack(spacing: 12) {
                    ForEach(gauges) { gauge in
                        RingView(gauge: gauge, diameter: 34, thickness: thickness, highlighted: hovered == gauge)
                            .contentShape(Rectangle())
                            .onHover { inside in
                                if inside { hovered = gauge } else if hovered == gauge { hovered = nil }
                            }
                            .accessibilityAddTraits(.isButton)
                            .onTapGesture { store.activate(gauge) }
                            .contextMenu {
                                Button("Remove \(gauge.title) from the notch") {
                                    RingGauge.remove(gauge, from: DefaultsKey.notchRingItems, fallback: RingGauge.notchDefault)
                                }
                            }
                    }
                }
                Text(caption)
                    .font(.nex(size: 11))
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(1)
                    .contentTransition(.opacity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear { store.setClient("notch", gauges: Set(gauges)) }
        .onDisappear { store.setClient("notch", gauges: []) }
        .onChange(of: raw) { _, _ in store.setClient("notch", gauges: Set(gauges)) }
    }

    private var caption: String {
        guard let hovered, let reading = store.readings[hovered] else { return "Hover a ring for details" }
        let row = reading.rows.first
        return [hovered.title, row?.label, row?.value].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// The next three to-dos, ticked off with a click.
private struct NotchTodosMini: View {
    @ObservedObject private var reminders = NotchReminders.shared

    var body: some View {
        NotchCard {
            VStack(alignment: .leading, spacing: 6) {
                Label("To-dos", systemImage: "checklist").font(.nex(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(1)
                if reminders.access != .fullAccess {
                    Button("Allow Reminders") { reminders.requestAccess() }
                        .buttonStyle(.nexPress).font(.nex(size: 11)).foregroundStyle(Theme.accent)
                        .lineLimit(1)
                } else if reminders.items.isEmpty {
                    Text("All done").font(.nex(size: 12)).foregroundStyle(.white.opacity(0.6))
                }
                ForEach(reminders.items.prefix(3), id: \.calendarItemIdentifier) { item in
                    HStack(spacing: 6) {
                        Button { reminders.complete(item) } label: {
                            Image(systemName: "circle").accessibilityLabel("Mark as done").font(.nex(size: 12))
                                .foregroundStyle(Color(nsColor: item.calendar.color))
                        }
                        .buttonStyle(.nexPress)
                        Text(item.title ?? "").font(.nex(size: 11, weight: .medium)).lineLimit(1)
                    }
                }
            }
        }
        .onAppear { reminders.refresh() }
    }
}

/// Charge, CPU and memory at a glance.
private struct NotchBatteryCard: View {
    @ObservedObject private var monitor = SystemMonitor.shared

    var body: some View {
        let snapshot = monitor.snapshot
        NotchCard {
            VStack(alignment: .leading, spacing: 8) {
                if let power = snapshot.power, power.hasBattery, let percent = power.chargePercent {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("\(percent)%").font(.nex(size: 24, weight: .bold).monospacedDigit())
                            .contentTransition(.numericText())
                        Image(systemName: power.isCharging ? "bolt.fill" : "battery.75percent")
                            .foregroundStyle(power.isCharging ? .green : .white.opacity(0.6))
                    }
                }
                Text("CPU \(Int((snapshot.cpuUsage ?? 0) * 100))%").font(.nex(size: 11).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.65))
                if let used = snapshot.memoryUsed, let total = snapshot.memoryTotal, total > 0 {
                    Text("Memory \(Int(Double(used) / Double(total) * 100))%").font(.nex(size: 11).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.65))
                }
            }
        }
    }
}

private struct NotchMediaModule: View {
    @EnvironmentObject private var notch: NotchService
    let large: Bool

    var body: some View {
        NotchCard {
            if let playing = notch.nowPlaying {
                HStack(spacing: 14) {
                    artwork
                        .accessibilityAddTraits(.isButton)
                        .onTapGesture { notch.openPlayer() }
                    VStack(alignment: .leading, spacing: large ? 8 : 6) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(playing.title ?? "Unknown title")
                                .font(.nex(size: large ? 16 : 13, weight: .semibold))
                                .lineLimit(1)
                            Text(playing.artist ?? RadialNowPlayingApplication.name(for: playing) ?? "")
                                .font(.nex(size: large ? 13 : 11))
                                .foregroundStyle(.white.opacity(0.6))
                                .lineLimit(1)
                        }
                        if large { NotchTrackProgress(snapshot: playing, playing: notch.isPlaying) }
                        controls
                            .padding(.leading, -5)
                    }
                    if large {
                        Spacer(minLength: 8)
                        NotchWaveform(playing: notch.isPlaying)
                            .frame(width: 26, height: 20)
                    }
                }
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "music.note")
                        .font(.nex(size: large ? 40 : 32, weight: .medium))
                        .foregroundStyle(.white.opacity(0.85))
                    Text("Nothing playing")
                        .font(.nex(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.6))
                    NotchChip(title: "Play", symbol: "play.fill") { notch.media(.playPause) }
                        .help("Resume the last player")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var artwork: some View {
        // As big as the notch's height allows, so a tall notch is not left
        // with a stamp of a cover in a field of black.
        let room = NotchService.shared.contentHeight
        let side = large ? min(150, max(56, (room * 0.82).rounded())) : min(120, max(56, (room * 0.62).rounded()))
        return Group {
            if let image = notch.artwork {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    Color.white.opacity(0.08)
                    Image(systemName: "music.note").font(.nex(size: side / 3)).foregroundStyle(.white.opacity(0.6))
                }
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: large ? 14 : 11, style: .continuous))
        .scaleEffect(notch.isPlaying ? 1 : 0.94)
        .animation(AppAppearanceController.shared.motion.spring, value: notch.isPlaying)
    }

    private var controls: some View {
        HStack(spacing: large ? 14 : 6) {
            mediaButton("backward.fill", .previousTrack)
            mediaButton(notch.isPlaying ? "pause.fill" : "play.fill", .playPause, size: large ? 28 : 24)
            mediaButton("forward.fill", .nextTrack)
        }
    }

    private func mediaButton(_ symbol: String, _ key: RadialMenuMediaKey, size: CGFloat = 19) -> some View {
        Button {
            notch.media(key)
        } label: {
            Image(systemName: symbol).accessibilityLabel(key == .playPause ? (notch.isPlaying ? "Pause" : "Play") : key == .previousTrack ? "Previous track" : "Next track")
                .font(.nex(size: size, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: size + 10, height: size + 12)
                .contentShape(Rectangle())
        }
        .buttonStyle(.nexPress)
    }
}

/// Month, the week around today, and what comes next.
private struct NotchWeekCard: View {
    @EnvironmentObject private var notch: NotchService

    var body: some View {
        NotchCard {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text(Date(), format: .dateTime.month(.abbreviated))
                        .font(.nex(size: 22, weight: .bold))
                    Spacer()
                }
                weekStrip
                nextEvent
            }
        }
    }

    private var weekStrip: some View {
        ViewThatFits(in: .horizontal) {
            days(-2...3)
            days(-1...1)
            days(0...0)
        }
    }

    private func days(_ range: ClosedRange<Int>) -> some View {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let days = range.compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
        return HStack(spacing: 4) {
            ForEach(days, id: \.self) { day in
                let isToday = day == today
                VStack(spacing: 4) {
                    Text(isToday ? day.formatted(.dateTime.weekday(.abbreviated)).uppercased()
                                 : day.formatted(.dateTime.weekday(.narrow)))
                        .font(.nex(size: 10, weight: isToday ? .bold : .medium))
                        .foregroundStyle(isToday ? Theme.accent : .white.opacity(0.45))
                        .fixedSize()
                    Text(day, format: .dateTime.day())
                        .font(.nex(size: 17, weight: isToday ? .bold : .medium).monospacedDigit())
                        .foregroundStyle(isToday ? Theme.accent : .white.opacity(0.85))
                        .fixedSize()
                }
                .frame(minWidth: 24, maxWidth: .infinity)
            }
        }
    }

    @ViewBuilder
    private var nextEvent: some View {
        if notch.calendarAccess != .fullAccess {
            Button("Show events") { notch.requestCalendarAccess() }
                .buttonStyle(.nexPress)
                .font(.nex(size: 11, weight: .medium))
                .foregroundStyle(Theme.accent)
        } else if let event = notch.events.first {
            HStack(spacing: 6) {
                Capsule().fill(Color(nsColor: event.calendar.color)).frame(width: 3, height: 22)
                VStack(alignment: .leading, spacing: 0) {
                    Text(event.title ?? "Event").font(.nex(size: 11, weight: .semibold)).lineLimit(1)
                    Text(event.startDate, format: .relative(presentation: .named))
                        .font(.nex(size: 10)).foregroundStyle(.white.opacity(0.6))
                }
            }
        } else {
            Label("No more events today", systemImage: "calendar.badge.checkmark")
                .font(.nex(size: 11))
                .foregroundStyle(.white.opacity(0.6))
        }
    }
}

private struct NotchCalendarModule: View {
    @EnvironmentObject private var notch: NotchService

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 22) {
                NotchWeekCard().frame(width: 210)
                NotchDayCard().frame(width: 170)
                events.frame(minWidth: 180)
            }
            HStack(spacing: 22) {
                NotchWeekCard().frame(width: 210)
                events.frame(minWidth: 180)
            }
            NotchWeekCard()
        }
        .frame(maxHeight: .infinity)
    }

    private var events: some View {
        NotchCard {
            if notch.calendarAccess != .fullAccess {
                NexEmptyState(symbol: "calendar", message: "See your next events here",
                              actionTitle: "Allow Calendar") { notch.requestCalendarAccess() }
            } else if notch.events.isEmpty {
                Label("Nothing else today or tomorrow", systemImage: "sparkles")
                    .font(.nex(size: 12))
                    .foregroundStyle(.white.opacity(0.6))
            } else {
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(notch.events, id: \.eventIdentifier) { event in
                        HStack(spacing: 8) {
                            Capsule().fill(Color(nsColor: event.calendar.color)).frame(width: 3, height: 20)
                            Text(event.title ?? "Event").font(.nex(size: 12, weight: .medium)).lineLimit(1)
                            Spacer()
                            Text(event.startDate, format: .dateTime.hour().minute())
                                .font(.nex(size: 11).monospacedDigit())
                                .foregroundStyle(.white.opacity(0.6))
                        }
                    }
                }
            }
        }
    }
}

private struct NotchShelfModule: View {
    @EnvironmentObject private var notch: NotchService
    @ObservedObject private var shelf = ShelfService.shared
    @State private var hovered: UUID?

    var body: some View {
        if notch.isDropTargeted {
            NotchDropActionsBar()
                .transition(.opacity.combined(with: .scale(scale: 0.97)))
        } else {
            shelfCard
        }
    }

    private var shelfCard: some View {
        NotchCard {
            if shelf.items.isEmpty {
                VStack(spacing: 5) {
                    Image(systemName: "tray")
                        .font(.nex(size: 28, weight: .medium))
                        .foregroundStyle(.white.opacity(0.8))
                        .padding(.bottom, 3)
                    Text("Shelf is empty")
                        .font(.nex(size: 15, weight: .semibold))
                    Text("Drag files here to keep them for later")
                        .font(.nex(size: 11))
                        .foregroundStyle(.white.opacity(0.6))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background {
                    RoundedRectangle(cornerRadius: NexRadius.scaled(18), style: .continuous)
                        .strokeBorder(.white.opacity(0.2), style: StrokeStyle(lineWidth: 1.5, dash: [7, 5]))
                }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(shelf.items) { item in
                            VStack(spacing: 4) {
                                Image(nsImage: item.icon)
                                    .resizable()
                                    .aspectRatio(contentMode: .fit)
                                    .frame(width: 56, height: 56)
                                Text(item.title)
                                    .font(.nex(size: 10))
                                    .lineLimit(1)
                                    .frame(width: 72)
                            }
                            // Hover shows a remove button; right-click has the rest.
                            .overlay(alignment: .topTrailing) {
                                if hovered == item.id {
                                    Button { withAnimation(AppAppearanceController.shared.motion.spring) { shelf.removeItem(item.id) } } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .font(.nex(size: 16))
                                            .symbolRenderingMode(.palette)
                                            .foregroundStyle(.black, .white.opacity(0.9))
                                    }
                                    .buttonStyle(.nexPress)
                                    .help("Remove from the shelf")
                                    .offset(x: -2, y: -4)
                                    .transition(.scale.combined(with: .opacity))
                                }
                            }
                            .onHover { inside in
                                withAnimation(AppAppearanceController.shared.motion.spring) { hovered = inside ? item.id : (hovered == item.id ? nil : hovered) }
                            }
                            .contextMenu {
                                Button("Remove from the shelf") { shelf.removeItem(item.id) }
                                Button("Clear the shelf") { shelf.clear() }
                            }
                            .onDrag { Self.provider(for: item) }
                        }
                    }
                }
            }
        }
    }

    private static func provider(for item: ShelfService.Item) -> NSItemProvider {
        switch item.payload {
        case let .file(url): return NSItemProvider(object: url as NSURL)
        case let .link(url): return NSItemProvider(object: url as NSURL)
        case let .text(text): return NSItemProvider(object: text as NSString)
        case .batch: return NSItemProvider()
        }
    }
}

private struct NotchClipboardModule: View {
    @EnvironmentObject private var notch: NotchService
    @ObservedObject private var history = ClipboardHistoryService.shared
    @State private var imagesOnly = false
    /// Clearing takes a second click, so one stray click loses nothing.
    @State private var clearArmed = false

    var body: some View {
        let all = history.entries
        let entries = Array((imagesOnly ? all.filter { $0.kind == .image } : all).prefix(24))
        VStack(alignment: .leading, spacing: 10) {
            header(count: all.count)
            if entries.isEmpty {
                NexEmptyState(symbol: imagesOnly ? "photo" : "doc.on.clipboard",
                              message: imagesOnly ? "No copied images yet" : "Copied items show up here, ready to paste or drag")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.vertical) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 8)], spacing: 8) {
                        ForEach(entries) { row($0) }
                    }
                    .padding(.bottom, 10)
                }
                .scrollIndicators(.never)
                // The last row fades out where it is cut, a cue that it scrolls.
                .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.82),
                                             .init(color: .clear, location: 1)],
                                     startPoint: .top, endPoint: .bottom))
            }
        }
        .padding(.horizontal, 4)
    }

    private func header(count: Int) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Clipboard").font(.nex(size: 15, weight: .bold))
                Text(count == 1 ? "1 item" : "\(count) items")
                    .font(.nex(size: 11).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.6))
                    .contentTransition(.numericText())
            }
            Spacer()
            roundButton("magnifyingglass", help: "Search the whole history") {
                notch.collapse()
                history.showHistoryWindow()
            }
            roundButton(imagesOnly ? "photo.fill" : "photo", active: imagesOnly,
                        help: imagesOnly ? "Show everything" : "Only images") {
                withAnimation(AppAppearanceController.shared.motion.spring) { imagesOnly.toggle() }
            }
            roundButton("trash", tint: clearArmed ? .red : nil,
                        help: clearArmed ? "Click again to clear everything not pinned" : "Clear everything not pinned") {
                guard clearArmed else {
                    clearArmed = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { clearArmed = false }
                    return
                }
                clearArmed = false
                withAnimation(AppAppearanceController.shared.motion.spring) { history.clearRecent() }
            }
            .disabled(count == 0)
        }
    }

    private func roundButton(_ symbol: String, active: Bool = false, tint: Color? = nil, help: String,
                             action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.nex(size: 12, weight: .semibold))
                .foregroundStyle(active ? Color.black : tint ?? Color.white.opacity(0.85))
                .frame(width: 30, height: 30)
                .background(Circle().fill(active ? Color.white : (tint ?? .white).opacity(tint == nil ? 0.1 : 0.2)))
                .contentShape(Circle())
        }
        .buttonStyle(.nexPress)
        .help(help)
    }

    /// One clip: what it shows, what kind it is and when, and a copy button.
    /// A click pastes it; it drags into any app.
    private func row(_ entry: ClipboardHistoryEntry) -> some View {
        let type = entry.contentType
        return HStack(spacing: 10) {
            thumbnail(entry, type)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.kind == .image ? "Image \(entry.imageDimensionsLabel)" : entry.preview)
                    .font(.nex(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.92))
                    .lineLimit(1)
                HStack(spacing: 4) {
                    Text(type.rawValue.capitalized).foregroundStyle(Theme.accent)
                    if entry.isPinned { Image(systemName: "pin.fill") }
                    Text("·")
                    Text(entry.copiedAt, format: .relative(presentation: .numeric, unitsStyle: .abbreviated))
                }
                .font(.nex(size: 10, weight: .medium))
                .foregroundStyle(.white.opacity(0.6))
                .lineLimit(1)
            }
            Spacer(minLength: 4)
            Button {
                NexHaptic.tap()
                history.copy(entry) { _ in }
            } label: {
                Image(systemName: "doc.on.doc")
                    .font(.nex(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.8))
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(.white.opacity(0.08)))
                    .contentShape(Circle())
            }
            .buttonStyle(.nexPress)
            .help("Copy without pasting")
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: NexRadius.scaled(12), style: .continuous).fill(.white.opacity(0.06)))
        .contentShape(RoundedRectangle(cornerRadius: NexRadius.scaled(12), style: .continuous))
        .accessibilityAddTraits(.isButton)
        .onTapGesture { notch.paste(entry) }
        .help("Click to paste, or drag it into any app")
        .onDrag { Self.provider(for: entry) }
        .contextMenu {
            Button(entry.isPinned ? "Unpin" : "Pin") { history.togglePin(entry) }
            Button("Remove") { history.remove(entry) }
        }
    }

    private func thumbnail(_ entry: ClipboardHistoryEntry, _ type: ClipboardContentType) -> some View {
        Group {
            if entry.kind == .image, let name = entry.imageFile, let image = ClipboardImageStore.thumbnail(named: name) {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: type.symbol)
                    .font(.nex(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.75))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.white.opacity(0.08))
            }
        }
        .frame(width: 38, height: 38)
        .clipShape(RoundedRectangle(cornerRadius: NexRadius.scaled(10), style: .continuous))
    }

    /// What a clip drags out as: its text, its image file or its files.
    private static func provider(for entry: ClipboardHistoryEntry) -> NSItemProvider {
        switch entry.kind {
        case .text: return NSItemProvider(object: entry.text as NSString)
        case .image:
            if let name = entry.imageFile, let url = ClipboardImageStore.directory?.appendingPathComponent(name) {
                return NSItemProvider(contentsOf: url) ?? NSItemProvider()
            }
            return NSItemProvider()
        case .files:
            return entry.filePaths.first.map { NSItemProvider(object: URL(fileURLWithPath: $0) as NSURL) } ?? NSItemProvider()
        }
    }
}

private struct NotchSystemModule: View {
    @ObservedObject private var monitor = SystemMonitor.shared

    var body: some View {
        let snapshot = monitor.snapshot
        HStack(spacing: 18) {
            ring("CPU", snapshot.cpuUsage ?? 0, detail: snapshot.cpuTemperature.map { "\(Int($0))°" })
            ring("Memory", memoryFraction(snapshot), detail: nil)
            if let power = snapshot.power, power.hasBattery, let percent = power.chargePercent {
                ring("Battery", Double(percent) / 100,
                     detail: power.isCharging ? "Charging" : power.systemWatts.map { "\(Int($0.rounded())) W" },
                     rule: .low)
            }
            NotchCard {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Devices").font(.nex(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.6))
                    if snapshot.peripheralBatteries.isEmpty {
                        Text("No devices").font(.nex(size: 11)).foregroundStyle(.white.opacity(0.6))
                    }
                    ForEach(snapshot.peripheralBatteries.prefix(4)) { device in
                        HStack {
                            Text(device.name).font(.nex(size: 11)).lineLimit(1)
                            Spacer()
                            Text("\(device.percent)%").font(.nex(size: 11, weight: .semibold).monospacedDigit())
                                .foregroundStyle(device.percent <= 20 ? .red : .white)
                        }
                    }
                }
            }
        }
    }

    private func memoryFraction(_ snapshot: SystemSnapshot) -> Double {
        guard let used = snapshot.memoryUsed, let total = snapshot.memoryTotal, total > 0 else { return 0 }
        return Double(used) / Double(total)
    }

    private func ring(_ title: String, _ value: Double, detail: String?, rule: NexTone.Rule = .high) -> some View {
        NotchCard {
            VStack(spacing: 6) {
                ZStack {
                    Circle().stroke(.white.opacity(0.1), lineWidth: 6)
                    Circle().trim(from: 0, to: min(1, max(0, value)))
                        .stroke(NexTone.fill(value, rule: rule, base: .white), style: StrokeStyle(lineWidth: 6, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Text("\(Int(value * 100))%")
                        .font(.nex(size: 12, weight: .bold).monospacedDigit())
                        .contentTransition(.numericText())
                }
                .frame(width: 58, height: 58)
                Text(detail.map { "\(title) · \($0)" } ?? title)
                    .font(.nex(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 112)
        .animation(AppAppearanceController.shared.motion.spring, value: value)
    }
}

private struct NotchFocusMini: View {
    @EnvironmentObject private var notch: NotchService

    private var running: Bool { notch.focus.endsAt.map { $0 > Date() } ?? false }

    var body: some View {
        NotchCard {
            VStack(alignment: .leading, spacing: 3) {
                Image(systemName: "moon.fill")
                    .font(.nex(size: 24, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                HStack(spacing: 10) {
                    Text("Focus").font(.nex(size: 18, weight: .bold)).lineLimit(1)
                    Button {
                        NexHaptic.tap()
                        running ? notch.stopFocus() : notch.startFocus()
                    } label: {
                        Image(systemName: running ? "stop.fill" : "play.fill")
                            .font(.nex(size: 11, weight: .bold))
                            .foregroundStyle(running ? .white : .black)
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(running ? Color.white.opacity(0.14) : Color.white))
                            .contentShape(Circle())
                    }
                    .buttonStyle(.nexPress)
                    .help(running ? "Stop the session" : "Start \(notch.focus.minutes) minutes of focus")
                }
                .padding(.top, 4)
                if let endsAt = notch.focus.endsAt, running {
                    Text(timerInterval: Date()...max(Date(), endsAt), countsDown: true)
                        .font(.nex(size: 12, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.8))
                } else {
                    Text("Ready to focus").font(.nex(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.6))
                        .lineLimit(1)
                }
                (Text("\(notch.focus.minutes)m · \(notch.focus.sessionsToday * notch.focus.minutes)m today  ")
                    + Text(Image(systemName: "flame.fill")) + Text(" \(notch.focus.streak)"))
                    .font(.nex(size: 11).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(1)
                    .help("Session length · minutes focused today · days in a row")
            }
        }
    }
}

private struct NotchFocusModule: View {
    @EnvironmentObject private var notch: NotchService

    private var running: Bool { notch.focus.endsAt.map { $0 > Date() } ?? false }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 22) {
                timer
                stats.frame(width: 180)
            }
            timer
        }
        .frame(maxHeight: .infinity)
    }

    private var timer: some View {
        NotchCard {
            HStack(spacing: 22) {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let total = Double(notch.focus.minutes * 60)
                    let left = notch.focus.endsAt.map { max(0, $0.timeIntervalSince(context.date)) } ?? total
                    ZStack {
                        Circle().stroke(.white.opacity(0.08), lineWidth: 9)
                        Circle().trim(from: 0, to: total > 0 ? left / total : 0)
                            .stroke(Color.white, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .animation(.linear(duration: 1), value: left)
                        VStack(spacing: 2) {
                            Text(Duration.seconds(left).formatted(.time(pattern: .minuteSecond)))
                                .font(.nex(size: 22, weight: .bold, design: .rounded).monospacedDigit())
                                .contentTransition(.numericText(countsDown: true))
                            Text(running ? "focusing" : "ready")
                                .font(.nex(size: 10, weight: .medium))
                                .foregroundStyle(.white.opacity(0.6))
                        }
                    }
                    .frame(width: ring, height: ring)
                }
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 6) {
                        ForEach([15, 25, 50], id: \.self) { minutes in
                            NotchChip(title: "\(minutes)m", selected: notch.focus.minutes == minutes) {
                                notch.startFocus(minutes: minutes)
                            }
                        }
                    }
                    NotchChip(title: running ? "Stop session" : "Start focus",
                              symbol: running ? "stop.fill" : "play.fill",
                              prominent: !running) {
                        running ? notch.stopFocus() : notch.startFocus()
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// The ring as large as the page's height allows, up to 112 points.
    private var ring: CGFloat { min(112, NotchService.shared.contentHeight - 8) }

    private var stats: some View {
        NotchCard {
            VStack(alignment: .leading, spacing: 10) {
                stat("flame.fill", notch.focus.streak, "day streak", .white.opacity(0.5))
                stat("checkmark.circle.fill", notch.focus.sessionsToday, "sessions today", .white.opacity(0.5))
                stat("clock.fill", notch.focus.sessionsToday * notch.focus.minutes, "min focused", .white.opacity(0.5))
            }
        }
    }

    private func stat(_ symbol: String, _ value: Int, _ caption: String, _ tint: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.nex(size: 13, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 18)
            Text("\(value)")
                .font(.nex(size: 17, weight: .bold, design: .rounded).monospacedDigit())
                .contentTransition(.numericText())
            Text(caption)
                .font(.nex(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.6))
        }
    }
}

/// A capsule button for the notch's dark ground: quiet by default, the
/// accent when selected or prominent.
struct NotchChip: View {
    let title: String
    var symbol: String?
    var selected = false
    var prominent = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button {
            NexHaptic.tap()
            action()
        } label: {
            HStack(spacing: 5) {
                if let symbol { Image(systemName: symbol).font(.nex(size: 11, weight: .bold)) }
                if !title.isEmpty {
                    Text(title).font(.nex(size: 13, weight: .semibold)).lineLimit(1).fixedSize()
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 32)
            .foregroundStyle(prominent || selected ? .white : .white.opacity(0.8))
            .background {
                Capsule().fill(prominent ? AnyShapeStyle(Theme.accent)
                               : selected ? AnyShapeStyle(Theme.accent.opacity(0.35))
                               : AnyShapeStyle(Color.white.opacity(hovering ? 0.16 : 0.1)))
            }
            .overlay(Capsule().strokeBorder(.white.opacity(prominent ? 0.25 : 0.06), lineWidth: 0.5))
        }
        .buttonStyle(.nexPress)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

private struct NotchClaudeModule: View {
    @ObservedObject private var store = ClaudeUsageStore.shared

    var body: some View {
        HStack(spacing: 22) {
            if store.accounts.isEmpty {
                NotchCard {
                    NexEmptyState(symbol: "sparkle", message: "Add a Claude account to see its limits here",
                                  actionTitle: "Add account") {
                        NotchService.shared.collapse()
                        appDelegate()?.showPanel(section: .claude)
                    }
                }
            }
            ForEach(store.accounts.prefix(2)) { account in
                NotchCard {
                    let snapshot = store.states[account.id]?.snapshot
                    HStack(spacing: 14) {
                        let session = (snapshot?.session.percent(at: Date()) ?? 0) / 100
                        ZStack {
                            Circle().stroke(.white.opacity(0.1), lineWidth: 7)
                            Circle().trim(from: 0, to: min(1, session))
                                .stroke(NexTone.fill(session, base: .white),
                                        style: StrokeStyle(lineWidth: 7, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                            Text("\(Int(session * 100))%").font(.nex(size: 14, weight: .bold).monospacedDigit())
                        }
                        .frame(width: 76, height: 76)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(account.label).font(.nex(size: 13, weight: .semibold)).lineLimit(1)
                            if let resets = snapshot?.session.resetsAt {
                                Text("Resets \(resets, format: .relative(presentation: .named))")
                                    .font(.nex(size: 11)).foregroundStyle(.white.opacity(0.6))
                            }
                            let weekly = (snapshot?.weekly.percent(at: Date()) ?? 0) / 100
                            Text("Week \(Int(weekly * 100))%").font(.nex(size: 11)).foregroundStyle(.white.opacity(0.6))
                            ProgressView(value: min(1, weekly)).tint(NexTone.fill(weekly, base: .white))
                        }
                    }
                }
            }
        }
    }
}
