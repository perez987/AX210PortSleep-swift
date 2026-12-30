import SwiftUI

struct PortSleepApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        MenuBarExtra("AX210PortSleep", systemImage: delegate.model.isActive ? "moon.zzz.fill" : "moon.zzz") {
            MenuContent(model: delegate.model)
        }
        Window("AX210PortSleep", id: MainWindow.id) {
            MainWindow(model: delegate.model)
        }
        .windowResizability(.contentSize)
        .restorationBehavior(.disabled)
        .defaultLaunchBehavior(delegate.model.isEnabled ? .suppressed : .presented)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()

    func applicationDidFinishLaunching(_ notification: Notification) {
        model.start()
        if !model.isEnabled { NSApp.activate() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// Never quits with the ports off.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        Task {
            await model.engine.restore()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}

private struct MenuContent: View {
    @Bindable var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Text(model.statusText)
        Toggle("Turn off before sleep", isOn: $model.isEnabled)
            .disabled(!model.canEnable && !model.isEnabled)
        Divider()
        Button("Settings…") {
            openWindow(id: MainWindow.id)
            NSApp.activate()
        }
        Button("Quit AX210PortSleep") { NSApp.terminate(nil) }
    }
}
