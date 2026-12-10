import Foundation

struct ProcessOutput: Sendable {
    let status: Int32
    let stdout: Data
    let stderr: Data
}

enum ProcessRunner {
    /// Runs a child process synchronously, capturing stdout and stderr.
    /// `prepare` runs before launch (e.g. to register the process for cancellation);
    /// `onStderr` receives stderr chunks as they arrive (e.g. progress output).
    static func run(
        _ executable: String,
        arguments: [String],
        prepare: ((Process) throws -> Void)? = nil,
        onStderr: (@Sendable (Data) -> Void)? = nil
    ) throws -> ProcessOutput {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        try prepare?(process)

        var stderrBuffer = Data()
        let stderrLock = NSLock()
        stderrPipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            guard !chunk.isEmpty else { return }
            stderrLock.lock()
            stderrBuffer.append(chunk)
            stderrLock.unlock()
            onStderr?(chunk)
        }

        try process.run()
        let stdout = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        stderrPipe.fileHandleForReading.readabilityHandler = nil
        let remainingStderr = stderrPipe.fileHandleForReading.readDataToEndOfFile()
        stderrLock.lock()
        stderrBuffer.append(remainingStderr)
        let stderr = stderrBuffer
        stderrLock.unlock()

        return ProcessOutput(status: process.terminationStatus, stdout: stdout, stderr: stderr)
    }
}
