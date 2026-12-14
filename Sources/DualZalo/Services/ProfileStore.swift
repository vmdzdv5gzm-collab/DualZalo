import AppKit
import Foundation
import SwiftUI

struct StatusBanner: Identifiable, Equatable {
    enum Kind: Equatable {
        case info
        case success
        case error
    }

    let id = UUID()
    let kind: Kind
    let message: String
    var revealURL: URL?
}

@MainActor
final class ProfileStore: ObservableObject {
    @Published var profiles: [ZaloProfile] = []
    @Published var runningPIDs: [UUID: pid_t] = [:]
    @Published var stoppingProfileIDs: Set<UUID> = []
    @Published var profileSizes: [UUID: Int64] = [:]
    @Published var statusBanner: StatusBanner?
    @Published var isZaloInstalled: Bool = false

    let launcher: ZaloProcessLauncher
    let dockWrapperCreator: DockWrapperCreator
    private let repository: ProfileRepository
    private var monitorTask: Task<Void, Never>?

    init(
        launcher: ZaloProcessLauncher = ZaloProcessLauncher(),
        dockWrapperCreator: DockWrapperCreator? = nil,
        fileManager: FileManager = .default,
        startBackgroundMonitor: Bool = true
    ) {
        self.launcher = launcher
        self.dockWrapperCreator = dockWrapperCreator ?? DockWrapperCreator(launcher: launcher)
        self.repository = ProfileRepository(baseDirectory: launcher.baseDirectory, fileManager: fileManager)
        self.isZaloInstalled = launcher.isZaloInstalled()

        loadOrInitializeProfiles()
        refreshAllDiskUsage()

        if startBackgroundMonitor {
            Task { [weak self] in
                await self?.reconcileProcesses()
            }
            startMonitoring()
        }
    }

    deinit {
        monitorTask?.cancel()
    }

    // MARK: - Persistence

    func loadOrInitializeProfiles() {
        do {
            if let decoded = try repository.load() {
                self.profiles = decoded
                return
            }
        } catch {
            statusBanner = StatusBanner(kind: .error, message: "Could not read saved profiles: \(error.localizedDescription)")
        }

        self.profiles = ZaloProfile.defaultProfiles()
        saveProfiles()
    }

    func saveProfiles() {
        do {
            try repository.save(profiles)
        } catch {
            statusBanner = StatusBanner(kind: .error, message: "Failed to save profiles: \(error.localizedDescription)")
        }
    }

    // MARK: - Profile CRUD

