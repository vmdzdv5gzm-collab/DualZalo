import Foundation

enum DockWrapperError: LocalizedError, Equatable {
    case zaloNotInstalled(String)
    case bundleCreationFailed(String)
    case codesignFailed(String)

    var errorDescription: String? {
        switch self {
        case .zaloNotInstalled(let path):
            return "Cannot create Dock shortcut because Zalo was not found at \(path)."
        case .bundleCreationFailed(let detail):
            return "Failed to create Dock app bundle: \(detail)"
        case .codesignFailed(let detail):
            return "Failed to sign Dock app bundle: \(detail)"
        }
    }
}

final class DockWrapperCreator: @unchecked Sendable {
    private let launcher: ZaloProcessLauncher
    private let applicationsDirectory: URL
    private let zaloResourcesDirectory: URL
    private let fileManager: FileManager

    init(
        launcher: ZaloProcessLauncher,
        applicationsDirectory: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true),
        zaloResourcesDirectory: URL = URL(fileURLWithPath: "/Applications/Zalo.app/Contents/Resources", isDirectory: true),
        fileManager: FileManager = .default
    ) {
        self.launcher = launcher
        self.applicationsDirectory = applicationsDirectory
        self.zaloResourcesDirectory = zaloResourcesDirectory
        self.fileManager = fileManager
    }

    func wrapperURL(for profile: ZaloProfile) -> URL {
        applicationsDirectory.appendingPathComponent("Zalo - \(profile.sanitizedBundleName).app", isDirectory: true)
    }

    func wrapperExists(for profile: ZaloProfile) -> Bool {
        fileManager.fileExists(atPath: wrapperURL(for: profile).path)
    }

    @discardableResult
    func createWrapper(for profile: ZaloProfile, requireInstalledZalo: Bool = true) throws -> URL {
        if requireInstalledZalo && !launcher.isZaloInstalled() {
            throw DockWrapperError.zaloNotInstalled(launcher.zaloExecutableURL.path)
        }

        let dirs = try launcher.prepareDirectories(for: profile, createKeychain: true)
        let appURL = wrapperURL(for: profile)
        let contentsURL = appURL.appendingPathComponent("Contents", isDirectory: true)
        let macOSURL = contentsURL.appendingPathComponent("MacOS", isDirectory: true)
        let resourcesURL = contentsURL.appendingPathComponent("Resources", isDirectory: true)

        do {
            try fileManager.createDirectory(at: applicationsDirectory, withIntermediateDirectories: true)
            if fileManager.fileExists(atPath: appURL.path) {
                try fileManager.removeItem(at: appURL)
            }
            try fileManager.createDirectory(at: macOSURL, withIntermediateDirectories: true)
            try fileManager.createDirectory(at: resourcesURL, withIntermediateDirectories: true)

            let launcherScriptURL = macOSURL.appendingPathComponent("launcher")
            let script = buildLauncherScript(profile: profile, directories: dirs)
            try script.write(to: launcherScriptURL, atomically: true, encoding: .utf8)
            try fileManager.setAttributes([.posixPermissions: NSNumber(value: Int16(0o755))], ofItemAtPath: launcherScriptURL.path)

            let copiedIconName = copyZaloIcon(into: resourcesURL)
            try "APPL????".write(to: contentsURL.appendingPathComponent("PkgInfo"), atomically: true, encoding: .ascii)

            var plist: [String: Any] = [
                "CFBundleDevelopmentRegion": "en",
                "CFBundleDisplayName": "Zalo - \(profile.name)",
                "CFBundleExecutable": "launcher",
                "CFBundleIdentifier": "com.dualzalo.wrapper.\(profile.id.uuidString)",
                "CFBundleInfoDictionaryVersion": "6.0",
                "CFBundleName": "Zalo - \(profile.name)",
                "CFBundlePackageType": "APPL",
                "CFBundleShortVersionString": "1.0",
                "CFBundleVersion": "1",
                "LSMinimumSystemVersion": "14.0",
                "NSHighResolutionCapable": true,
                "NSMicrophoneUsageDescription": "Zalo requires access to your microphone for voice and video calls.",
                "NSCameraUsageDescription": "Zalo requires access to your camera for video calls.",
                "NSBluetoothAlwaysUsageDescription": "Zalo requires access to Bluetooth audio devices for calls."
            ]
            if let copiedIconName {
                plist["CFBundleIconFile"] = copiedIconName
            }

            let plistData = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            try plistData.write(to: contentsURL.appendingPathComponent("Info.plist"), options: .atomic)
        } catch let error as DockWrapperError {
            throw error
        } catch {
            throw DockWrapperError.bundleCreationFailed(error.localizedDescription)
        }

        try signBundle(at: appURL)
        return appURL
    }

    // MARK: - Private Helpers

    /// Generates the launcher script directly from `ZaloProcessLauncher.launchConfiguration` and
    /// `ProfileSandbox.isolatedLibrarySubpaths` so launch flags and env vars have a single source of truth.
    private func buildLauncherScript(profile: ZaloProfile, directories: ProfileDirectories) -> String {
        let config = launcher.launchConfiguration(for: profile, directories: directories, baseEnvironment: [:])

        let ensureDirs = ([
            directories.isolatedUserData.path,
            directories.isolatedTmp.path
        ] + ProfileSandbox.isolatedLibrarySubpaths.map {
            directories.isolatedHome.appendingPathComponent($0, isDirectory: true).path
        })
        .map(shellEscape)
        .joined(separator: " \\\n         ")

        let envExports = config.environment
            .sorted(by: { $0.key < $1.key })
            .map { "export \($0.key)=\(shellEscape($0.value))" }
            .joined(separator: "\n")

        let escapedArgs = config.arguments
            .map(shellEscape)
            .joined(separator: " \\\n  ")

        return """
        #!/bin/zsh
        set -euo pipefail

        mkdir -p \(ensureDirs)

        \(envExports)

        exec \(shellEscape(config.executableURL.path)) \\
          \(escapedArgs)
        """
    }

    private func copyZaloIcon(into resourcesURL: URL) -> String? {
        for candidate in ["icon.icns", "app.icns", "AppIcon.icns"] {
            let sourceIcon = zaloResourcesDirectory.appendingPathComponent(candidate)
            if fileManager.fileExists(atPath: sourceIcon.path) {
                let destIcon = resourcesURL.appendingPathComponent("icon.icns")
                try? fileManager.copyItem(at: sourceIcon, to: destIcon)
                if fileManager.fileExists(atPath: destIcon.path) {
                    return "icon.icns"
                }
            }
        }
        return nil
    }

    private func signBundle(at appURL: URL) throws {
        do {
            let result = try ProcessRunner.run(
                executablePath: "/usr/bin/codesign",
                arguments: ["--force", "--deep", "--sign", "-", appURL.path],
                captureStderr: true
            )
            if !result.succeeded {
                let errText = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                throw DockWrapperError.codesignFailed(errText.isEmpty ? "Unknown codesign error" : errText)
            }
        } catch let error as DockWrapperError {
            throw error
        } catch {
            throw DockWrapperError.codesignFailed(error.localizedDescription)
        }
    }

    private func shellEscape(_ value: String) -> String {
        "'\(value.replacingOccurrences(of: "'", with: "'\"'\"'"))'"
    }
}
