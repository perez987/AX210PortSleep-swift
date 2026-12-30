import Foundation

/// Before sleep: turns Bluetooth off, then the ports of its USB hub.
/// After wake:   turns the ports on, then Bluetooth, if it was on before.
///
/// The order matters: cutting the port while Bluetooth is in use can hang the
/// card until it loses power. If Bluetooth can't be turned off, nothing is cut.
struct SleepSequence: Sendable {
    let hardware: any Hardware
    let log: @Sendable (String) -> Void

    /// What to turn off, or nil if the automation is disabled.
    var target: SleepTarget?
    /// What we turned off. Kept apart from `target`, so that changing the
    /// settings can't leave a port without power.
    private(set) var cut: SleepTarget?
    /// Bluetooth was on and we turned it off.
    private(set) var restoreBluetooth = false

    init(hardware: any Hardware, target: SleepTarget? = nil, log: @escaping @Sendable (String) -> Void) {
        self.hardware = hardware
        self.target = target
        self.log = log
    }

    var needsRestore: Bool { cut != nil || restoreBluetooth }

    mutating func beforeSleep() {
        guard let target else { return }
        if let service = hardware.conflictingService() {
            return log("another service is installed, nothing to do: \(service)")
        }
        guard hardware.isPresent(target.device) else {
            return log("device \(target.device) absent, nothing to do")
        }
        guard let hub = hardware.hubs(at: target.hub).first(where: target.matches) else {
            return log("device \(target.device) is not on hub \(target.hub): nothing turned off")
        }
        var state = hardware.bluetooth(.status)
        if state == .on {
            restoreBluetooth = true
            state = hardware.bluetooth(.off)
            log("Bluetooth off: \(state)")
        }
        guard state == .off else {
            return log("could not turn Bluetooth off (\(state)): ports left on")
        }
        hardware.pause(1)
        let others = target.otherDevices(in: hub)
        if !others.isEmpty { log("warning: \(others.count) more device(s) on these ports") }
        cut = target  // even if this partly fails, turn them on after wake
        log("ports off, code \(hardware.setPower(false, for: target))")
    }

    mutating func afterWake() {
        if let target = cut {
            var code: Int32 = -1
            for attempt in 0..<20 {
                if attempt > 0 { hardware.pause(0.5) }
                code = hardware.setPower(true, for: target)
                if code == 0 { break }
            }
            log("ports on, code \(code)")
            if code == 0 { cut = nil }  // otherwise, try again on the next wake
            var present = hardware.isPresent(target.device)
            for _ in 0..<80 where !present {
                hardware.pause(0.1)
                present = hardware.isPresent(target.device)
            }
            log(present ? "device detected" : "device did not come back")
            hardware.pause(4)  // firmware upload
        }
        if restoreBluetooth {
            var state = BluetoothState.failed
            for _ in 0..<3 where state != .on { state = hardware.bluetooth(.on) }
            log("Bluetooth on: \(state)")
            restoreBluetooth = false
        }
    }

    /// In case the app or the computer stopped while the ports were off.
    func recoverPorts() {
        guard let target, hardware.conflictingService() == nil,
              !hardware.isPresent(target.device) else { return }
        log("device absent at start: ports on, code \(hardware.setPower(true, for: target))")
    }

    /// Turns Bluetooth off and on without touching the ports.
    func testBluetooth() -> BluetoothTest {
        guard hardware.bluetooth(.status) == .on else {
            log("self-test: turn Bluetooth on first")
            return .bluetoothIsOff
        }
        let off = hardware.bluetooth(.off)
        hardware.pause(2)
        let on = hardware.bluetooth(.on)
        let passed = off == .off && on == .on
        log(passed ? "self-test passed" : "self-test FAILED (off: \(off), on: \(on))")
        return passed ? .passed : .failed
    }
}

enum BluetoothTest: Sendable {
    case passed, failed, bluetoothIsOff
}
