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
/// shows. Other tools call them dummy displays.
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
enum VirtualDisplayBridge {
    static var isAvailable: Bool {
        NSClassFromString("CGVirtualDisplay") != nil
            && NSClassFromString("CGVirtualDisplayDescriptor") != nil
            && NSClassFromString("CGVirtualDisplaySettings") != nil
            && NSClassFromString("CGVirtualDisplayMode") != nil
    }

    /// The vendor id every display made here reports; the product id keeps
    /// each one apart.
    static let vendorID: UInt32 = 0x3613

    static func make(_ spec: VirtualDisplaySpec) -> (handle: NSObject, displayID: CGDirectDisplayID)? {
        let scale = spec.hiDPI ? 2 : 1
        // A plausible physical size keeps macOS from calling it a 1" screen;
        // roughly 110 dots per inch, like a desktop panel.
        return make(name: spec.name,
                    productID: UInt32(abs(spec.id.hashValue % 0xFFF) + 1),
                    serial: UInt32(abs(spec.id.hashValue % 0xFFFF)),
                    pixelSizes: [(spec.width * scale, spec.height * scale)],
                    refreshRate: 60,
                    millimeters: CGSize(width: Double(spec.width) * 0.23, height: Double(spec.height) * 0.23),
                    hiDPI: spec.hiDPI)
    }

    /// Makes one display offering every pixel size given, up to `maxPixels`
    /// when it may grow later. With `hiDPI`, each size is also offered at
    /// half its pixels in points, the way a Retina panel is.
    static func make(name: String, productID: UInt32, serial: UInt32,
                     pixelSizes: [(width: Int, height: Int)], maxPixels: (width: Int, height: Int)? = nil,
                     refreshRate: Double, millimeters: CGSize,
                     hiDPI: Bool) -> (handle: NSObject, displayID: CGDirectDisplayID)? {
        guard let descriptorClass = NSClassFromString("CGVirtualDisplayDescriptor") as? NSObject.Type,
              let displayClass = NSClassFromString("CGVirtualDisplay") as? NSObject.Type,
              let settingsClass = NSClassFromString("CGVirtualDisplaySettings") as? NSObject.Type,
              let modeClass = NSClassFromString("CGVirtualDisplayMode") as? NSObject.Type,
              !pixelSizes.isEmpty
        else { return nil }

        let descriptor = descriptorClass.init()
        descriptor.setValue(name, forKey: "name")
        descriptor.setValue(maxPixels?.width ?? pixelSizes.map(\.width).max() ?? 0, forKey: "maxPixelsWide")
        descriptor.setValue(maxPixels?.height ?? pixelSizes.map(\.height).max() ?? 0, forKey: "maxPixelsHigh")
        descriptor.setValue(NSValue(size: millimeters), forKey: "sizeInMillimeters")
        descriptor.setValue(serial, forKey: "serialNum")
        descriptor.setValue(productID, forKey: "productID")
        descriptor.setValue(vendorID, forKey: "vendorID")
        descriptor.setValue(DispatchQueue.main, forKey: "queue")
        descriptor.setValue({} as @convention(block) () -> Void, forKey: "terminationHandler")

        // An init hands back an object its caller owns: taken as retained, so
        // dropping the handle frees the object, and with it the display.
        guard let allocated = displayClass.perform(NSSelectorFromString("alloc"))?
                .takeUnretainedValue() as? NSObject,
              let display = allocated.perform(NSSelectorFromString("initWithDescriptor:"),
                                              with: descriptor)?.takeRetainedValue() as? NSObject
        else { return nil }

        guard apply(display, pixelSizes: pixelSizes, refreshRate: refreshRate, hiDPI: hiDPI, settingsClass: settingsClass,
                    modeClass: modeClass),
              let displayID = display.value(forKey: "displayID") as? CGDirectDisplayID else { return nil }
        return (display, displayID)
    }

    /// Replaces the sizes a live display offers. Given one size, that is the
    /// size it runs at: the only way to choose a virtual display's mode from
    /// the process that made it, which CoreGraphics never lists them to.
    @discardableResult
    static func apply(_ display: NSObject, pixelSizes: [(width: Int, height: Int)], refreshRate: Double,
                      hiDPI: Bool) -> Bool {
        guard let settingsClass = NSClassFromString("CGVirtualDisplaySettings") as? NSObject.Type,
              let modeClass = NSClassFromString("CGVirtualDisplayMode") as? NSObject.Type else { return false }
        return apply(display, pixelSizes: pixelSizes, refreshRate: refreshRate, hiDPI: hiDPI,
                     settingsClass: settingsClass, modeClass: modeClass)
    }

    private static func apply(_ display: NSObject, pixelSizes: [(width: Int, height: Int)], refreshRate: Double,
                              hiDPI: Bool, settingsClass: NSObject.Type, modeClass: NSObject.Type) -> Bool {
        let modes = pixelSizes.compactMap { mode(modeClass, width: $0.width, height: $0.height, refreshRate: refreshRate) }
        guard !modes.isEmpty, modes.count == pixelSizes.count else { return false }
        let settings = settingsClass.init()
        settings.setValue(hiDPI ? 1 : 0, forKey: "hiDPI")
        settings.setValue(modes, forKey: "modes")
        return display.perform(NSSelectorFromString("applySettings:"), with: settings) != nil
    }

    private static func mode(_ modeClass: NSObject.Type, width: Int, height: Int, refreshRate: Double) -> NSObject? {
        typealias ModeInit = @convention(c) (NSObject, Selector, UInt32, UInt32, Double) -> Unmanaged<NSObject>?
        let selector = NSSelectorFromString("initWithWidth:height:refreshRate:")
        guard let allocated = modeClass.perform(NSSelectorFromString("alloc"))?
                .takeUnretainedValue() as? NSObject,
              let method = class_getInstanceMethod(modeClass, selector)
        else { return nil }
        let initialize = unsafeBitCast(method_getImplementation(method), to: ModeInit.self)
        return initialize(allocated, selector, UInt32(width), UInt32(height), refreshRate)?.takeRetainedValue()
    }
}
