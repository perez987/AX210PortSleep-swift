import Observation
import ServiceManagement
import SwiftUI

@MainActor @Observable
final class AppModel {
    let engine: SleepEngine
    let permission = BluetoothPermission()

    private(set) var hubs: [USBHub] = []
    private(set) var isLoading = false
    private(set) var isTesting = false
    private(set) var testResult: BluetoothTest?
    private(set) var logLines = EventLog.recentLines(200)
    private(set) var hasUhubctl = SystemHardware.uhubctl != nil
    private(set) var conflict = SystemHardware.conflictingServicePath()
    private(set) var loginItem = SMAppService.mainApp.status
    private(set) var loginItemError: String?

    var target: SleepTarget? { didSet { saveAndApply() } }

    var isEnabled: Bool {
        didSet {
            if isEnabled { permission.request() }
            saveAndApply()
        }
    }

    @ObservationIgnored private let log: EventLog

    init() {
        let log = EventLog()
        self.log = log
        engine = SleepEngine(log: { log.write($0) })
        let defaults = UserDefaults.standard
        isEnabled = defaults.bool(forKey: "enabled")
        target = defaults.data(forKey: "target").flatMap { try? JSONDecoder().decode(SleepTarget.self, from: $0) }
    }

    func start() {
        Task {
            for await line in log.lines {
                logLines = (logLines + [line]).suffix(200)
            }
        }
        Task {
            await engine.start()
            await engine.setTarget(isEnabled ? target : nil)
            await refresh()
        }
        if isEnabled { permission.request() }
    }

    // MARK: - State

    var canEnable: Bool { target != nil && hasUhubctl && conflict == nil }

    /// Enabled and with nothing in the way.
    var isActive: Bool { isEnabled && canEnable && permission.authorization == .allowedAlways }

    var statusText: LocalizedStringKey {
        if conflict != nil { return "Another service is installed" }
        if !hasUhubctl { return "uhubctl is missing" }
        if target == nil { return "Choose a USB port" }
        if !isEnabled { return "Automation is off" }
        if permission.authorization != .allowedAlways { return "Bluetooth permission is missing" }
        return "Ready for sleep"
    }

    /// The chosen hub as it is now, or nil if the device isn't on it.
    var currentHub: USBHub? {
        target.flatMap { target in hubs.first(where: target.matches) }
    }

    // MARK: - Actions

    func refresh() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        permission.refresh()
        hasUhubctl = SystemHardware.uhubctl != nil
        conflict = SystemHardware.conflictingServicePath()
        loginItem = SMAppService.mainApp.status
        hubs = await engine.hubs()
        if target == nil {
            target = connectedDevices.first { $0.device == .ax210 }
        }
    }

    /// Every device on a hub known to uhubctl, Bluetooth adapters first.
    var connectedDevices: [SleepTarget] {
        let all = hubs.flatMap { hub in
            hub.ports.compactMap { port in
                port.device.map { SleepTarget(device: $0, hub: hub.location, port: port.number) }
            }
        }
        return all.filter { isBluetooth($0.device) } + all.filter { !isBluetooth($0.device) }
    }

    func isBluetooth(_ device: USBDeviceID) -> Bool {
        device == .ax210 || SystemHardware.isWirelessController(device)
    }

    func testBluetooth() async {
        guard !isTesting else { return }
        permission.request()
        guard permission.authorization == .allowedAlways else { return }
        isTesting = true
        testResult = nil
        testResult = await engine.testBluetooth()
        isTesting = false
    }

    func setOpensAtLogin(_ opens: Bool) {
        loginItemError = nil
        do {
            if opens {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            loginItemError = error.localizedDescription
        }
        loginItem = SMAppService.mainApp.status
    }

    private func saveAndApply() {
        let defaults = UserDefaults.standard
        defaults.set(isEnabled, forKey: "enabled")
        defaults.set(target.flatMap { try? JSONEncoder().encode($0) }, forKey: "target")
        let active = isEnabled ? target : nil
        Task { await engine.setTarget(active) }
    }
}
