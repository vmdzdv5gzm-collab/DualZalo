import Foundation
import Testing
@testable import DualZalo

@Suite("DualZalo Core Isolation & Packaging Tests")
struct DualZaloTests {
    private func makeTempDirectory() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("DualZaloTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @MainActor
    @Test("Initializes default Personal & Work profiles and persists CRUD changes")
    func defaultProfilesAndPersistenceRoundTrip() throws {
        let tempRoot = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let launcher = ZaloProcessLauncher(baseDirectory: tempRoot)
        let store = ProfileStore(launcher: launcher, startBackgroundMonitor: false)

        #expect(store.profiles.count == 2)
        #expect(store.profiles[0].name == "Zalo 1 — Personal")
        #expect(store.profiles[0].colorHex == "#0068FF")
        #expect(store.profiles[1].name == "Zalo 2 — Work")
        #expect(store.profiles[1].colorHex == "#10B981")

        let profilesJSON = tempRoot.appendingPathComponent("profiles.json")
        #expect(FileManager.default.fileExists(atPath: profilesJSON.path))

        store.addProfile(name: "Zalo 3 — Shop", colorHex: "#F59E0B", iconName: "cart.fill")
        #expect(store.profiles.count == 3)

        let reloaded = ProfileStore(launcher: launcher, startBackgroundMonitor: false)
        #expect(reloaded.profiles.count == 3)
        #expect(reloaded.profiles[2].name == "Zalo 3 — Shop")
        #expect(reloaded.profiles[2].colorHex == "#F59E0B")
    }

    @Test("Prepares isolated directories, symlinks user folders, and skips symlinks in disk usage")
    func prepareDirectoriesAndLaunchConfigurationIsolation() throws {
        let tempRoot = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let fakeBase = tempRoot.appendingPathComponent("DualZalo", isDirectory: true)
        let fakeRealHome = tempRoot.appendingPathComponent("RealHome", isDirectory: true)
        for folder in ["Downloads", "Desktop", "Documents"] {
            try FileManager.default.createDirectory(
                at: fakeRealHome.appendingPathComponent(folder, isDirectory: true),
                withIntermediateDirectories: true
            )
        }
        try Data("0:0\n".utf8).write(to: fakeRealHome.appendingPathComponent(".CFUserTextEncoding"))

        // Write a 2 MB file inside fake Downloads to ensure calculateStorageSize never traverses symlinks
        let largeDownload = fakeRealHome.appendingPathComponent("Downloads/large_asset.bin")
        try Data(repeating: 0xAB, count: 2_000_000).write(to: largeDownload)

        let launcher = ZaloProcessLauncher(
            baseDirectory: fakeBase,
            realHomeDirectory: fakeRealHome
        )
        let profile = ZaloProfile(name: "Test Account")
        let dirs = try launcher.prepareDirectories(for: profile, createKeychain: false)

        let expectedSubdirs = [
            dirs.isolatedHome.appendingPathComponent("Library/Application Support"),
            dirs.isolatedHome.appendingPathComponent("Library/Caches"),
            dirs.isolatedHome.appendingPathComponent("Library/Preferences"),
            dirs.isolatedHome.appendingPathComponent("Library/Saved Application State"),
            dirs.isolatedHome.appendingPathComponent("Library/Keychains"),
            dirs.isolatedUserData,
            dirs.isolatedTmp
        ]
        for dir in expectedSubdirs {
            #expect(FileManager.default.fileExists(atPath: dir.path))
        }

        for folder in ["Downloads", "Desktop", "Documents"] {
            let linkPath = dirs.isolatedHome.appendingPathComponent(folder).path
            let target = try FileManager.default.destinationOfSymbolicLink(atPath: linkPath)
            #expect(target == fakeRealHome.appendingPathComponent(folder).path)
        }

        #expect(FileManager.default.fileExists(atPath: dirs.isolatedHome.appendingPathComponent(".CFUserTextEncoding").path))

        // Write 2048 bytes inside UserData and assert disk size stays well below the 2 MB symlinked download
        let localData = dirs.isolatedUserData.appendingPathComponent("session.db")
        try Data(repeating: 0x11, count: 2048).write(to: localData)
        let computedBytes = launcher.calculateStorageSize(for: profile)
        #expect(computedBytes >= 2048)
        #expect(computedBytes < 500_000)

        let config = launcher.launchConfiguration(for: profile, directories: dirs, baseEnvironment: [:])
        #expect(config.arguments == [
            "--user-data-dir=\(dirs.isolatedUserData.path)",
            "--password-store=basic",
            "--use-mock-keychain",
            "--no-sandbox"
        ])
        #expect(config.environment["HOME"] == dirs.isolatedHome.path)
        #expect(config.environment["CFFIXED_USER_HOME"] == dirs.isolatedHome.path)
        #expect(config.environment["TMPDIR"] == dirs.isolatedTmp.path)
        #expect(config.environment["ZALO_PROFILE_ID"] == profile.id.uuidString)
    }

    @Test("Creates ad-hoc signed standalone Dock wrapper bundle with unique CFBundleIdentifier")
    func dockWrapperBundleCreationAndCodesign() throws {
        let tempRoot = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let fakeBase = tempRoot.appendingPathComponent("DualZalo", isDirectory: true)
        let fakeApps = tempRoot.appendingPathComponent("Applications", isDirectory: true)
        let fakeRealHome = tempRoot.appendingPathComponent("RealHome", isDirectory: true)
        try FileManager.default.createDirectory(at: fakeRealHome, withIntermediateDirectories: true)

        let launcher = ZaloProcessLauncher(
            baseDirectory: fakeBase,
            realHomeDirectory: fakeRealHome
        )
        let creator = DockWrapperCreator(
            launcher: launcher,
            applicationsDirectory: fakeApps
        )

        let profile = ZaloProfile(name: "Work & Client")
        let bundleURL = try creator.createWrapper(for: profile, requireInstalledZalo: false)

        let launcherScriptURL = bundleURL.appendingPathComponent("Contents/MacOS/launcher")
        let infoPlistURL = bundleURL.appendingPathComponent("Contents/Info.plist")

        #expect(FileManager.default.isExecutableFile(atPath: launcherScriptURL.path))
        #expect(FileManager.default.fileExists(atPath: infoPlistURL.path))

        let scriptContents = try String(contentsOf: launcherScriptURL, encoding: .utf8)
        #expect(scriptContents.contains("--user-data-dir="))
        #expect(scriptContents.contains("--password-store=basic"))
        #expect(scriptContents.contains("--use-mock-keychain"))
        #expect(scriptContents.contains("export HOME="))
        #expect(scriptContents.contains("export CFFIXED_USER_HOME="))
        #expect(scriptContents.contains("export TMPDIR="))
        for subpath in ProfileSandbox.isolatedLibrarySubpaths {
            #expect(scriptContents.contains(subpath))
        }

        let plistData = try Data(contentsOf: infoPlistURL)
        let plist = try PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any]
        #expect(plist?["CFBundleIdentifier"] as? String == "com.dualzalo.wrapper.\(profile.id.uuidString)")
        #expect(plist?["CFBundleExecutable"] as? String == "launcher")
        #expect(plist?["CFBundleDisplayName"] as? String == "Zalo - Work & Client")
        #expect(plist?["NSMicrophoneUsageDescription"] != nil)
        #expect(plist?["NSCameraUsageDescription"] != nil)

        if FileManager.default.fileExists(atPath: "/Applications/Zalo.app/Contents/Resources/icon.icns") {
            let copiedIcon = bundleURL.appendingPathComponent("Contents/Resources/icon.icns")
            #expect(FileManager.default.fileExists(atPath: copiedIcon.path))
            #expect(plist?["CFBundleIconFile"] as? String == "icon.icns")
        }

        let verify = Process()
        verify.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        verify.arguments = ["--verify", "--deep", "--strict", bundleURL.path]
        try verify.run()
        verify.waitUntilExit()
        #expect(verify.terminationStatus == 0)
    }

    @Test("Creates isolated per-profile Keychain DB and clears caches without deleting session data")
    func clearCachesPreservesUserDataAndCreatesKeychain() throws {
        let tempRoot = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let fakeBase = tempRoot.appendingPathComponent("DualZalo", isDirectory: true)
        let launcher = ZaloProcessLauncher(baseDirectory: fakeBase)
        let profile = ZaloProfile(name: "Cache Test")
        let dirs = try launcher.prepareDirectories(for: profile, createKeychain: true)

        #expect(FileManager.default.fileExists(atPath: dirs.keychainPath.path))

        let sessionDB = dirs.isolatedUserData.appendingPathComponent("Cookies")
        let cacheDir = dirs.isolatedUserData.appendingPathComponent("Cache", isDirectory: true)
        try FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        let cachedBlob = cacheDir.appendingPathComponent("blob.dat")
        let tmpLock = dirs.isolatedTmp.appendingPathComponent("SingletonSocket")

        try Data("auth".utf8).write(to: sessionDB)
        try Data("cache".utf8).write(to: cachedBlob)
        try Data("sock".utf8).write(to: tmpLock)

        try launcher.clearCaches(for: profile)

        #expect(FileManager.default.fileExists(atPath: sessionDB.path))
        #expect(!FileManager.default.fileExists(atPath: cachedBlob.path))
        #expect(!FileManager.default.fileExists(atPath: tmpLock.path))
    }
}

