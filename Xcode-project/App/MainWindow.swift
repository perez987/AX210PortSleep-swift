import SwiftUI

struct MainWindow: View {
    static let id = "main"
    let model: AppModel

    var body: some View {
        TabView {
            Tab("Settings", systemImage: "gearshape") { SettingsView(model: model) }
            Tab("Activity", systemImage: "list.bullet.rectangle") { ActivityView(model: model) }
        }
        .frame(width: 520, height: 560)
        // The app is in the Dock only while this window is open.
        .onAppear {
            NSApp.setActivationPolicy(.regular)
            NSApp.activate()
        }
        .onDisappear { NSApp.setActivationPolicy(.accessory) }
        .task { await model.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await model.refresh() }
        }
    }
}

private struct SettingsView: View {
    @Bindable var model: AppModel

    var body: some View {
        Form {
            problems
            Section {
                Toggle(isOn: $model.isEnabled) {
                    Text("Turn off before sleep")
                    Text("Turns off Bluetooth and then the USB port. After wake, turns them back on in reverse order.")
                }
                .disabled(!model.canEnable && !model.isEnabled)
            }
            usbSection
            Section("Bluetooth") {
                LabeledContent {
                    Button("Test") { Task { await model.testBluetooth() } }
                        .disabled(model.isTesting)
                } label: {
                    Text("Turn Bluetooth off and on")
                    Text("Takes a few seconds and doesn't touch the USB port. Keep a USB keyboard or mouse at hand.")
                }
                if model.isTesting {
                    ProgressView().controlSize(.small)
                } else if let result = model.testResult {
                    testLabel(result)
                }
            }
            Section {
                Toggle("Open at login", isOn: Binding {
                    model.loginItem == .enabled
                } set: {
                    model.setOpensAtLogin($0)
                })
                if model.loginItem == .requiresApproval {
                    Text("Allow it in System Settings > General > Login Items.")
                        .foregroundStyle(.secondary)
                }
                if let error = model.loginItemError {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                }
            } footer: {
                Text("The app must be open to act before sleep.")
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Problems

    @ViewBuilder private var problems: some View {
        if let conflict = model.conflict {
            Section {
                Warning("Another service that cuts the port is installed. Remove it before using this app, for example with “sh uninstall.sh”.",
                        detail: conflict)
            }
        }
        if !model.hasUhubctl {
            Section {
                Warning("uhubctl is missing. Install it with MacPorts or Homebrew.",
                        detail: "sudo port install uhubctl")
            }
        }
        switch model.permission.authorization {
        case .denied, .restricted:
            Section {
                Warning("Without the Bluetooth permission, nothing will be turned off.")
                Link("Open System Settings",
                     destination: URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth")!)
            }
        default:
            EmptyView()
        }
    }

    // MARK: - USB

    private var usbSection: some View {
        Section {
            Picker("Bluetooth device", selection: deviceSelection) {
                if model.target == nil { Text("None").tag(SleepTarget?.none) }
                ForEach(choices, id: \.self) { choice in
                    Text(title(for: choice)).tag(Optional(choice))
                }
            }
            if let target = model.target {
                Picker("Turn off", selection: wholeHub) {
                    Text("All ports of hub \(target.hub)").tag(true)
                    Text("Only port \(target.port)").tag(false)
                }
                if !model.isLoading { warnings(for: target) }
            }
        } header: {
            HStack {
                Text("USB port")
                Spacer()
                Button("Refresh", systemImage: "arrow.clockwise") { Task { await model.refresh() } }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .disabled(model.isLoading)
            }
        }
    }

    @ViewBuilder private func warnings(for target: SleepTarget) -> some View {
        if !model.isBluetooth(target.device) {
            Warning("This doesn't look like a Bluetooth device. It will lose power on sleep.")
        }
        if let hub = model.currentHub {
            let others = target.otherDevices(in: hub)
            if !others.isEmpty {
                Warning("These devices will lose power too. Don't leave a keyboard, mouse or disk here.",
                        detail: others.map { $0.name ?? $0.device?.description ?? "" }.joined(separator: ", "))
            }
            if hub.isGanged && !target.wholeHub {
                Warning("This hub switches all its ports together, so turning off a single port may have no effect.")
            }
        } else {
            Warning("The device isn't on this port now. Nothing will be turned off until it is, or until you choose another.")
        }
    }

    /// Picker entries always use `wholeHub = true`; the second picker sets it.
    private var choices: [SleepTarget] {
        var choices = model.connectedDevices
        if let selected = deviceSelection.wrappedValue, !choices.contains(selected) {
            choices.insert(selected, at: 0)
        }
        return choices
    }

    private var deviceSelection: Binding<SleepTarget?> {
        Binding {
            var target = model.target
            target?.wholeHub = true
            return target
        } set: { choice in
            guard var choice else { return }
            choice.wholeHub = model.target?.wholeHub ?? true
            model.target = choice
        }
    }

    private var wholeHub: Binding<Bool> {
        Binding { model.target?.wholeHub ?? true } set: { model.target?.wholeHub = $0 }
    }

    private func title(for choice: SleepTarget) -> String {
        let name = model.hubs.first { $0.location == choice.hub }?
            .ports.first { $0.number == choice.port && $0.device == choice.device }?.name
        let fallback = choice.device == .ax210 ? "Intel AX210"
            : model.isBluetooth(choice.device) ? "Bluetooth" : "USB"
        return "\(name ?? fallback) (\(choice.device)) · \(choice.hub):\(choice.port)"
    }

    private func testLabel(_ result: BluetoothTest) -> some View {
        switch result {
        case .passed: Label("Test passed", systemImage: "checkmark.circle").foregroundStyle(.green)
        case .failed: Label("Test failed. See Activity.", systemImage: "xmark.circle").foregroundStyle(.red)
        case .bluetoothIsOff: Label("Turn Bluetooth on first", systemImage: "info.circle").foregroundStyle(.orange)
        }
    }
}

private struct Warning: View {
    let text: LocalizedStringKey
    let detail: String?

    init(_ text: LocalizedStringKey, detail: String? = nil) {
        self.text = text
        self.detail = detail
    }

    var body: some View {
        Label {
            Text(text)
            if let detail {
                Text(verbatim: detail).font(.caption.monospaced()).textSelection(.enabled)
            }
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        }
    }
}

private struct ActivityView: View {
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading) {
            ScrollView {
                Text(verbatim: model.logLines.joined(separator: "\n"))
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .defaultScrollAnchor(.bottom)
            Button("Show Log in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([EventLog.url])
            }
        }
        .padding()
    }
}
