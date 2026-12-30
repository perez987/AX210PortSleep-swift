import Foundation

enum ProcessRunner {
    struct Result: Sendable {
        /// Exit code, -1 if it could not run or crashed, -2 if it ran out of time.
        var code: Int32
        var output: String
    }

    /// Runs a program with a time limit, so that it can't hold up sleep.
    /// Blocks the calling thread: use it only from the engine's queue.
    static func run(_ executable: URL, _ arguments: [String], timeout: TimeInterval) -> Result {
        let process = Process()
        let pipe = Pipe()
        let finished = DispatchSemaphore(value: 0)
        process.executableURL = executable
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { _ in finished.signal() }
        do { try process.run() } catch { return Result(code: -1, output: "") }

        guard finished.wait(timeout: .now() + timeout) == .success else {
            kill(process.processIdentifier, SIGKILL)
            _ = finished.wait(timeout: .now() + 1)
            return Result(code: -2, output: "")
        }
        // uhubctl prints a few KB at most, which fits in the pipe's buffer.
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let code = process.terminationReason == .exit ? process.terminationStatus : -1
        return Result(code: code, output: String(decoding: data, as: UTF8.self))
    }
}
