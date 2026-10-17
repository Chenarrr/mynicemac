import Combine
@preconcurrency import NexTouchCore
import os

public struct NexTouchDeviceInfo: Sendable, Hashable {
    public let deviceName: String
    public let deviceID: String
    public let isBuiltIn: Bool
    public let isTrackpad: Bool
    internal nonisolated(unsafe) let deviceInfo: NexMTDeviceInfo
    
    internal init(_ deviceInfo: NexMTDeviceInfo) {
        self.deviceInfo = deviceInfo
        self.deviceName = deviceInfo.deviceName
        self.deviceID = deviceInfo.deviceID
        self.isBuiltIn = deviceInfo.isBuiltIn
        self.isTrackpad = deviceInfo.isTrackpad
    }
}

public enum NexTouchHapticIntensity: Int32, CaseIterable, Sendable {
    case weak = 3
    case medium = 4
    case strong = 6
}

public enum NexTouchHapticPattern: Int32, CaseIterable, Sendable {
    case generic = 15
    case alignment = 16
    case level = 5  // Changed from 17 to 5 (valid ID)
}

public final class NexTouchManager: Sendable {
    public static let shared = NexTouchManager()

    private let protectedManager: OSAllocatedUnfairLock<NexMTManager?>
    private let protectedListener = OSAllocatedUnfairLock<NexMTListener?>(uncheckedState: nil)
    private let dateFormatter = DateFormatter()

    private let touchDataSubject = PassthroughSubject<NexTouchFrame, Never>()
    public var touchDataStream: AsyncStream<NexTouchFrame> {
        AsyncStream { continuation in
            let cancellable = touchDataSubject.sink { value in
                continuation.yield(value)
            }
            continuation.onTermination = { _ in
                cancellable.cancel()
            }
        }
    }

    public var isListening: Bool {
        protectedListener.withLockUnchecked { $0 != nil }
    }
    
    public var availableDevices: [NexTouchDeviceInfo] {
        guard let xcfManager = protectedManager.withLockUnchecked(\.self) else { return [] }
        return xcfManager.availableDevices().map { NexTouchDeviceInfo($0) }
    }
    
    public var currentDevice: NexTouchDeviceInfo? {
        guard let xcfManager = protectedManager.withLockUnchecked(\.self),
              let current = xcfManager.currentDevice() else { return nil }
        return NexTouchDeviceInfo(current)
    }

    public var selectedDevices: [NexTouchDeviceInfo] {
        guard let xcfManager = protectedManager.withLockUnchecked(\.self) else { return [] }
        return xcfManager.selectedDevices().map { NexTouchDeviceInfo($0) }
    }

    private init() {
        protectedManager = .init(uncheckedState: NexMTManager.shared())
        dateFormatter.dateFormat = "HH:mm:ss.SSSS"
    }

    @discardableResult
    public func startListening() -> Bool {
        guard let xcfManager = protectedManager.withLockUnchecked(\.self),
              protectedListener.withLockUnchecked({ $0 == nil }) else {
            return false
        }
        let listener = xcfManager.addListener(
            withTarget: self,
            selector: #selector(listen)
        )
        protectedListener.withLockUnchecked { $0 = listener }
        return true
    }

    @discardableResult
    public func stopListening() -> Bool {
        guard let xcfManager = protectedManager.withLockUnchecked(\.self),
              let listener = protectedListener.withLockUnchecked(\.self) else {
            return false
        }
        xcfManager.remove(listener)
        protectedListener.withLockUnchecked { $0 = nil }
        return true
    }
    
    @discardableResult
    public func selectDevice(_ device: NexTouchDeviceInfo) -> Bool {
        guard let xcfManager = protectedManager.withLockUnchecked(\.self) else { return false }
        return xcfManager.selectDevice(device.deviceInfo)
    }

    @discardableResult
    public func selectDevices(_ devices: [NexTouchDeviceInfo]) -> Bool {
        guard let xcfManager = protectedManager.withLockUnchecked(\.self) else { return false }
        return xcfManager.selectDevices(devices.map(\.deviceInfo))
    }

    public func refreshDevices() {
        protectedManager.withLockUnchecked(\.self)?.refreshDevices()
    }
    
    public var isHapticEnabled: Bool {
        guard let xcfManager = protectedManager.withLockUnchecked(\.self) else { return false }
        return xcfManager.isHapticEnabled()
    }
    
    @discardableResult
    public func setHapticEnabled(_ enabled: Bool) -> Bool {
        guard let xcfManager = protectedManager.withLockUnchecked(\.self) else { return false }
        return xcfManager.setHapticEnabled(enabled)
    }
    
    @discardableResult
    public func triggerRawHaptic(actuationID: Int32, unknown1: UInt32, unknown2: Float, unknown3: Float) -> Bool {
        guard let xcfManager = protectedManager.withLockUnchecked(\.self) else { return false }
        return xcfManager.triggerRawHaptic(actuationID, unknown1: unknown1, unknown2: unknown2, unknown3: unknown3)
    }

    @objc func listen(_ event: NexMTEvent) {
        guard let touches = (event.touches as NSArray) as? [NexMTTouch] else { return }
        let deviceID = event.deviceIdentifier ?? String(event.deviceID)
        if touches.isEmpty {
            touchDataSubject.send(NexTouchFrame(deviceID: deviceID, touches: []))
        } else {
            let array = touches.compactMap { touch -> NexTouchData? in
                guard let state = NexTouchState(touch.state) else { return nil }
                return NexTouchData(
                    deviceID: deviceID,
                    id: touch.identifier,
                    position: NexTouchPosition(x: touch.posX, y: touch.posY),
                    total: touch.total,
                    pressure: touch.pressure,
                    axis: NexTouchAxis(major: touch.majorAxis, minor: touch.minorAxis),
                    angle: touch.angle,
                    density: touch.density,
                    state: state,
                    timestamp: dateFormatter.string(from: Date.now)
                )
            }
            touchDataSubject.send(NexTouchFrame(deviceID: deviceID, touches: array))
        }
    }
}

extension AnyCancellable: @retroactive @unchecked Sendable {}
extension PassthroughSubject: @retroactive @unchecked Sendable {}
