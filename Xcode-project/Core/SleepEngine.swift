import Foundation
import IOKit.pwr_mgt

/// Receives the power notifications of macOS and runs the sleep sequence.
///
/// It runs on its own serial queue because its work blocks: sleep has to wait
/// until the ports are off (macOS allows 30 seconds).
actor SleepEngine {
    private let queue = DispatchSerialQueue(label: "local.ax210portsleep.engine", qos: .userInitiated)
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    private var sequence: SleepSequence
    private var rootPort: io_connect_t = 0
    private var notifier: io_object_t = 0
    /// Keeps App Nap from slowing the engine down. It doesn't prevent sleep.
    private var activity: (any NSObjectProtocol)?

    init(hardware: any Hardware = SystemHardware(), log: @escaping @Sendable (String) -> Void) {
        sequence = SleepSequence(hardware: hardware, log: log)
    }

    /// Call once. The engine must live as long as the app.
    func start() {
        guard rootPort == 0 else { return }
        activity = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep, reason: "Waiting for sleep")
        var port: IONotificationPortRef?
        rootPort = IORegisterForSystemPower(
            Unmanaged.passUnretained(self).toOpaque(), &port,
            { context, _, message, argument in
                guard let context else { return }
                let engine = Unmanaged<SleepEngine>.fromOpaque(context).takeUnretainedValue()
                let id = Int(bitPattern: argument)
                // The notification port delivers on the engine's own queue.
                engine.assumeIsolated { $0.handle(message, id: id) }
            }, &notifier)
        guard rootPort != 0, let port else {
            sequence.log("cannot receive power notifications")
            return
        }
        IONotificationPortSetDispatchQueue(port, queue)
        sequence.log("running")
    }

    /// Pass nil to disable the automation.
    func setTarget(_ target: SleepTarget?) {
        guard target != sequence.target else { return }
        sequence.target = target
        sequence.recoverPorts()
    }

    func hubs() -> [USBHub] { sequence.hardware.hubs(at: nil) }

    func testBluetooth() -> BluetoothTest { sequence.testBluetooth() }

    /// Before quitting: leaves nothing turned off.
    func restore() {
        if sequence.needsRestore { sequence.afterWake() }
    }

    private func handle(_ message: UInt32, id: Int) {
        switch message {
        case PowerMessageCanSleep:
            IOAllowPowerChange(rootPort, id)
        case PowerMessageWillSleep:  // sleep waits for our reply
            sequence.beforeSleep()
            IOAllowPowerChange(rootPort, id)
        case PowerMessageHasPoweredOn:
            sequence.afterWake()
        default:
            break
        }
    }
}
