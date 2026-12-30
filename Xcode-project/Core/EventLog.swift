import Foundation
import Synchronization

/// Writes to ~/Library/Logs and sends each line to the interface.
final class EventLog: Sendable {
    static let url = URL.libraryDirectory.appending(path: "Logs/AX210PortSleep-App.log")

    let lines: AsyncStream<String>
    private let continuation: AsyncStream<String>.Continuation
    private let file: Mutex<FileHandle?>

    init() {
        (lines, continuation) = AsyncStream.makeStream()
        let path = Self.url.path(percentEncoded: false)
        if !FileManager.default.fileExists(atPath: path) {
            FileManager.default.createFile(atPath: path, contents: nil)
        }
        file = Mutex(FileHandle(forWritingAtPath: path))
    }

    func write(_ message: String) {
        let time = Date.now.formatted(.verbatim(
            "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits):\(second: .twoDigits)",
            locale: Locale(identifier: "en_US_POSIX"), timeZone: .current, calendar: Calendar(identifier: .gregorian)))
        let line = "\(time) \(message)"
        file.withLock { file in
            _ = try? file?.seekToEnd()
            try? file?.write(contentsOf: Data((line + "\n").utf8))
        }
        continuation.yield(line)
    }

    static func recentLines(_ count: Int) -> [String] {
        let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        return text.split(separator: "\n").suffix(count).map(String.init)
    }
}
