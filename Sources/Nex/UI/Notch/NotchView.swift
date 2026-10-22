import AppKit
import EventKit
import SwiftUI
import UniformTypeIdentifiers

/// The whole notch: one shape that morphs between the closed island over
/// the camera and the open control centre, with the modules inside.
struct NotchRootView: View {
    @EnvironmentObject private var notch: NotchService
    @ObservedObject private var appearance = AppAppearanceController.shared
    @AppStorage(DefaultsKey.notchFloatingTabs) private var floatingTabs = true
    // Shelf, Clipboard and Claude Code pages grow with what they hold.
    @ObservedObject private var shelf = ShelfService.shared
    @ObservedObject private var clips = ClipboardHistoryService.shared
    @ObservedObject private var agents = AgentBridge.shared

    var body: some View {
        let geometry = notch.geometry
        let notchSize = geometry?.notchRect.size ?? CGSize(width: 190, height: 32)
        let panel = NotchMetrics.panelSize
        let open = notch.openSize
        let wing = notch.drawnWing
        let closed = CGSize(width: notchSize.width + wing * 2, height: notchSize.height)
        let size = notch.isExpanded ? open : closed
        let radius = notch.isExpanded ? NotchMetrics.expandedCornerRadius : NotchMetrics.closedCornerRadius

        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                NotchBackgroundView(expanded: notch.isExpanded, revision: notch.preferencesRevision)
                    .clipShape(NotchShape(bottomRadius: radius, shoulder: notch.isExpanded ? 14 : 6))
                if notch.isExpanded {
                    // The shape opens first; the content follows a beat later
                    // and leaves first, so nothing is squeezed mid-morph.
                    NotchExpandedView(barHeight: notchSize.height, cameraWidth: notchSize.width)
                        .transition(.asymmetric(
                            insertion: .opacity.combined(with: .scale(scale: 0.96, anchor: .top))
                                .combined(with: .modifier(active: NotchBlur(radius: 8), identity: NotchBlur(radius: 0)))
                                .animation(appearance.motion.spring?.delay(0.06)),
                            removal: .opacity.animation(.easeOut(duration: 0.1))))
                } else if notch.hasLiveActivity {
                    NotchActivityView(cameraWidth: notchSize.width, height: notchSize.height, wing: wing)
                        .transition(.opacity.animation(.easeOut(duration: 0.15)))
                }
            }
            .frame(width: size.width, height: size.height)
            .background(NotchVisibleFrame())
            .shadow(color: .black.opacity(notch.isExpanded && UserDefaults.standard.bool(forKey: DefaultsKey.notchShadow) ? 0.35 : 0),
                    radius: 18, y: 8)
            .animation(appearance.motion.spring, value: notch.isExpanded)
            .animation(appearance.motion.spring, value: notch.hasLiveActivity)
            .animation(appearance.motion.spring, value: wing)
            .animation(appearance.motion.spring, value: open)
            .onDrop(of: [.fileURL, .url, .image, .plainText], isTargeted: nil) { providers in
                notch.acceptDrop(providers)
            }
            if notch.isExpanded, floatingTabs {
                NotchTabBar(maxWidth: panel.width - 24)
                    .background(NotchVisibleFrame())
                    .padding(.top, NotchMetrics.tabBarGap)
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .offset(y: -10)).combined(with: .scale(scale: 0.94, anchor: .top))
                            .animation(appearance.motion.spring?.delay(0.08)),
                        removal: .opacity.animation(.easeOut(duration: 0.08))))
            }
            Spacer(minLength: 0)
        }
        .frame(width: panel.width, height: panel.height)
        .coordinateSpace(name: NotchVisibleFrame.space)
        .onPreferenceChange(NotchVisibleFrame.Key.self) { frame in
            MainActor.assumeIsolated { notch.setVisibleFrame(frame) }
        }
        .environment(\.colorScheme, .dark)
        .nexDesign()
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

/// The open notch's content comes into focus as it arrives, the way the
/// Dynamic Island's does, instead of only fading.
private struct NotchBlur: ViewModifier {
    let radius: CGFloat
    func body(content: Content) -> some View { content.blur(radius: radius) }
}

/// A notch outline: square top edge flush with the screen, small concave
/// shoulders where it meets the menu bar, and round bottom corners.
struct NotchShape: Shape {
    var bottomRadius: CGFloat
    var shoulder: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(bottomRadius, shoulder) }
        set {
            bottomRadius = newValue.first
            shoulder = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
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
}

