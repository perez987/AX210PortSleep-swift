import Foundation

/// USB vendor and product, written as uhubctl does: `8087:0032`.
struct USBDeviceID: Hashable, Codable, Sendable, CustomStringConvertible {
    var vendor: UInt16
    var product: UInt16

    static let ax210 = USBDeviceID(vendor: 0x8087, product: 0x0032)

    init(vendor: UInt16, product: UInt16) {
        self.vendor = vendor
        self.product = product
    }

    init?(_ text: some StringProtocol) {
        let parts = text.split(separator: ":")
        guard parts.count == 2,
              let vendor = UInt16(parts[0], radix: 16),
              let product = UInt16(parts[1], radix: 16) else { return nil }
        self.init(vendor: vendor, product: product)
    }

    var description: String { String(format: "%04x:%04x", Int(vendor), Int(product)) }
}

struct USBPort: Hashable, Sendable {
    var number: Int
    var device: USBDeviceID?
    var name: String?
}

struct USBHub: Hashable, Sendable, Identifiable {
    /// Location used by uhubctl, for example `20-11`.
    var location: String
    /// True if the hub says that it switches all its ports together.
    var isGanged: Bool
    var ports: [USBPort]

    var id: String { location }

    /// Reads the output of `uhubctl -f`.
    static func parse(_ output: String) -> [USBHub] {
        var hubs: [USBHub] = []
        for line in output.split(whereSeparator: \.isNewline) {
            if let match = line.firstMatch(of: /^Current status for hub (\S+)(.*)$/) {
                hubs.append(USBHub(location: String(match.1),
                                   isGanged: match.2.contains(", ganged"), ports: []))
            } else if !hubs.isEmpty,
                      let match = line.firstMatch(of: /^\s+Port (\d+): \S+(.*)$/),
                      let number = Int(match.1) {
                var port = USBPort(number: number)
                if let device = match.2.firstMatch(of: /\[([0-9a-fA-F]{4}:[0-9a-fA-F]{4})\s*(.*)\]/) {
                    port.device = USBDeviceID(device.1)
                    port.name = device.2.isEmpty ? nil : String(device.2)
                }
                hubs[hubs.count - 1].ports.append(port)
            }
        }
        return hubs
    }
}

/// What to turn off before sleep, chosen by the user.
struct SleepTarget: Hashable, Codable, Sendable {
    var device: USBDeviceID
    var hub: String
    var port: Int
    var wholeHub = true

    /// Ports of `hub` that lose power.
    func affectedPorts(in hub: USBHub) -> [USBPort] {
        hub.ports.filter { wholeHub || $0.number == port }
    }

    /// The hub number can change if cables or the USB map change. Without this
    /// check another hub could be turned off, for example the keyboard's.
    func matches(_ hub: USBHub) -> Bool {
        hub.location == self.hub && affectedPorts(in: hub).contains { $0.device == device }
    }

    /// Everything else that would lose power too.
    func otherDevices(in hub: USBHub) -> [USBPort] {
        affectedPorts(in: hub).filter { $0.device != nil && $0.device != device }
    }
}
