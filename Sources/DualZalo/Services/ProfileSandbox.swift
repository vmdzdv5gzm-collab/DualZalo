import Foundation

struct ProfileDirectories: Sendable, Equatable {
    let profileRoot: URL
    let isolatedHome: URL
    let isolatedUserData: URL
    let isolatedTmp: URL
    let keychainPath: URL
}

/// Manages per-profile isolated directory trees, user folder symlinks, keychain DBs, disk sizing, and cache cleanup.
final class ProfileSandbox: @unchecked Sendable {
    static let isolatedLibrarySubpaths = [
        "Library/Application Support",
        "Library/Caches",
        "Library/Preferences",
        "Library/Saved Application State",
        "Library/Keychains"
    ]

    static let linkedUserFolders = ["Downloads", "Desktop", "Documents"]

    let baseDirectory: URL
    let realHomeDirectory: URL
    private let fileManager: FileManager

    init(
        baseDirectory: URL = ProfileSandbox.defaultBaseDirectory(),
        realHomeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        fileManager: FileManager = .default
    ) {
        self.baseDirectory = baseDirectory
        self.realHomeDirectory = realHomeDirectory
        self.fileManager = fileManager
    }

    static func defaultBaseDirectory() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport.appendingPathComponent("DualZalo", isDirectory: true)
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

        var requiredDirs: [URL] = [
            dirs.profileRoot,
            dirs.isolatedHome,
            dirs.isolatedUserData,
            dirs.isolatedTmp
        ]
        requiredDirs.append(contentsOf: Self.isolatedLibrarySubpaths.map {
            dirs.isolatedHome.appendingPathComponent($0, isDirectory: true)
        })

        do {
            for dir in requiredDirs {
                try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
            }
        } catch {
            throw LauncherError.directoryCreationFailed(error.localizedDescription)
        }

        // Symlink real ~/Downloads, ~/Desktop, and ~/Documents into isolatedHome
        for folderName in Self.linkedUserFolders {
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

        if createKeychain && !fileManager.fileExists(atPath: dirs.keychainPath.path) {
            _ = try? ProcessRunner.run(
                executablePath: "/usr/bin/security",
                arguments: ["create-keychain", "-p", "", dirs.keychainPath.path]
            )
        }

        removeStaleEmptySecurityPlist(in: dirs.isolatedHome)
        return dirs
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

        if let attrs = try? fileManager.attributesOfItem(atPath: destination.path) {
            let fileType = attrs[.type] as? FileAttributeType
            if fileType == .typeSymbolicLink {
                if let currentTarget = try? fileManager.destinationOfSymbolicLink(atPath: destination.path),
                   currentTarget == source.path {
                    return
                }
                try? fileManager.removeItem(at: destination)
            } else {
                return
            }
        }

        try? fileManager.createSymbolicLink(at: destination, withDestinationURL: source)
    }

    private func removeStaleEmptySecurityPlist(in isolatedHome: URL) {
        let securityPlist = isolatedHome.appendingPathComponent("Library/Preferences/com.apple.security.plist")
        guard fileManager.fileExists(atPath: securityPlist.path),
              let data = try? Data(contentsOf: securityPlist),
              let dict = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let defaults = dict["DefaultKeychain"] as? [Any],
              defaults.isEmpty else {
            return
        }
        try? fileManager.removeItem(at: securityPlist)
    }
}
