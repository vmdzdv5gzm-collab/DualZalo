import Foundation

struct ProcessResult: Sendable, Equatable {
    let status: Int32
    let stdout: String
    let stderr: String

    var succeeded: Bool { status == 0 }
}

/// Shared synchronous helper runner for macOS CLI utilities (`ps`, `security`, `codesign`).
enum ProcessRunner {
    static func run(
        executablePath: String,
        arguments: [String],
        captureStdout: Bool = false,
        captureStderr: Bool = false
    ) throws -> ProcessResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = arguments

        let stdoutPipe = captureStdout ? Pipe() : nil
        let stderrPipe = captureStderr ? Pipe() : nil
        process.standardOutput = stdoutPipe ?? FileHandle.nullDevice
        process.standardError = stderrPipe ?? FileHandle.nullDevice

        try process.run()

        let stdoutData = stdoutPipe?.fileHandleForReading.readDataToEndOfFile() ?? Data()
        let stderrData = stderrPipe?.fileHandleForReading.readDataToEndOfFile() ?? Data()
        process.waitUntilExit()

        return ProcessResult(
            status: process.terminationStatus,
            stdout: String(data: stdoutData, encoding: .utf8) ?? "",
            stderr: String(data: stderrData, encoding: .utf8) ?? ""
        )
    }
}

/// Shared byte-size formatting so dashboard cards, storage overview, and rows stay consistent.
enum ByteSizeFormatter {
    static func format(_ bytes: Int64?) -> String {
        guard let bytes else { return "Calculating…" }
        if bytes == 0 { return "0 KB" }
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }
}

/// Shared user-facing copy helpers.
enum ProfileCopy {
    static func countLabel(for count: Int) -> String {
        count == 1 ? "1 profile" : "\(count) profiles"
    }
}
