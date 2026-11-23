import AppKit
import Darwin
import Foundation

struct ProfileDirectories: Sendable, Equatable {
    let profileRoot: URL
    let isolatedHome: URL
    let isolatedUserData: URL
    let isolatedTmp: URL
    let keychainPath: URL
}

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

    let baseDirectory: URL
    let zaloExecutableURL: URL
    let realHomeDirectory: URL
    private let fileManager: FileManager

    init(
        baseDirectory: URL = ZaloProcessLauncher.defaultBaseDirectory(),
        zaloExecutablePath: String = ZaloProcessLauncher.defaultZaloExecutablePath,
        realHomeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        fileManager: FileManager = .default
    ) {
        self.baseDirectory = baseDirectory
        self.zaloExecutableURL = URL(fileURLWithPath: zaloExecutablePath)
        self.realHomeDirectory = realHomeDirectory
        self.fileManager = fileManager
    }

    static func defaultBaseDirectory() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport.appendingPathComponent("DualZalo", isDirectory: true)
    }

    func isZaloInstalled() -> Bool {
        fileManager.isExecutableFile(atPath: zaloExecutableURL.path)
    }

    func directories(for profile: ZaloProfile) -> ProfileDirectories {
        let profileRoot = baseDirectory
            .appendingPathComponent("Profiles", isDirectory: true)
            .appendingPathComponent(profile.id.uuidString, isDirectory: true)
        let isolatedHome = profileRoot.appendingPathComponent("Home", isDirectory: true)
        let isolatedUserData = profileRoot.appendingPathComponent("UserData", isDirectory: true)
        let isolatedTmp = profileRoot.appendingPathComponent("Tmp", isDirectory: true)
        let keychainPath = isolatedHome
            .appendingPathComponent("Library/Keychains", isDirectory: true)
            .appendingPathComponent("\(profile.id.uuidString).keychain-db")

        return ProfileDirectories(
            profileRoot: profileRoot,
            isolatedHome: isolatedHome,
            isolatedUserData: isolatedUserData,
            isolatedTmp: isolatedTmp,
            keychainPath: keychainPath
        )
    }

    @discardableResult
    func prepareDirectories(for profile: ZaloProfile, createKeychain: Bool = true) throws -> ProfileDirectories {
        let dirs = directories(for: profile)

        let requiredDirs: [URL] = [
            dirs.profileRoot,
            dirs.isolatedHome,
            dirs.isolatedHome.appendingPathComponent("Library/Application Support", isDirectory: true),
            dirs.isolatedHome.appendingPathComponent("Library/Caches", isDirectory: true),
            dirs.isolatedHome.appendingPathComponent("Library/Preferences", isDirectory: true),
            dirs.isolatedHome.appendingPathComponent("Library/Saved Application State", isDirectory: true),
            dirs.isolatedHome.appendingPathComponent("Library/Keychains", isDirectory: true),
            dirs.isolatedUserData,
            dirs.isolatedTmp
        ]

        do {
            for dir in requiredDirs {
                try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
            }
        } catch {
            throw LauncherError.directoryCreationFailed(error.localizedDescription)
        }

        // Symlink real ~/Downloads, ~/Desktop, and ~/Documents into isolatedHome
        for folderName in ["Downloads", "Desktop", "Documents"] {
            let source = realHomeDirectory.appendingPathComponent(folderName, isDirectory: true)
            let destination = dirs.isolatedHome.appendingPathComponent(folderName, isDirectory: true)
            ensureSymlinkIfNeeded(from: destination, to: source)
        }

        // Copy ~/.CFUserTextEncoding if present so macOS text encoding preferences match
        let realEncoding = realHomeDirectory.appendingPathComponent(".CFUserTextEncoding")
        let isolatedEncoding = dirs.isolatedHome.appendingPathComponent(".CFUserTextEncoding")
        if fileManager.fileExists(atPath: realEncoding.path),
           !fileManager.fileExists(atPath: isolatedEncoding.path) {
            try? fileManager.copyItem(at: realEncoding, to: isolatedEncoding)
        }

        // Secondary safeguard: create an isolated Keychain database per profile
        if createKeychain && !fileManager.fileExists(atPath: dirs.keychainPath.path) {
            createIsolatedKeychain(at: dirs.keychainPath)
        }

        // Remove stale empty com.apple.security.plist left by prior runs without --use-mock-keychain
        let securityPlist = dirs.isolatedHome.appendingPathComponent("Library/Preferences/com.apple.security.plist")
        if fileManager.fileExists(atPath: securityPlist.path),
           let data = try? Data(contentsOf: securityPlist),
           let dict = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
           let defaults = dict["DefaultKeychain"] as? [Any], defaults.isEmpty {
            try? fileManager.removeItem(at: securityPlist)
        }

        return dirs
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

        let dirs = try prepareDirectories(for: profile, createKeychain: true)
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
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/ps")
        proc.arguments = ["-axo", "pid=,command="]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice

        do {
            try proc.run()
        } catch {
            return [:]
        }

        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()

        guard let output = String(data: data, encoding: .utf8) else {
            return [:]
        }

        var result: [UUID: pid_t] = [:]
        let executablePrefix = zaloExecutableURL.path

        for line in output.split(separator: "\n") {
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
                let dirs = directories(for: profile)
                let userDataFlag = "--user-data-dir=\(dirs.isolatedUserData.path)"
                let zaloDataFlag = "--user-data-dir=\(dirs.isolatedHome.appendingPathComponent("Library/Application Support/ZaloData").path)"
                if command.contains(userDataFlag) || command.contains(zaloDataFlag) {
                    result[profile.id] = pid
                    break
                }
            }
        }

        return result
    }

    /// Computes actual disk usage of the isolated profile folder while strictly skipping symlinks
    /// (so symlinked ~/Downloads, ~/Desktop, and ~/Documents are never counted).
    func calculateStorageSize(for profile: ZaloProfile) -> Int64 {
        let root = directories(for: profile).profileRoot
        guard fileManager.fileExists(atPath: root.path) else { return 0 }

        let keys: [URLResourceKey] = [
            .isSymbolicLinkKey,
            .isRegularFileKey,
            .totalFileAllocatedSizeKey,
            .fileSizeKey
        ]

        guard let enumerator = fileManager.enumerator(
            at: root,
            includingPropertiesForKeys: keys,
            options: [],
            errorHandler: nil
        ) else {
            return 0
        }

        var totalBytes: Int64 = 0
        for case let fileURL as URL in enumerator {
            guard let values = try? fileURL.resourceValues(forKeys: Set(keys)) else { continue }
            if values.isSymbolicLink == true {
                enumerator.skipDescendants()
                continue
            }
            if values.isRegularFile == true {
                if let allocated = values.totalFileAllocatedSize {
                    totalBytes += Int64(allocated)
                } else if let size = values.fileSize {
                    totalBytes += Int64(size)
                }
            }
        }
        return totalBytes
    }

    func clearCaches(for profile: ZaloProfile) throws {
        let dirs = directories(for: profile)
        let isolatedZaloData = dirs.isolatedHome
            .appendingPathComponent("Library/Application Support/ZaloData", isDirectory: true)
        let cacheTargets: [URL] = [
            dirs.isolatedHome.appendingPathComponent("Library/Caches", isDirectory: true),
            dirs.isolatedUserData.appendingPathComponent("Cache", isDirectory: true),
            dirs.isolatedUserData.appendingPathComponent("Code Cache", isDirectory: true),
            dirs.isolatedUserData.appendingPathComponent("GPUCache", isDirectory: true),
            isolatedZaloData.appendingPathComponent("Cache", isDirectory: true),
            isolatedZaloData.appendingPathComponent("Code Cache", isDirectory: true),
            isolatedZaloData.appendingPathComponent("GPUCache", isDirectory: true),
            isolatedZaloData.appendingPathComponent("DawnCache", isDirectory: true),
            dirs.isolatedTmp
        ]

        for target in cacheTargets {
            guard fileManager.fileExists(atPath: target.path) else { continue }
            let contents = (try? fileManager.contentsOfDirectory(at: target, includingPropertiesForKeys: nil)) ?? []
            for item in contents {
                try? fileManager.removeItem(at: item)
            }
        }
    }

    func removeProfileData(for profile: ZaloProfile) throws {
        let root = directories(for: profile).profileRoot
        if fileManager.fileExists(atPath: root.path) {
            try fileManager.removeItem(at: root)
        }
    }

    // MARK: - Private Helpers

    private func ensureSymlinkIfNeeded(from destination: URL, to source: URL) {
        var isDir: ObjCBool = false
        guard fileManager.fileExists(atPath: source.path, isDirectory: &isDir), isDir.boolValue else {
            return
        }

        // Check existing item at destination using attributesOfItem (works even for broken symlinks)
        if let attrs = try? fileManager.attributesOfItem(atPath: destination.path) {
            let fileType = attrs[.type] as? FileAttributeType
            if fileType == .typeSymbolicLink {
                if let currentTarget = try? fileManager.destinationOfSymbolicLink(atPath: destination.path),
                   currentTarget == source.path {
                    return
                }
                try? fileManager.removeItem(at: destination)
            } else {
                // Never overwrite an existing real directory/file
                return
            }
        }

        try? fileManager.createSymbolicLink(at: destination, withDestinationURL: source)
    }

    private func createIsolatedKeychain(at keychainURL: URL) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        process.arguments = ["create-keychain", "-p", "", keychainURL.path]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
        process.waitUntilExit()
    }
}