@Suite("Workspace navigation")
struct WorkspaceNavigationTests {
    @MainActor
    @Test("Quick-launch opens all selected accounts, supports selection toggles, and keeps empty workspaces empty")
    func quickLaunchStates() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }

        // Verify decoding legacy JSON without `isSelected` defaults to true
        let legacyJSON = """
        [
          {
            "id": "D0A10001-0000-4000-8000-000000000001",
            "name": "Legacy One",
            "colorHex": "#0068FF",
            "iconName": "person.fill",
            "autoLaunch": false
          }
        ]
        """
        let legacyDecoder = JSONDecoder()
        let decodedLegacy = try legacyDecoder.decode([ZaloProfile].self, from: Data(legacyJSON.utf8))
        #expect(decodedLegacy.first?.isSelected == true)

        let launcher = ZaloProcessLauncher(baseDirectory: directory, zaloExecutablePath: "/bin/sh")
        let store = ProfileStore(launcher: launcher, startBackgroundMonitor: false)
        #expect(store.selectedCount == 2)
        #expect(store.allSelected)
        #expect(store.quickLaunchTitle == "Open all selected (2)")

        store.addProfile(name: "Shop", colorHex: "#F59E0B", iconName: "cart.fill")
        #expect(store.selectedCount == 3)
        #expect(store.quickLaunchTitle == "Open all selected (3)")

        store.toggleSelection(for: store.profiles[1])
        #expect(store.selectedCount == 2)
        #expect(!store.allSelected)
        #expect(store.quickLaunchTitle == "Open all selected (2)")

        store.toggleSelection(for: store.profiles[2])
        #expect(store.selectedCount == 1)
        #expect(store.quickLaunchTitle == "Open selected (1)")

        store.setAllSelected(false)
        #expect(store.selectedCount == 0)
        #expect(store.shouldShowQuickLaunch)
        #expect(!store.canQuickLaunch)
        #expect(store.quickLaunchTitle == "Select accounts to open")

        store.setAllSelected(true)
        #expect(store.selectedCount == 3)
        store.runningPIDs = [store.profiles[0].id: getpid()]
        #expect(store.shouldShowQuickLaunch)
        #expect(store.quickLaunchTitle == "Open remaining (2)")

        store.runningPIDs = [
            store.profiles[0].id: getpid(),
            store.profiles[1].id: getpid()
        ]
        #expect(store.quickLaunchTitle == "Open remaining (1)")

        store.runningPIDs = Dictionary(uniqueKeysWithValues: store.profiles.map { ($0.id, getpid()) })
        #expect(!store.shouldShowQuickLaunch)
        #expect(!store.canQuickLaunch)

        store.runningPIDs = [:]
        store.stoppingProfileIDs.insert(store.profiles[0].id)
        #expect(!store.canQuickLaunch)

        let reloadedSelection = ProfileStore(launcher: launcher, startBackgroundMonitor: false)
        reloadedSelection.toggleSelection(for: reloadedSelection.profiles[0])
        let persistedCheck = ProfileStore(launcher: launcher, startBackgroundMonitor: false)
        #expect(persistedCheck.profiles[0].isSelected == false)

        store.profiles = []
        store.saveProfiles()
        let reloaded = ProfileStore(launcher: launcher, startBackgroundMonitor: false)
        #expect(reloaded.profiles.isEmpty)
        #expect(!reloaded.shouldShowQuickLaunch)
        #expect(!reloaded.canQuickLaunch)
    }

    @Test("Formats storage labels cleanly and persists profiles via ProfileRepository")
    func repositoryRoundTripAndSharedFormatting() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }

        let repo = ProfileRepository(baseDirectory: dir)
        #expect(try repo.load() == nil)

        let sample = [ZaloProfile(name: "Personal"), ZaloProfile(name: "Work")]
        try repo.save(sample)
        let loaded = try repo.load()
        #expect(loaded?.map(\.name) == ["Personal", "Work"])

        #expect(ByteSizeFormatter.format(nil) == "Calculating…")
        #expect(ByteSizeFormatter.format(0) == "0 KB")
        #expect(!ByteSizeFormatter.format(2048).isEmpty)
        #expect(ProfileCopy.countLabel(for: 1) == "1 profile")
        #expect(ProfileCopy.countLabel(for: 3) == "3 profiles")
    }
}
