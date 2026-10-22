import CoreBluetooth

/// Bluetooth's permission, asked the way that never stops the app. The first
/// IOBluetooth call waits on the system's prompt with the calling thread held,
/// so nothing touches IOBluetooth until Bluetooth is allowed; CoreBluetooth
/// shows the same prompt and answers later.
@MainActor
final class BluetoothPermission: NSObject, CBCentralManagerDelegate {
    static let shared = BluetoothPermission()

    static var isAllowed: Bool { CBManager.authorization == .allowedAlways }
    static var isUndecided: Bool { CBManager.authorization == .notDetermined }

    private var asking: CBCentralManager?
    private var answered: [() -> Void] = []

    /// Shows the prompt if it was never answered; `then` runs once it is.
    func ask(then: @escaping () -> Void = {}) {
        guard Self.isUndecided else { return then() }
        answered.append(then)
        guard asking == nil else { return }
        asking = CBCentralManager(delegate: self, queue: .main,
                                  options: [CBCentralManagerOptionShowPowerAlertKey: false])
    }

    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                let permission = BluetoothPermission.shared
                guard !Self.isUndecided else { return }
                permission.asking = nil
                let waiting = permission.answered
                permission.answered = []
                waiting.forEach { $0() }
            }
        }
    }
}
