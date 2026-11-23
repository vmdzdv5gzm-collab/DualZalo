import Pow
import SwiftUI

struct ProfileCardView: View {
    let profile: ZaloProfile
    @ObservedObject var store: ProfileStore
    var highlighted: Bool = false
    let onEdit: (ZaloProfile) -> Void

    @State private var showingDeleteConfirm = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var running: Bool { store.isRunning(profile) }
    private var stopping: Bool { store.stoppingProfileIDs.contains(profile.id) }
    private var hasDockApp: Bool { store.dockWrapperCreator.wrapperExists(for: profile) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                ProfileBadge(symbol: profile.iconName, color: profile.badgeColor, size: 46)
                    .changeEffect(.jump(height: 5), value: running, isEnabled: running && !reduceMotion)
                    .changeEffect(.shine(duration: 0.75), value: running, isEnabled: running && !reduceMotion)
                Spacer()
                StatusPill(running: running, stopping: stopping)
            }

            HStack(spacing: 8) {
                Text(profile.name)
                    .font(.title3.weight(.semibold))
                    .lineLimit(1)
                    .help(profile.name)

                if hasDockApp {
                    Label("Dock", systemImage: "app.badge.checkmark")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(WorkspaceStyle.muted)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(WorkspaceStyle.subtle, in: Capsule())
                        .help("Standalone shortcut exists in ~/Applications")
                }
            }
            .padding(.top, 14)

            HStack(spacing: 6) {
                if running, let pid = store.runningPIDs[profile.id] {
                    Label("PID \(String(pid))", systemImage: "waveform.path.ecg")
                } else if let last = profile.lastLaunched {
                    Label("Last opened \(last.formatted(.relative(presentation: .named)))", systemImage: "clock")
                } else {
                    Label("Ready to launch", systemImage: "sparkles")
                }
                Spacer(minLength: 4)
                Label(store.formattedSize(for: profile), systemImage: "internaldrive")
                    .fixedSize()
                    .help("Local profile storage")
            }
            .font(.callout)
            .foregroundStyle(WorkspaceStyle.muted)
            .monospacedDigit()
            .lineLimit(1)
            .padding(.top, 5)

            Divider()
                .padding(.vertical, 14)

            HStack(spacing: 8) {
                Button {
                    if running { store.focus(profile) } else { store.launch(profile) }
                } label: {
                    Label(running ? "Show Window" : "Launch Zalo", systemImage: running ? "macwindow" : "play.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(
                    WorkspaceButtonStyle(
                        foreground: running ? profile.badgeColor : .white,
                        background: running ? profile.badgeColor.opacity(0.14) : profile.badgeColor
                    )
                )
                .disabled(stopping || (!running && !store.isZaloInstalled))

                if running {
                    Button {
                        store.stop(profile)
                    } label: {
                        Image(systemName: "stop.fill")
                    }
                    .buttonStyle(WorkspaceButtonStyle(foreground: .red, background: Color.red.opacity(0.12)))
                    .disabled(stopping)
                    .help("Stop \(profile.name)")
                    .accessibilityLabel("Stop \(profile.name)")
                }

                Menu {
                    cardMenuItems
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(WorkspaceStyle.ink)
                        .frame(width: 34, height: 30)
                        .background(WorkspaceStyle.subtle, in: Capsule())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .frame(width: 34, height: 30)
                .help("More actions for \(profile.name)")
                .accessibilityLabel("More actions for \(profile.name)")
            }
        }
        .padding(18)
        .glassCard(highlighted: highlighted || running, tint: profile.badgeColor)
        .contextMenu { cardMenuItems }
        .alert("Delete \(profile.name)?", isPresented: $showingDeleteConfirm) {
            Button("Remove profile, keep folder", role: .destructive) {
                store.deleteProfile(profile, removeData: false)
            }
            Button("Delete profile and data", role: .destructive) {
                store.deleteProfile(profile, removeData: true)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The profile folder contains your local Zalo sign-in and chat data. You can keep the folder on this Mac or permanently delete it.")
        }
    }

    @ViewBuilder
    private var cardMenuItems: some View {
        Button { onEdit(profile) } label: {
            Label("Edit Profile…", systemImage: "pencil")
        }
        Button { store.openProfileFolder(for: profile) } label: {
            Label("Show Profile Folder", systemImage: "folder")
        }
        Button { store.createDockApp(for: profile) } label: {
            Label(hasDockApp ? "Rebuild Dock App" : "Create Dock App", systemImage: "app.badge")
        }
        .disabled(!store.isZaloInstalled)

        Divider()

        Button { store.clearCaches(for: profile) } label: {
            Label("Clear Caches", systemImage: "trash.slash")
        }
        .disabled(running || stopping)

        Button(role: .destructive) { showingDeleteConfirm = true } label: {
            Label("Delete Profile…", systemImage: "trash")
        }
    }
}
