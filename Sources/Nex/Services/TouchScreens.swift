import Foundation
import IOKit
import IOKit.hid

/// Whether a touchscreen is connected: a Mac's own touch display or a touch
/// monitor on a cable, read from the I/O registry, which needs no permission.
enum TouchScreens {
    static var connected: Bool {
        let matching = IOServiceMatching(kIOHIDDeviceKey) as NSMutableDictionary
        matching[kIOHIDPrimaryUsagePageKey] = kHIDPage_Digitizer
        matching[kIOHIDPrimaryUsageKey] = kHIDUsage_Dig_TouchScreen
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else { return false }
        defer { IOObjectRelease(iterator) }
        let service = IOIteratorNext(iterator)
        guard service != 0 else { return false }
        IOObjectRelease(service)
        return true
    }
}
