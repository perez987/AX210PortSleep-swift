import Testing

struct USBHubTests {
    private let output = """
        Current status for hub 20-11 [05e3:0608 USB2.0 Hub, USB 2.00, 4 ports, ganged]
          Port 1: 0103 power enable connect [8087:0032]
          Port 2: 0100 power
        Current status for hub 20-3 [2109:2813 VIA Labs USB2.0 Hub, USB 2.10, 2 ports, ppps]
          Port 1: 0507 power highspeed suspend enable connect [046d:c018 Logitech USB Mouse]
          Port 2: 0000 off
        """

    @Test func parsesHubsPortsAndDevices() throws {
        let hubs = USBHub.parse(output)
        #expect(hubs.map(\.location) == ["20-11", "20-3"])
        #expect(hubs.map(\.isGanged) == [true, false])
        #expect(hubs.map(\.ports.count) == [2, 2])
        #expect(hubs[0].ports[0] == USBPort(number: 1, device: .ax210))
        #expect(hubs[0].ports[1].device == nil)
        #expect(hubs[1].ports[0].name == "Logitech USB Mouse")
    }

    @Test func ignoresOtherText() {
        #expect(USBHub.parse("No compatible devices detected!\n").isEmpty)
    }

    @Test func deviceIDs() {
        #expect(USBDeviceID("8087:0032") == .ax210)
        #expect(USBDeviceID.ax210.description == "8087:0032")
        #expect(USBDeviceID("8087") == nil)
        #expect(USBDeviceID("zzzz:0032") == nil)
    }

    @Test func findsOtherDevicesThatWouldLosePower() {
        let mouse = USBPort(number: 2, device: USBDeviceID(vendor: 0x046d, product: 0xc018))
        let hub = USBHub(location: "1-1", isGanged: false,
                         ports: [USBPort(number: 1, device: .ax210), mouse])
        var target = SleepTarget(device: .ax210, hub: "1-1", port: 1)
        #expect(target.otherDevices(in: hub) == [mouse])
        target.wholeHub = false
        #expect(target.otherDevices(in: hub).isEmpty)
        target.port = 2
        #expect(!target.matches(hub))
    }
}
