import CoreBluetooth
import Observation

/// Shows the macOS permission prompt and follows the answer.
@MainActor @Observable
final class BluetoothPermission: NSObject, CBCentralManagerDelegate {
    private(set) var authorization = CBManager.authorization
    @ObservationIgnored private var manager: CBCentralManager?

    func request() {
        refresh()
        guard authorization == .notDetermined, manager == nil else { return }
        // Creating this makes macOS ask.
        manager = CBCentralManager(delegate: self, queue: .main,
                                   options: [CBCentralManagerOptionShowPowerAlertKey: false])
    }

    func refresh() {
        authorization = CBManager.authorization
        if authorization != .notDetermined { manager = nil }
    }

    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        MainActor.assumeIsolated { refresh() }
    }
}