    func addProfile(name: String, colorHex: String, iconName: String, autoLaunch: Bool = false) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let newProfile = ZaloProfile(
            name: trimmed,
            colorHex: colorHex,
            iconName: iconName,
            autoLaunch: autoLaunch
        )
        profiles.append(newProfile)
        saveProfiles()
        refreshDiskUsage(for: newProfile)
        statusBanner = StatusBanner(kind: .success, message: "Created profile \"\(trimmed)\".")
    }

    func updateProfile(_ updated: ZaloProfile) {
        guard let index = profiles.firstIndex(where: { $0.id == updated.id }) else { return }
        profiles[index] = updated
        saveProfiles()
    }

    func deleteProfile(_ profile: ZaloProfile, removeData: Bool) {
        Task {
            if let pid = runningPIDs[profile.id] {
                _ = await launcher.gracefulStop(pid: pid, timeoutSeconds: 5.0)
                runningPIDs.removeValue(forKey: profile.id)
            }

            if removeData {
                try? launcher.removeProfileData(for: profile)
            }

            profiles.removeAll { $0.id == profile.id }
            profileSizes.removeValue(forKey: profile.id)
            saveProfiles()
            statusBanner = StatusBanner(kind: .info, message: "Deleted profile \"\(profile.name)\".")
        }
    }

    // MARK: - Process Lifecycle

    func isRunning(_ profile: ZaloProfile) -> Bool {
        guard let pid = runningPIDs[profile.id] else { return false }
        return launcher.isProcessAlive(pid)
    }

    var anyRunning: Bool { !runningPIDs.isEmpty }
    var runningCount: Int { runningPIDs.count }

    var selectedProfiles: [ZaloProfile] { profiles.filter(\.isSelected) }
    var selectedCount: Int { selectedProfiles.count }
    var allSelected: Bool { !profiles.isEmpty && selectedCount == profiles.count }

    func toggleSelection(for profile: ZaloProfile) {
        guard let index = profiles.firstIndex(where: { $0.id == profile.id }) else { return }
        profiles[index].isSelected.toggle()
        saveProfiles()
    }

    func setAllSelected(_ selected: Bool) {
        var changed = false
        for index in profiles.indices where profiles[index].isSelected != selected {
            profiles[index].isSelected = selected
            changed = true
        }
        if changed {
            saveProfiles()
        }
    }

    private var quickLaunchTargets: [ZaloProfile] { selectedProfiles }

    private var unlaunchedQuickTargets: [ZaloProfile] {
        quickLaunchTargets.filter { !isRunning($0) }
    }

    private var quickTargetsRunning: Bool {
        !quickLaunchTargets.isEmpty && unlaunchedQuickTargets.isEmpty
    }

    var shouldShowQuickLaunch: Bool {
        !profiles.isEmpty && !quickTargetsRunning
    }

    var quickLaunchTitle: String {
        if quickLaunchTargets.isEmpty { return "Select accounts to open" }
        if quickLaunchTargets.contains(where: isRunning) {
            let remaining = unlaunchedQuickTargets.count
            return remaining == 1 ? "Open remaining (1)" : "Open remaining (\(remaining))"
        }
        if quickLaunchTargets.count == 1 { return "Open selected (1)" }
        return "Open all selected (\(quickLaunchTargets.count))"
    }

    var quickLaunchSymbol: String { "play.fill" }

    var quickLaunchHelp: String {
        if profiles.isEmpty { return "Create a profile to launch Zalo" }
        if quickLaunchTargets.isEmpty { return "Select one or more profiles below to open them together" }
        return "Open " + unlaunchedQuickTargets.map(\.name).joined(separator: ", ")
    }

    var canQuickLaunch: Bool {
        isZaloInstalled && !quickLaunchTargets.isEmpty && !quickTargetsRunning &&
            !quickLaunchTargets.contains { stoppingProfileIDs.contains($0.id) }
    }

    var canStopAll: Bool {
        runningPIDs.keys.contains { !stoppingProfileIDs.contains($0) }
    }

    func launch(_ profile: ZaloProfile) {
        isZaloInstalled = launcher.isZaloInstalled()

        if let existingPID = runningPIDs[profile.id], launcher.isProcessAlive(existingPID) {
            _ = launcher.focusWindow(pid: existingPID)
            return
        }

        do {
            let pid = try startProcess(for: profile)
            statusBanner = StatusBanner(kind: .success, message: "Launched \(profile.name) (PID \(String(pid))).")
        } catch {
            statusBanner = StatusBanner(kind: .error, message: error.localizedDescription)
        }
    }

    func launchSelected() {
        isZaloInstalled = launcher.isZaloInstalled()
        let targets = unlaunchedQuickTargets
        guard !targets.isEmpty,
              !quickLaunchTargets.contains(where: { stoppingProfileIDs.contains($0.id) }) else {
            return
        }

        var launchedNames: [String] = []
        for profile in targets {
            do {
                _ = try startProcess(for: profile)
                launchedNames.append(profile.name)
            } catch {
                statusBanner = StatusBanner(kind: .error, message: error.localizedDescription)
                return
            }
        }

        if !launchedNames.isEmpty {
            statusBanner = StatusBanner(kind: .success, message: "Launched \(launchedNames.joined(separator: ", ")).")
        }
    }

    func launchBoth() {
        launchSelected()
    }

    func focus(_ profile: ZaloProfile) {
        guard let pid = runningPIDs[profile.id], launcher.isProcessAlive(pid) else {
            runningPIDs.removeValue(forKey: profile.id)
            statusBanner = StatusBanner(kind: .info, message: "\(profile.name) is not currently running.")
            return
        }
        if !launcher.focusWindow(pid: pid) {
            statusBanner = StatusBanner(kind: .info, message: "Could not focus \(profile.name) (PID \(String(pid))).")
        }
    }

    func stop(_ profile: ZaloProfile) {
        guard let pid = runningPIDs[profile.id], stoppingProfileIDs.insert(profile.id).inserted else { return }

        Task { [weak self] in
            guard let self else { return }
            let exited = await self.launcher.gracefulStop(pid: pid, timeoutSeconds: 5.0)
            self.stoppingProfileIDs.remove(profile.id)

            if exited || !self.launcher.isProcessAlive(pid) {
                self.runningPIDs.removeValue(forKey: profile.id)
                self.refreshDiskUsage(for: profile)
                self.statusBanner = StatusBanner(kind: .info, message: "Gracefully stopped \(profile.name).")
            } else {
                self.statusBanner = StatusBanner(
                    kind: .error,
                    message: "\(profile.name) (PID \(String(pid))) is still shutting down or waiting on a prompt. Quit it from its menu if needed to protect SQLite data."
                )
            }
        }
    }

    func stopAll() {
        for profile in profiles where runningPIDs[profile.id] != nil {
            stop(profile)
        }
    }

    // MARK: - Dock Wrapper & Storage Inspector

    func createDockApp(for profile: ZaloProfile) {
        do {
            let bundleURL = try dockWrapperCreator.createWrapper(for: profile)
            statusBanner = StatusBanner(
                kind: .success,
                message: "Created Dock app at \(bundleURL.path)",
                revealURL: bundleURL
            )
        } catch {
            statusBanner = StatusBanner(kind: .error, message: error.localizedDescription)
        }
    }

    func openProfileFolder(for profile: ZaloProfile) {
        do {
            let dirs = try launcher.prepareDirectories(for: profile, createKeychain: false)
            NSWorkspace.shared.open(dirs.profileRoot)
        } catch {
            statusBanner = StatusBanner(kind: .error, message: error.localizedDescription)
        }
    }

    func clearCaches(for profile: ZaloProfile) {
        guard !isRunning(profile) else {
            statusBanner = StatusBanner(kind: .error, message: "Stop \(profile.name) before clearing its caches.")
            return
        }

        do {
            try launcher.clearCaches(for: profile)
            refreshDiskUsage(for: profile)
            statusBanner = StatusBanner(kind: .success, message: "Cleared caches for \(profile.name).")
        } catch {
            statusBanner = StatusBanner(kind: .error, message: "Failed to clear caches: \(error.localizedDescription)")
        }
    }

    func refreshDiskUsage(for profile: ZaloProfile) {
        let launcher = self.launcher
        Task.detached(priority: .utility) { [weak self] in
            let bytes = launcher.calculateStorageSize(for: profile)
            await MainActor.run { [weak self] in
                self?.profileSizes[profile.id] = bytes
            }
        }
    }

    func refreshAllDiskUsage() {
        for profile in profiles {
            refreshDiskUsage(for: profile)
        }
    }

    func formattedSize(for profile: ZaloProfile) -> String {
        ByteSizeFormatter.format(profileSizes[profile.id])
    }

    // MARK: - Private Helpers

    private func startProcess(for profile: ZaloProfile) throws -> pid_t {
        let pid = try launcher.launch(profile: profile) { [weak self] exitedPID, _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.runningPIDs[profile.id] == exitedPID {
                    self.runningPIDs.removeValue(forKey: profile.id)
                }
                self.refreshDiskUsage(for: profile)
            }
        }

        runningPIDs[profile.id] = pid
        if let index = profiles.firstIndex(where: { $0.id == profile.id }) {
            profiles[index].lastLaunched = Date()
            saveProfiles()
        }
        refreshDiskUsage(for: profile)
        return pid
    }

    private func startMonitoring() {
        monitorTask?.cancel()
        monitorTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                if Task.isCancelled { break }
                await self?.reconcileProcesses()
            }
        }
    }

    func reconcileProcesses() async {
        let installed = launcher.isZaloInstalled()
        if installed != isZaloInstalled { isZaloInstalled = installed }

        let currentProfiles = profiles
        let launcher = self.launcher
        let discovered = await Task.detached(priority: .utility) {
            launcher.discoverRunningProfilePIDs(for: currentProfiles)
        }.value

        var updatedPIDs = runningPIDs
        for (id, pid) in updatedPIDs where !launcher.isProcessAlive(pid) {
            updatedPIDs.removeValue(forKey: id)
        }
        for (id, pid) in discovered {
            updatedPIDs[id] = pid
        }

        if updatedPIDs != runningPIDs {
            runningPIDs = updatedPIDs
        }
    }
}
