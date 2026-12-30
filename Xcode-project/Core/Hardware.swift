import Foundation
import IOKit

/// Everything the sleep sequence does to the computer. The tests replace it.
protocol Hardware: Sendable {
    func isPresent(_ device: USBDeviceID) -> Bool
    func hubs(at location: String?) -> [USBHub]
    /// Returns uhubctl's exit code: 0 if it worked.
    func setPower(_ on: Bool, for target: SleepTarget) -> Int32
    func bluetooth(_ action: BluetoothAction) -> BluetoothState
    func conflictingService() -> String?
    func pause(_ seconds: TimeInterval)
}

struct SystemHardware: Hardware {
    /// uhubctl from MacPorts or Homebrew.
    static var uhubctl: URL? {
        ["/opt/local/sbin/uhubctl", "/opt/homebrew/bin/uhubctl", "/opt/homebrew/sbin/uhubctl",
         "/usr/local/bin/uhubctl", "/usr/local/sbin/uhubctl"]
            .first(where: FileManager.default.isExecutableFile(atPath:))
            .map { URL(filePath: $0) }
    }

    /// The version installed by `install.sh`, or BTPortSleep. Two programs
    /// cutting the same port at the same time would break the safe order.
    static func conflictingServicePath() -> String? {
        let home = NSHomeDirectory()
        return [home + "/Library/LaunchAgents/local.ax210portsleep.plist",
                "/Library/LaunchDaemons/local.ax210portsleep.plist",
                "/Library/LaunchDaemons/local.btportsleep.plist"]
            .first(where: FileManager.default.fileExists(atPath:))
    }

    /// True if the device declares the USB class of Bluetooth adapters.
    static func isWirelessController(_ device: USBDeviceID) -> Bool {
        withService(device) { service in
            let value = IORegistryEntryCreateCFProperty(service, "bDeviceClass" as CFString, nil, 0)
            return value?.takeRetainedValue() as? Int == 0xE0
        } ?? false
    }

    private static func withService<T>(_ device: USBDeviceID, _ body: (io_service_t) -> T) -> T? {
        guard let matching = IOServiceMatching("IOUSBHostDevice") as NSMutableDictionary? else { return nil }
        matching["idVendor"] = Int(device.vendor)
        matching["idProduct"] = Int(device.product)
        let service = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        return body(service)
    }

    func isPresent(_ device: USBDeviceID) -> Bool {
        Self.withService(device) { _ in true } ?? false
    }

    func hubs(at location: String?) -> [USBHub] {
        guard let tool = Self.uhubctl else { return [] }
        let arguments = location.map { ["-e", "-f", "-l", $0] } ?? ["-e", "-f"]
        return USBHub.parse(ProcessRunner.run(tool, arguments, timeout: 5).output)
    }

    func setPower(_ on: Bool, for target: SleepTarget) -> Int32 {
        guard let tool = Self.uhubctl else { return -1 }
        var arguments = ["-e", "-f", "-l", target.hub]
        if !target.wholeHub { arguments += ["-p", String(target.port)] }
        arguments += ["-a", on ? "on" : "off"]
        return ProcessRunner.run(tool, arguments, timeout: 5).code
    }

    func bluetooth(_ action: BluetoothAction) -> BluetoothState { BluetoothCommand.run(action) }
    func conflictingService() -> String? { Self.conflictingServicePath() }
    func pause(_ seconds: TimeInterval) { Thread.sleep(forTimeInterval: seconds) }
}
