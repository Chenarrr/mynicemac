import Foundation

/// How many hardware encodes may run at once.
///
/// The VideoToolbox encoder is a shared piece of silicon: past two or three sessions the
/// machine gets hotter, not faster. Zero means "encode nothing right now" — the queue
/// holds and starts again when the thermal state improves.
public enum RenderConcurrency {
    public static func limit(processorCount: Int,
                             thermal: ProcessInfo.ThermalState,
                             onBattery: Bool) -> Int {
        switch thermal {
        case .critical: return 0
        case .serious: return 1
        default: break
        }
        if onBattery { return 1 }
        return max(1, min(3, processorCount / 4))
    }
}
