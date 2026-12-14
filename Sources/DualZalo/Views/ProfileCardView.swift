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
                HStack(spacing: 8) {
                    StatusPill(running: running, stopping: stopping)
                    Button {
                        store.toggleSelection(for: profile)
                    } label: {
                        Image(systemName: profile.isSelected ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 19, weight: .medium))
                            .foregroundStyle(profile.isSelected ? profile.badgeColor : WorkspaceStyle.muted.opacity(0.45))
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help(profile.isSelected ? "Included in batch open — click to deselect" : "Excluded from batch open — click to select")
                    .accessibilityLabel(profile.isSelected ? "Deselect \(profile.name)" : "Select \(profile.name)")
                }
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
                    ProfileContextMenuItems(profile: profile, store: store, onEdit: onEdit) {
                        showingDeleteConfirm = true
                    }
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
        .contextMenu {
            ProfileContextMenuItems(profile: profile, store: store, onEdit: onEdit) {
                showingDeleteConfirm = true
            }
        }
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
}
