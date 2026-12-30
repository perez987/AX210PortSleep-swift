import Foundation

@main
enum Main {
    static func main() {
        let arguments = CommandLine.arguments
        if arguments.count == 3, arguments[1] == BluetoothCommand.flag {
            guard let action = BluetoothAction(rawValue: arguments[2]) else { exit(64) }
            exit(BluetoothCommand.performInThisProcess(action).rawValue)
        }
        PortSleepApp.main()
    }
}
