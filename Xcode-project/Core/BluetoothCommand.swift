import CoreBluetooth
import Foundation
import IOBluetooth

enum BluetoothAction: String, Sendable {
    case status, off, on
}

/// The raw values are the exit codes of `AX210PortSleep --bt`.
enum BluetoothState: Int32, Sendable {
    case off = 10
    case on = 11
    case denied = 12
    case failed = -1
}

/// Bluetooth is switched in a separate process, a second copy of this app
/// started with `--bt`: if it hangs, or macOS kills it, the app keeps running.
enum BluetoothCommand {
    static let flag = "--bt"

    static func run(_ action: BluetoothAction) -> BluetoothState {
        guard let app = Bundle.main.executableURL else { return .failed }
        let result = ProcessRunner.run(app, [flag, action.rawValue], timeout: 4)
        return BluetoothState(rawValue: result.code) ?? .failed
    }

    /// The code that runs in the separate process.
    static func performInThisProcess(_ action: BluetoothAction) -> BluetoothState {
        // Without permission, macOS reports "off" even when Bluetooth is on.
        guard CBManager.authorization == .allowedAlways else { return .denied }
        if action != .status {
            let wanted: Int32 = action == .on ? 1 : 0
            if IOBluetoothPreferenceGetControllerPowerState() != wanted {
                IOBluetoothPreferenceSetControllerPowerState(wanted)
            }
            for _ in 0..<30 where IOBluetoothPreferenceGetControllerPowerState() != wanted {
                usleep(100_000)
            }
        }
        return IOBluetoothPreferenceGetControllerPowerState() != 0 ? .on : .off
    }
}
