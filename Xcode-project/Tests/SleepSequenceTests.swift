import Foundation
import Synchronization
import Testing

private let target = SleepTarget(device: .ax210, hub: "20-11", port: 1)
private let hub = USBHub(location: "20-11", isGanged: true, ports: [USBPort(number: 1, device: .ax210)])

/// Simulates the computer and records what is done to it, in order.
private final class FakeHardware: Hardware {
    struct State {
        var bluetooth = BluetoothState.on
        var bluetoothObeys = true
        var powered = true
        var hubs = [hub]
        var service: String?
        var failuresTurningOn = 0
        var actions: [String] = []
    }
    let state: Mutex<State>

    init(_ change: (inout State) -> Void = { _ in }) {
        var initial = State()
        change(&initial)
        state = Mutex(initial)
    }

    var actions: [String] { state.withLock { $0.actions } }

    func isPresent(_ device: USBDeviceID) -> Bool { state.withLock { $0.powered } }
    func hubs(at location: String?) -> [USBHub] { state.withLock { $0.hubs } }
    func conflictingService() -> String? { state.withLock { $0.service } }
    func pause(_ seconds: TimeInterval) {}

    func setPower(_ on: Bool, for target: SleepTarget) -> Int32 {
        state.withLock {
            $0.actions.append("\(target.hub) \(on ? "on" : "off")")
            if on, $0.failuresTurningOn > 0 {
                $0.failuresTurningOn -= 1
                return 1
            }
            $0.powered = on
            return 0
        }
    }

    func bluetooth(_ action: BluetoothAction) -> BluetoothState {
        state.withLock {
            guard action != .status else { return $0.bluetooth }
            $0.actions.append("bt \(action.rawValue)")
            if $0.bluetoothObeys { $0.bluetooth = action == .on ? .on : .off }
            return $0.bluetooth
        }
    }
}

private func sequence(_ hardware: FakeHardware) -> SleepSequence {
    SleepSequence(hardware: hardware, target: target, log: { _ in })
}

struct SleepSequenceTests {
    @Test func fullCycleKeepsTheSafeOrder() {
        let hardware = FakeHardware()
        var sut = sequence(hardware)
        sut.beforeSleep()
        #expect(sut.needsRestore)
        sut.afterWake()
        #expect(hardware.actions == ["bt off", "20-11 off", "20-11 on", "bt on"])
        #expect(!sut.needsRestore)
    }

    @Test func nothingIsCutIfBluetoothStaysOn() {
        let hardware = FakeHardware { $0.bluetoothObeys = false }
        var sut = sequence(hardware)
        sut.beforeSleep()
        #expect(hardware.actions == ["bt off"])
    }

    @Test(arguments: [BluetoothState.denied, .failed])
    func nothingIsCutIfTheStateIsUnknown(_ state: BluetoothState) {
        let hardware = FakeHardware { $0.bluetooth = state }
        var sut = sequence(hardware)
        sut.beforeSleep()
        sut.afterWake()
        #expect(hardware.actions.isEmpty)
    }

    @Test func bluetoothStaysOffIfItWasOff() {
        let hardware = FakeHardware { $0.bluetooth = .off }
        var sut = sequence(hardware)
        sut.beforeSleep()
        sut.afterWake()
        #expect(hardware.actions == ["20-11 off", "20-11 on"])
    }

    @Test func nothingHappensIfItCannotBeSafe() {
        let cases = [
            FakeHardware { $0.powered = false },
            FakeHardware { $0.service = "/Library/LaunchDaemons/other.plist" },
            FakeHardware { $0.hubs = [] },
            // Another device now has the number of the hub that was chosen.
            FakeHardware { $0.hubs = [USBHub(location: "20-11", isGanged: true, ports: [
                USBPort(number: 1, device: USBDeviceID(vendor: 0x046d, product: 0xc018))])] },
        ]
        for hardware in cases {
            var sut = sequence(hardware)
            sut.beforeSleep()
            sut.afterWake()
            #expect(hardware.actions.isEmpty)
        }
    }

    @Test func disabledDoesNothing() {
        let hardware = FakeHardware()
        var sut = sequence(hardware)
        sut.target = nil
        sut.beforeSleep()
        sut.afterWake()
        #expect(hardware.actions.isEmpty)
    }

    @Test func disablingWhileOffStillRestores() {
        let hardware = FakeHardware()
        var sut = sequence(hardware)
        sut.beforeSleep()
        sut.target = nil
        sut.afterWake()
        #expect(hardware.actions.suffix(2) == ["20-11 on", "bt on"])
    }

    @Test func turningPortsOnIsRetried() {
        let hardware = FakeHardware { $0.failuresTurningOn = 3 }
        var sut = sequence(hardware)
        sut.beforeSleep()
        sut.afterWake()
        #expect(hardware.actions.filter { $0 == "20-11 on" }.count == 4)
        #expect(!sut.needsRestore)
    }

    @Test func portsThatStayOffAreRetriedOnTheNextWake() {
        let hardware = FakeHardware { $0.failuresTurningOn = 20 }
        var sut = sequence(hardware)
        sut.beforeSleep()
        sut.afterWake()
        #expect(sut.cut == target)
        sut.afterWake()
        #expect(sut.cut == nil)
    }

    @Test func recoversPortsLeftOff() {
        let hardware = FakeHardware { $0.powered = false }
        sequence(hardware).recoverPorts()
        #expect(hardware.actions == ["20-11 on"])
    }
}
