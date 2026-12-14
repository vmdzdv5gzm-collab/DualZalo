import AppKit
import Darwin
import Foundation

struct LaunchConfiguration: Sendable, Equatable {
    let executableURL: URL
    let arguments: [String]
    let environment: [String: String]
}

enum LauncherError: LocalizedError, Equatable {
    case zaloNotInstalled(String)
    case directoryCreationFailed(String)
    case launchFailed(String)

    var errorDescription: String? {
        switch self {
        case .zaloNotInstalled(let path):
            return "Zalo Desktop was not found at \(path). Please install Zalo from zalo.me/pc into /Applications/Zalo.app."
        case .directoryCreationFailed(let detail):
            return "Failed to prepare isolated profile folders: \(detail)"
        case .launchFailed(let detail):
            return "Failed to launch Zalo instance: \(detail)"
        }
    }
}

final class ZaloProcessLauncher: @unchecked Sendable {
    static let defaultZaloExecutablePath = "/Applications/Zalo.app/Contents/MacOS/Zalo"

    let sandbox: ProfileSandbox
    let zaloExecutableURL: URL
    private let fileManager: FileManager

    var baseDirectory: URL { sandbox.baseDirectory }
    var realHomeDirectory: URL { sandbox.realHomeDirectory }

    init(
        baseDirectory: URL = ProfileSandbox.defaultBaseDirectory(),
        zaloExecutablePath: String = ZaloProcessLauncher.defaultZaloExecutablePath,
        realHomeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        fileManager: FileManager = .default
    ) {
        self.sandbox = ProfileSandbox(
            baseDirectory: baseDirectory,
            realHomeDirectory: realHomeDirectory,
            fileManager: fileManager
        )
        self.zaloExecutableURL = URL(fileURLWithPath: zaloExecutablePath)
        self.fileManager = fileManager
    }

    static func defaultBaseDirectory() -> URL {
        ProfileSandbox.defaultBaseDirectory()
    }

    func isZaloInstalled() -> Bool {
        fileManager.isExecutableFile(atPath: zaloExecutableURL.path)
    }

    func directories(for profile: ZaloProfile) -> ProfileDirectories {
        sandbox.directories(for: profile)
    }

    @discardableResult
    func prepareDirectories(for profile: ZaloProfile, createKeychain: Bool = true) throws -> ProfileDirectories {
        try sandbox.prepareDirectories(for: profile, createKeychain: createKeychain)
    }

    func calculateStorageSize(for profile: ZaloProfile) -> Int64 {
        sandbox.calculateStorageSize(for: profile)
    }

    func clearCaches(for profile: ZaloProfile) throws {
        try sandbox.clearCaches(for: profile)
    }

    func removeProfileData(for profile: ZaloProfile) throws {
        try sandbox.removeProfileData(for: profile)
    }

    func launchConfiguration(
        for profile: ZaloProfile,
        directories: ProfileDirectories,
        baseEnvironment: [String: String] = ProcessInfo.processInfo.environment
    ) -> LaunchConfiguration {
        let arguments = [
            "--user-data-dir=\(directories.isolatedUserData.path)",
            "--password-store=basic",
            "--use-mock-keychain",
            "--no-sandbox"
        ]

        var env = baseEnvironment
        env["HOME"] = directories.isolatedHome.path
        env["CFFIXED_USER_HOME"] = directories.isolatedHome.path
        env["TMPDIR"] = directories.isolatedTmp.path
        env["ZALO_PROFILE_ID"] = profile.id.uuidString

        return LaunchConfiguration(
            executableURL: zaloExecutableURL,
            arguments: arguments,
            environment: env
        )
    }

    func launch(
        profile: ZaloProfile,
        onTermination: @escaping @Sendable (pid_t, Int32) -> Void
    ) throws -> pid_t {
        guard isZaloInstalled() else {
            throw LauncherError.zaloNotInstalled(zaloExecutableURL.path)
        }

        let dirs = try sandbox.prepareDirectories(for: profile, createKeychain: true)
        let config = launchConfiguration(for: profile, directories: dirs)

        let process = Process()
        process.executableURL = config.executableURL
        process.arguments = config.arguments
        process.environment = config.environment
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { finishedProcess in
            onTermination(finishedProcess.processIdentifier, finishedProcess.terminationStatus)
        }

        do {
            try process.run()
            return process.processIdentifier
        } catch {
            throw LauncherError.launchFailed(error.localizedDescription)
        }
    }

    /// Gracefully terminates a running Zalo process without ever using SIGKILL as the primary stop method.
    func gracefulStop(pid: pid_t, timeoutSeconds: TimeInterval = 5.0) async -> Bool {
        guard isProcessAlive(pid) else { return true }

        await MainActor.run {
            if let app = NSRunningApplication(processIdentifier: pid) {
                _ = app.terminate()
            }
        }

        let initialGraceEnd = Date().addingTimeInterval(min(1.5, timeoutSeconds * 0.3))
        while Date() < initialGraceEnd {
            if !isProcessAlive(pid) { return true }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }

        if isProcessAlive(pid) {
            _ = kill(pid, SIGTERM)
        }

        let totalDeadline = Date().addingTimeInterval(max(0.5, timeoutSeconds - 1.5))
        while Date() < totalDeadline {
            if !isProcessAlive(pid) { return true }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }

        return !isProcessAlive(pid)
    }

    @MainActor
    @discardableResult
    func focusWindow(pid: pid_t) -> Bool {
        guard let app = NSRunningApplication(processIdentifier: pid) else {
            return false
        }
        if app.isHidden {
            app.unhide()
        }
        return app.activate()
    }

    func isProcessAlive(_ pid: pid_t) -> Bool {
        guard pid > 0 else { return false }
        if kill(pid, 0) == 0 {
            return true
        }
        return errno == EPERM
    }

    /// Discovers already-running isolated Zalo main processes (including those launched from Dock wrappers
    /// or surviving across DualZalo restarts) by matching `--user-data-dir=<profileUserData>`.
    func discoverRunningProfilePIDs(for profiles: [ZaloProfile]) -> [UUID: pid_t] {
        guard let result = try? ProcessRunner.run(
            executablePath: "/bin/ps",
            arguments: ["-axo", "pid=,command="],
            captureStdout: true
        ), result.succeeded else {
            return [:]
        }

        var discovered: [UUID: pid_t] = [:]
        let executablePrefix = zaloExecutableURL.path

        for line in result.stdout.split(separator: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard let spaceIndex = trimmed.firstIndex(where: { $0.isWhitespace }) else { continue }
            let pidString = String(trimmed[..<spaceIndex])
            let command = String(trimmed[spaceIndex...]).trimmingCharacters(in: .whitespaces)

            guard let pid = pid_t(pidString),
                  command.hasPrefix(executablePrefix),
                  !command.contains("Zalo Helper"),
                  !command.contains("ZaloCall"),
                  !command.contains("ZaloCap") else {
                continue
            }

            for profile in profiles {
                let dirs = sandbox.directories(for: profile)
                let userDataFlag = "--user-data-dir=\(dirs.isolatedUserData.path)"
                let zaloDataFlag = "--user-data-dir=\(dirs.isolatedHome.appendingPathComponent("Library/Application Support/ZaloData").path)"
                if command.contains(userDataFlag) || command.contains(zaloDataFlag) {
                    discovered[profile.id] = pid
                    break
                }
            }
        }

        return discovered
    }
}
