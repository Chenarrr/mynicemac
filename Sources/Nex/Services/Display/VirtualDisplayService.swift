import AppKit
import Combine
import CoreGraphics

/// One virtual display the person has asked for.
struct VirtualDisplaySpec: Codable, Equatable, Identifiable {
    var id: String = UUID().uuidString
    var name: String
    /// Points. The display is created at twice this in pixels when `hiDPI`.
    var width: Int
    var height: Int
    var hiDPI: Bool = true
}

/// Displays that exist only in software: a headless Mac's desktop, a second
/// screen to park windows on, or the surface a Picture in Picture window
/// shows. BetterDisplay calls them dummy displays.
///
/// macOS has no public API for this. `CGVirtualDisplay` and its descriptor
/// classes have been in CoreGraphics for years and are what every tool of this
/// kind uses; they are reached by name here, so an OS that removes them leaves
/// the feature switched off rather than breaking the app.
///
/// A virtual display lives only as long as the object that made it, so the
/// specs are saved and the displays are made again at launch.
@MainActor
final class VirtualDisplayService: ObservableObject {
    static let shared = VirtualDisplayService()

    @Published private(set) var specs: [VirtualDisplaySpec] = []
    /// The live CoreGraphics id of each spec that is currently up.
    @Published private(set) var liveDisplayIDs: [String: CGDirectDisplayID] = [:]
    @Published var lastError: String?

    /// Whether this Mac can make one at all.
    static var isSupported: Bool { VirtualDisplayBridge.isAvailable }

    /// The objects themselves. Releasing one removes its display.
    private var handles: [String: NSObject] = [:]

    private init() {
        specs = Self.loadSpecs()
    }

    /// Makes every saved display that is not up yet. Called at launch and
    /// whenever the list changes.
    func syncWithPreferences() {
        guard Self.isSupported else { return }
        for spec in specs where handles[spec.id] == nil {
            start(spec)
        }
        for (id, _) in handles where !specs.contains(where: { $0.id == id }) {
            handles[id] = nil
            liveDisplayIDs[id] = nil
        }
    }

    func add(_ spec: VirtualDisplaySpec) {
        specs.append(spec)
        persist()
        start(spec)
    }

    func remove(_ spec: VirtualDisplaySpec) {
        specs.removeAll { $0.id == spec.id }
        handles[spec.id] = nil
        liveDisplayIDs[spec.id] = nil
        persist()
    }

    /// Whether a spec's display is up right now.
    func isLive(_ spec: VirtualDisplaySpec) -> Bool { liveDisplayIDs[spec.id] != nil }

    // MARK: Making one

    private func start(_ spec: VirtualDisplaySpec) {
        guard let (handle, displayID) = VirtualDisplayBridge.make(spec) else {
            lastError = "macOS would not create \(spec.name)."
            return
        }
        handles[spec.id] = handle
        liveDisplayIDs[spec.id] = displayID
        lastError = nil
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(specs) else { return }
        UserDefaults.standard.set(data, forKey: DefaultsKey.virtualDisplays)
    }

    private static func loadSpecs() -> [VirtualDisplaySpec] {
        guard let data = UserDefaults.standard.data(forKey: DefaultsKey.virtualDisplays),
              let decoded = try? JSONDecoder().decode([VirtualDisplaySpec].self, from: data)
        else { return [] }
        return decoded
    }
}

/// The CoreGraphics classes behind a virtual display, reached by name.
///
/// ponytail: KVC for the descriptor's properties and one typed IMP for the
/// mode's initializer, which is the only call that takes scalars. No headers to
/// vendor, and nothing to update when a property is added.
private enum VirtualDisplayBridge {
    static var isAvailable: Bool {
        NSClassFromString("CGVirtualDisplay") != nil
            && NSClassFromString("CGVirtualDisplayDescriptor") != nil
            && NSClassFromString("CGVirtualDisplaySettings") != nil
            && NSClassFromString("CGVirtualDisplayMode") != nil
    }

    /// Apple's own vendor id, which is what these displays are expected to
    /// report; the product id keeps each of ours apart.
    private static let vendorID = 0x3613

    static func make(_ spec: VirtualDisplaySpec) -> (handle: NSObject, displayID: CGDirectDisplayID)? {
        guard let descriptorClass = NSClassFromString("CGVirtualDisplayDescriptor") as? NSObject.Type,
              let displayClass = NSClassFromString("CGVirtualDisplay") as? NSObject.Type,
              let settingsClass = NSClassFromString("CGVirtualDisplaySettings") as? NSObject.Type,
              let modeClass = NSClassFromString("CGVirtualDisplayMode") as? NSObject.Type
        else { return nil }

        let scale = spec.hiDPI ? 2 : 1
        let pixelWidth = spec.width * scale
        let pixelHeight = spec.height * scale

        let descriptor = descriptorClass.init()
        descriptor.setValue(spec.name, forKey: "name")
        descriptor.setValue(pixelWidth, forKey: "maxPixelsWide")
        descriptor.setValue(pixelHeight, forKey: "maxPixelsHigh")
        // A plausible physical size keeps macOS from calling it a 1" screen;
        // roughly 110 dots per inch, like a desktop panel.
        descriptor.setValue(NSValue(size: CGSize(width: Double(spec.width) * 0.23,
                                                 height: Double(spec.height) * 0.23)),
                            forKey: "sizeInMillimeters")
        descriptor.setValue(abs(spec.id.hashValue % 0xFFFF), forKey: "serialNum")
        descriptor.setValue(abs(spec.id.hashValue % 0xFFF) + 1, forKey: "productID")
        descriptor.setValue(vendorID, forKey: "vendorID")
        descriptor.setValue(DispatchQueue.main, forKey: "queue")
        descriptor.setValue({} as @convention(block) () -> Void, forKey: "terminationHandler")

        guard let allocated = displayClass.perform(NSSelectorFromString("alloc"))?
                .takeUnretainedValue() as? NSObject,
              let display = allocated.perform(NSSelectorFromString("initWithDescriptor:"),
                                              with: descriptor)?.takeUnretainedValue() as? NSObject
        else { return nil }

        guard let mode = mode(modeClass, width: pixelWidth, height: pixelHeight) else { return nil }
        let settings = settingsClass.init()
        settings.setValue(spec.hiDPI ? 1 : 0, forKey: "hiDPI")
        settings.setValue([mode], forKey: "modes")
        guard display.perform(NSSelectorFromString("applySettings:"), with: settings) != nil else {
            return nil
        }
        guard let displayID = display.value(forKey: "displayID") as? CGDirectDisplayID else { return nil }
        return (display, displayID)
    }

    private static func mode(_ modeClass: NSObject.Type, width: Int, height: Int) -> NSObject? {
        typealias ModeInit = @convention(c) (NSObject, Selector, UInt32, UInt32, Double) -> NSObject?
        let selector = NSSelectorFromString("initWithWidth:height:refreshRate:")
        guard let allocated = modeClass.perform(NSSelectorFromString("alloc"))?
                .takeUnretainedValue() as? NSObject,
              let method = class_getInstanceMethod(modeClass, selector)
        else { return nil }
        let initialize = unsafeBitCast(method_getImplementation(method), to: ModeInit.self)
        return initialize(allocated, selector, UInt32(width), UInt32(height), 60)
    }
}