/// Solid black, or glass darkened toward the top so the open notch still
/// reads as growing out of the camera housing. Closed, it is always black,
/// so it disappears into the hardware notch.
private struct NotchBackgroundView: View {
    let expanded: Bool
    let revision: Int
    @AppStorage(DefaultsKey.notchBackground) private var backgroundRaw = NotchBackground.solid.rawValue
    @AppStorage(DefaultsKey.notchTintStrength) private var tint = 1.0
    @AppStorage(DefaultsKey.notchGradientReach) private var reach = 0.6
    @AppStorage(DefaultsKey.notchClearBottom) private var clearBottom = 0.3
    @AppStorage(DefaultsKey.notchGlassDepth) private var depth = 0.5

    var body: some View {
        let glass = expanded && NotchBackground(rawValue: backgroundRaw) == .glass
        ZStack {
            if glass {
                glassLayer
                LinearGradient(stops: [
                    .init(color: .black.opacity(tint), location: 0),
                    .init(color: .black.opacity(tint * 0.92), location: max(0.05, reach * 0.7)),
                    .init(color: .black.opacity(depth * 0.7 * (1 - clearBottom)), location: 1),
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
                .frame(width: wing, height: height)
            Spacer(minLength: cameraWidth)
            trailing
                .frame(width: wing, height: height)
        }
        .padding(.horizontal, 2)
    }

    @AppStorage(DefaultsKey.notchFocusLeft) private var focusLeft = NotchFocusLeft.ring.rawValue
    @AppStorage(DefaultsKey.notchFocusRight) private var focusRight = NotchFocusRight.time.rawValue
    @AppStorage(DefaultsKey.notchMusicLeft) private var musicLeft = NotchMusicLeft.artwork.rawValue
    @AppStorage(DefaultsKey.notchMusicRight) private var musicRight = NotchMusicRight.waveform.rawValue
    @ObservedObject private var recorder = ScreenRecorderService.shared
    @AppStorage(DefaultsKey.pipEnabled) private var pipEnabled = true
    @ObservedObject private var rings = RingStore.shared
    @ObservedObject private var keepAwake = KeepAwakeManager.shared
    @ObservedObject private var agents = AgentBridge.shared

    @ViewBuilder
    private var leading: some View {
        switch notch.closedActivity {
        case .hud:
            if let hud = notch.hud {
                HStack(spacing: 6) {
                    // A moment gets Pip's reaction beside its symbol.
                    if case .note = hud.kind, pipEnabled { NotchPip(size: 17, greets: false) }
                    Image(systemName: hud.symbol)
                        .font(.nex(size: 13, weight: .semibold))
                        .foregroundStyle(hudTint(hud))
                        .contentTransition(.symbolEffect(.replace))
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.trailing, 10)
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
                            Image(systemName: "timer").font(.system(size: 7, weight: .bold))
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
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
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
            Image(systemName: "cup.and.heat.waves.fill")
                .font(.nex(size: 12, weight: .semibold))
                .foregroundStyle(.white)
        case .agents:
            if pipEnabled {
                NotchPip(size: 17, greets: false)
            } else {
                Image(systemName: "terminal").font(.nex(size: 12, weight: .semibold)).foregroundStyle(.white)
            }
        case nil:
            if let gauge = notch.idleLeft { idleItem(gauge).frame(maxWidth: .infinity, alignment: .trailing).padding(.trailing, 6) }
        }
    }

    /// A ring's symbol and value, small, for the wings of an idle notch.
    private func idleItem(_ gauge: RingGauge) -> some View {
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
                    Text(text)
                        .font(.nex(size: 11, weight: .semibold))
                        .foregroundStyle(hudTint(hud))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                } else {
                    GeometryReader { geometry in
                        ZStack(alignment: .leading) {
                            Capsule().fill(.white.opacity(0.18))
                            Capsule().fill(hud.muted ? Color.white.opacity(0.35) : Color.white)
                                .frame(width: max(4, geometry.size.width * min(1, max(0, hud.level))))
                        }
                    }
                    .frame(height: 5)
                    .padding(.horizontal, 8)
                    .animation(AppAppearanceController.shared.motion.spring, value: hud.level)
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
            Text(Duration.seconds(recorder.elapsedSeconds).formatted(.time(pattern: .minuteSecond)))
                .font(.nex(size: 11, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white)
                .contentTransition(.numericText())
        case .agents:
            let waiting = agents.sessions.contains { $0.state == .needsYou }
            Text(waiting ? "needs you" : "\(agents.working) working")
                .font(.nex(size: 10, weight: .semibold))
                .foregroundStyle(waiting ? Color.orange : Color.white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        case .keepAwake:
            if let end = keepAwake.endDate {
                Text(timerInterval: Date()...max(Date(), end), countsDown: true)
                    .font(.nex(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            } else {
                Text("On").font(.nex(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.8))
            }
        case nil:
            if let gauge = notch.idleRight { idleItem(gauge).frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 6) }
        }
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

/// Pip as the notch carries it: says hello as the notch opens, feels what
/// the Mac is doing, and can be poked.
struct NotchPip: View {
    var size: CGFloat
    /// The header's Pip waves hello; the one beside a moment shows the
    /// moment's own reaction instead.
    var greets = true
    @ObservedObject private var brain = PipBrain.shared

    var body: some View {
        PipView(size: size, mood: brain.mood)
            .contentShape(Rectangle())
            .onTapGesture { brain.poke() }
            // Pulled down out of the notch, Pip moves to the desktop.
            .gesture(DragGesture(minimumDistance: 8).onEnded { value in
                guard value.translation.height > 40 else { return }
                NotchService.shared.collapse()
                PipDesktop.shared.release(at: NSEvent.mouseLocation)
            })
            .help("Pip: click to poke, drag down to set it loose on the desktop")
            .onAppear {
                brain.appeared()
                if greets { brain.greet() }
            }
            .onDisappear { brain.disappeared() }
    }
}

/// Four bars that dance while music plays and settle when it stops.
struct NotchWaveform: View {
    let playing: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 15, paused: !playing)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: 2) {
                ForEach(0..<4, id: \.self) { index in
                    let phase = t * (4 + Double(index)) + Double(index) * 1.3
                    let level = playing ? 0.35 + 0.65 * abs(sin(phase)) : 0.2
                    Capsule()
                        .fill(Color.white.opacity(0.9))
                        .frame(width: 2.5)
                        .scaleEffect(y: level, anchor: .center)
                }
            }
        }
    }
}

// MARK: - Open notch

private struct NotchExpandedView: View {
    @EnvironmentObject private var notch: NotchService
    @AppStorage(DefaultsKey.notchShowBattery) private var showBattery = true
    @AppStorage(DefaultsKey.notchShowSearch) private var showSearch = true
    @AppStorage(DefaultsKey.notchShowGear) private var showGear = true
    @AppStorage(DefaultsKey.pipEnabled) private var pipEnabled = true
    let barHeight: CGFloat
    let cameraWidth: CGFloat
    @Namespace private var tabs

    var body: some View {
        VStack(spacing: 8) {
            header
                .frame(height: barHeight)
            ZStack {
                content
                    .id(notch.activeModule)
                    .transition(.asymmetric(insertion: .opacity.combined(with: .scale(scale: 0.98)),
                                            removal: .opacity))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, 26)
        .padding(.bottom, 14)
        .foregroundStyle(.white)
    }

    /// Module tabs on both sides of the camera, actions at the far right,
    /// so nothing sits under the housing and no tab is ever cut off.
    private var header: some View {
        let modules = notch.modules
        let split = (modules.count + 1) / 2
        return HStack(spacing: 0) {
            if pipEnabled {
                NotchPip(size: 18)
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
        let stripWidth = min(CGFloat(modules.count) * (Self.tab + 2), maxWidth - 12 - actionsWidth)
        HStack(spacing: 2) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    ForEach(modules) { tab($0) }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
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

    private func tab(_ module: NotchModule) -> some View {
        let active = notch.activeModule == module
        return Button {
            notch.select(module)
        } label: {
            Image(systemName: module.symbol)
                .font(.nex(size: 14, weight: .semibold))
                .foregroundStyle(active ? .white : .white.opacity(0.5))
                .frame(width: Self.tab, height: Self.tab)
                .background {
                    if active {
                        Circle().fill(.white.opacity(0.17))
                            .matchedGeometryEffect(id: "tab", in: tabs)
                    }
                }
                .contentShape(Circle())
        }
        .buttonStyle(.nexPress)
        .help(module.title)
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
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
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
        let cards = NotchHomeCard.decode(cardsRaw)
        HStack(spacing: 10) {
            ForEach(cards) { card in
                Group {
                    switch card {
                    case .media: NotchMediaModule(large: false).frame(minWidth: 230)
                    case .week: NotchWeekCard()
                    case .weather: NotchWeatherModule(compact: true)
                    case .focus: NotchFocusMini()
                    case .day: NotchDayCard()
                    case .todos: NotchTodosMini()
                    case .battery: NotchBatteryCard()
                    case .rings: NotchRingsCard()
                    }
                }
                .contextMenu {
                    Button("Remove \(card.title) from Home") {
                        cardsRaw = NotchHomeCard.encode(cards.filter { $0 != card })
                    }
                    .disabled(cards.count <= 1)
                }
            }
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

    private var gauges: [RingGauge] { RingGauge.parse(raw, fallback: RingGauge.notchDefault) }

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
                if reminders.access != .fullAccess {
                    Button("Allow Reminders") { reminders.requestAccess() }
                        .buttonStyle(.nexPress).font(.nex(size: 11)).foregroundStyle(Theme.accent)
                } else if reminders.items.isEmpty {
                    Text("All done").font(.nex(size: 12)).foregroundStyle(.white.opacity(0.5))
                }
                ForEach(reminders.items.prefix(3), id: \.calendarItemIdentifier) { item in
                    HStack(spacing: 6) {
                        Button { reminders.complete(item) } label: {
                            Image(systemName: "circle").font(.nex(size: 12))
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
                HStack(spacing: 12) {
                    artwork
                        .onTapGesture { notch.openPlayer() }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(playing.title ?? "Unknown title")
                            .font(.system(size: large ? 15 : 13, weight: .semibold))
                            .lineLimit(1)
                        Text(playing.artist ?? RadialNowPlayingApplication.name(for: playing) ?? "")
                            .font(.system(size: large ? 13 : 11))
                            .foregroundStyle(.white.opacity(0.6))
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        if large { NotchTrackProgress(snapshot: playing, playing: notch.isPlaying) }
                        controls
                    }
                    if large {
                        Spacer()
                        NotchWaveform(playing: notch.isPlaying)
                            .frame(width: 26, height: 20)
                    }
                }
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "music.note")
                        .font(.nex(size: 20))
                        .foregroundStyle(.white.opacity(0.4))
                    Text("Nothing playing")
                        .font(.nex(size: 12))
                        .foregroundStyle(.white.opacity(0.5))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var artwork: some View {
        let side: CGFloat = large ? 104 : 76
        return Group {
            if let image = notch.artwork {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    Color.white.opacity(0.08)
                    Image(systemName: "music.note").font(.system(size: side / 3)).foregroundStyle(.white.opacity(0.6))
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
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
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
                        .font(.nex(size: 20, weight: .bold))
                    Spacer()
                }
                weekStrip
                nextEvent
            }
        }
    }

    private var weekStrip: some View {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let days = (-2...3).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
        return HStack(spacing: 0) {
            ForEach(days, id: \.self) { day in
                let isToday = day == today
                VStack(spacing: 2) {
                    Text(day, format: .dateTime.weekday(.narrow))
                        .font(.nex(size: 9, weight: .medium))
                        .foregroundStyle(.white.opacity(0.45))
                    Text(day, format: .dateTime.day())
                        .font(.nex(size: 14, weight: isToday ? .bold : .medium).monospacedDigit())
                        .foregroundStyle(isToday ? Theme.accent : .white.opacity(0.8))
                }
                .frame(maxWidth: .infinity)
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
                        .font(.nex(size: 10)).foregroundStyle(.white.opacity(0.55))
                }
            }
        } else {
            Label("No more events today", systemImage: "calendar.badge.checkmark")
                .font(.nex(size: 11))
                .foregroundStyle(.white.opacity(0.55))
        }
    }
}

private struct NotchCalendarModule: View {
    @EnvironmentObject private var notch: NotchService

    var body: some View {
        HStack(spacing: 10) {
            NotchWeekCard()
                .frame(width: 210)
            NotchDayCard()
                .frame(width: 170)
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
                                    .foregroundStyle(.white.opacity(0.55))
                            }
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
                VStack(spacing: 6) {
                    Image(systemName: notch.isDropTargeted ? "tray.and.arrow.down.fill" : "tray")
                        .font(.nex(size: 24))
                        .symbolEffect(.bounce, value: notch.isDropTargeted)
                        .foregroundStyle(notch.isDropTargeted ? Theme.accent : .white.opacity(0.4))
                    Text("Drop files here to keep them for later")
                        .font(.nex(size: 12))
                        .foregroundStyle(.white.opacity(0.55))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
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
                                withAnimation(.easeOut(duration: 0.12)) { hovered = inside ? item.id : (hovered == item.id ? nil : hovered) }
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
        .overlay {
            if notch.isDropTargeted {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Theme.accent, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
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

    var body: some View {
        let entries = Array(history.entries.prefix(12))
        if entries.isEmpty {
            NotchCard {
                NexEmptyState(symbol: "doc.on.clipboard", message: "Copied items show up here, ready to paste or drag")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(entries) { entry in
                        Button { notch.paste(entry) } label: { card(entry) }
                            .buttonStyle(.nexPress)
                            .help("Click to paste, or drag it into any app")
                            .onDrag { Self.provider(for: entry) }
                    }
                }
            }
        }
    }

    private func card(_ entry: ClipboardHistoryEntry) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: symbol(entry))
                    .font(.nex(size: 10, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.7))
                Spacer()
                Text(entry.copiedAt, format: .relative(presentation: .numeric, unitsStyle: .narrow))
                    .font(.nex(size: 9))
                    .foregroundStyle(.white.opacity(0.4))
            }
            if entry.kind == .image, let name = entry.imageFile, let image = ClipboardImageStore.thumbnail(named: name) {
                // The picture fills its slot and is cut to it; it never
                // spills over the cards beside it.
                Color.clear
                    .overlay { Image(nsImage: image).resizable().aspectRatio(contentMode: .fill) }
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            } else {
                Text(entry.preview)
                    .font(.nex(size: 11))
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(5)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .padding(10)
        .frame(width: 128, height: 128)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white.opacity(0.08)))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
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

    private func symbol(_ entry: ClipboardHistoryEntry) -> String {
        switch entry.kind {
        case .image: return "photo"
        case .files: return "doc"
        case .text:
            let trimmed = entry.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") { return "link" }
            if trimmed.hasPrefix("#"), trimmed.count == 7 || trimmed.count == 4 { return "paintpalette" }
            return "text.alignleft"
        }
    }
}

private struct NotchSystemModule: View {
    @ObservedObject private var monitor = SystemMonitor.shared

    var body: some View {
        let snapshot = monitor.snapshot
        HStack(spacing: 10) {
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
                        Text("No devices").font(.nex(size: 11)).foregroundStyle(.white.opacity(0.4))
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

    var body: some View {
        NotchCard {
            VStack(alignment: .leading, spacing: 6) {
                Label("Focus", systemImage: "moon.fill")
                    .font(.nex(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                if let endsAt = notch.focus.endsAt {
                    Text(timerInterval: Date()...max(Date(), endsAt), countsDown: true)
                        .font(.nex(size: 22, weight: .bold).monospacedDigit())
                    Button("Stop") { notch.stopFocus() }
                        .buttonStyle(.nexPress)
                        .font(.nex(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.6))
                } else {
                    Text("\(notch.focus.minutes) min")
                        .font(.nex(size: 22, weight: .bold).monospacedDigit())
                    Button("Start") { notch.startFocus() }
                        .buttonStyle(.nexPress)
                        .font(.nex(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                }
                Spacer(minLength: 0)
                Text("\(notch.focus.streak) day streak")
                    .font(.nex(size: 10))
                    .foregroundStyle(.white.opacity(0.45))
            }
        }
    }
}

private struct NotchFocusModule: View {
    @EnvironmentObject private var notch: NotchService

    private var running: Bool { notch.focus.endsAt.map { $0 > Date() } ?? false }

    var body: some View {
        HStack(spacing: 10) {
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
                                    .foregroundStyle(.white.opacity(0.45))
                            }
                        }
                        .frame(width: 112, height: 112)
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
            NotchCard {
                VStack(alignment: .leading, spacing: 10) {
                    stat("flame.fill", notch.focus.streak, "day streak", .white.opacity(0.5))
                    stat("checkmark.circle.fill", notch.focus.sessionsToday, "sessions today", .white.opacity(0.5))
                    stat("clock.fill", notch.focus.sessionsToday * notch.focus.minutes, "min focused", .white.opacity(0.5))
                }
                .frame(maxHeight: .infinity, alignment: .center)
            }
            .frame(width: 180)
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
                .foregroundStyle(.white.opacity(0.55))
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
        HStack(spacing: 10) {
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
