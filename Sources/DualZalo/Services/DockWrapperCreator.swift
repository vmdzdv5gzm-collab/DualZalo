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

            // 1. Write executable launcher script
            let launcherScriptURL = macOSURL.appendingPathComponent("launcher")
            let script = buildLauncherScript(profile: profile, directories: dirs)
            try script.write(to: launcherScriptURL, atomically: true, encoding: .utf8)
            try fileManager.setAttributes([.posixPermissions: NSNumber(value: Int16(0o755))], ofItemAtPath: launcherScriptURL.path)

            // 2. Copy Zalo icon (icon.icns or fallback app.icns)
            let copiedIconName = copyZaloIcon(into: resourcesURL)

            // 3. Write PkgInfo
            let pkgInfoURL = contentsURL.appendingPathComponent("PkgInfo")
            try "APPL????".write(to: pkgInfoURL, atomically: true, encoding: .ascii)

            // 4. Write Info.plist with unique CFBundleIdentifier
            let infoPlistURL = contentsURL.appendingPathComponent("Info.plist")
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
            try plistData.write(to: infoPlistURL, options: .atomic)
        } catch let error as DockWrapperError {
            throw error
        } catch {
            throw DockWrapperError.bundleCreationFailed(error.localizedDescription)
        }

        // 5. Ad-hoc sign bundle so macOS Gatekeeper allows launching from Dock or Spotlight
        try signBundle(at: appURL)
        return appURL
    }

    // MARK: - Private Helpers

    private func buildLauncherScript(profile: ZaloProfile, directories: ProfileDirectories) -> String {
        let profileID = shellEscape(profile.id.uuidString)
        let isolatedHome = shellEscape(directories.isolatedHome.path)
        let isolatedUserData = shellEscape(directories.isolatedUserData.path)
        let isolatedTmp = shellEscape(directories.isolatedTmp.path)
        let zaloBinary = shellEscape(launcher.zaloExecutableURL.path)

        return """
        #!/bin/zsh
        set -euo pipefail

        PROFILE_ID=\(profileID)
        ISOLATED_HOME=\(isolatedHome)
        ISOLATED_USER_DATA=\(isolatedUserData)
        ISOLATED_TMP=\(isolatedTmp)
        ZALO_BIN=\(zaloBinary)

        mkdir -p "$ISOLATED_HOME/Library/Application Support" \\
                 "$ISOLATED_HOME/Library/Caches" \\
                 "$ISOLATED_HOME/Library/Preferences" \\
                 "$ISOLATED_HOME/Library/Saved Application State" \\
                 "$ISOLATED_HOME/Library/Keychains" \\
                 "$ISOLATED_USER_DATA" \\
                 "$ISOLATED_TMP"

        export HOME="$ISOLATED_HOME"
        export CFFIXED_USER_HOME="$ISOLATED_HOME"
        export TMPDIR="$ISOLATED_TMP"
        export ZALO_PROFILE_ID="$PROFILE_ID"

        exec "$ZALO_BIN" \\
          --user-data-dir="$ISOLATED_USER_DATA" \\
          --password-store=basic \\
          --use-mock-keychain \\
          --no-sandbox
        """
    }

    private func copyZaloIcon(into resourcesURL: URL) -> String? {
        let candidates = ["icon.icns", "app.icns", "AppIcon.icns"]
        for candidate in candidates {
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
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        process.arguments = ["--force", "--deep", "--sign", "-", appURL.path]

        let errorPipe = Pipe()
        process.standardOutput = FileHandle.nullDevice
        process.standardError = errorPipe

        do {
            try process.run()
        } catch {
            throw DockWrapperError.codesignFailed(error.localizedDescription)
        }

        let errData = errorPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        if process.terminationStatus != 0 {
            let errText = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Unknown codesign error"
            throw DockWrapperError.codesignFailed(errText)
        }
    }

    private func shellEscape(_ value: String) -> String {
        let escaped = value.replacingOccurrences(of: "'", with: "'\"'\"'")
        return "'\(escaped)'"
    }
}
