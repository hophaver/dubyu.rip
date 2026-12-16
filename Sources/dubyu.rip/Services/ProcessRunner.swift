import Foundation

/// Runs a subprocess off the cooperative thread pool. Reads stdout and stderr concurrently
/// (no pipe-buffer deadlocks) and terminates the process when the calling task is cancelled.
enum ProcessRunner {
    struct Output: Sendable {
        let status: Int32
        let stdout: Data
        let stderr: Data

        var stdoutString: String { String(decoding: stdout, as: UTF8.self) }
        var stderrString: String { String(decoding: stderr, as: UTF8.self) }
    }

    final class Buffer: @unchecked Sendable {
        private let lock = NSLock()
        private var data = Data()

        func append(_ chunk: Data) {
            lock.lock(); data.append(chunk); lock.unlock()
        }

        var value: Data {
            lock.lock(); defer { lock.unlock() }
            return data
        }
    }

    /// Collects output; `onStdoutLine`/`onStderrLine` receive lines as they arrive (for progress).
    static func run(
        _ executable: URL,
        _ arguments: [String],
        workingDirectory: URL? = nil,
        timeout: TimeInterval? = nil,
        onStdoutLine: (@Sendable (String) -> Void)? = nil,
        onStderrLine: (@Sendable (String) -> Void)? = nil
    ) async throws -> Output {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        if let workingDirectory { process.currentDirectoryURL = workingDirectory }
        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe
        process.standardInput = FileHandle.nullDevice

        let out = Buffer()
        let err = Buffer()
        let outLines = LineSplitter(onStdoutLine)
        let errLines = LineSplitter(onStderrLine)

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Output, Error>) in
                let group = DispatchGroup()
                group.enter()
                group.enter()
                outPipe.fileHandleForReading.readabilityHandler = { h in
                    let d = h.availableData
                    if d.isEmpty {
                        h.readabilityHandler = nil
                        outLines.flush()
                        group.leave()
                    } else {
                        out.append(d)
                        outLines.feed(d)
                    }
                }
                errPipe.fileHandleForReading.readabilityHandler = { h in
                    let d = h.availableData
                    if d.isEmpty {
                        h.readabilityHandler = nil
                        errLines.flush()
                        group.leave()
                    } else {
                        err.append(d)
                        errLines.feed(d)
                    }
                }
                process.terminationHandler = { p in
                    // Wait for both pipes to hit EOF so no output is lost.
                    DispatchQueue.global(qos: .utility).async {
                        _ = group.wait(timeout: .now() + 5)
                        outPipe.fileHandleForReading.readabilityHandler = nil
                        errPipe.fileHandleForReading.readabilityHandler = nil
                        continuation.resume(returning: Output(status: p.terminationStatus, stdout: out.value, stderr: err.value))
                    }
                }
                do {
                    try process.run()
                } catch {
                    outPipe.fileHandleForReading.readabilityHandler = nil
                    errPipe.fileHandleForReading.readabilityHandler = nil
                    continuation.resume(throwing: error)
                    return
                }
                if let timeout {
                    DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                        if process.isRunning { process.terminate() }
                    }
                }
            }
        } onCancel: {
            if process.isRunning { process.terminate() }
        }
    }

    /// Splits a byte stream into lines (handles `\n` and `\r`, which yt-dlp uses for progress).
    final class LineSplitter: @unchecked Sendable {
        private let lock = NSLock()
        private var pending = Data()
        private let handler: (@Sendable (String) -> Void)?

        init(_ handler: (@Sendable (String) -> Void)?) { self.handler = handler }

        func feed(_ data: Data) {
            guard let handler else { return }
            lock.lock()
            pending.append(data)
            var lines: [String] = []
            while let idx = pending.firstIndex(where: { $0 == 0x0A || $0 == 0x0D }) {
                let lineData = pending[pending.startIndex..<idx]
                pending.removeSubrange(pending.startIndex...idx)
                let s = String(decoding: lineData, as: UTF8.self).trimmingCharacters(in: .whitespaces)
                if !s.isEmpty { lines.append(s) }
            }
            lock.unlock()
            lines.forEach(handler)
        }

        func flush() {
            guard let handler else { return }
            lock.lock()
            let s = String(decoding: pending, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            pending.removeAll()
            lock.unlock()
            if !s.isEmpty { handler(s) }
        }
    }
}
