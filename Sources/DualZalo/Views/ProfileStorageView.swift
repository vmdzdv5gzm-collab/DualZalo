import Pow
import SwiftUI

struct ProfileStorageView: View {
    @ObservedObject var store: ProfileStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var totalBytes: Int64 {
        store.profiles.reduce(0) { sum, profile in
            sum + (store.profileSizes[profile.id] ?? 0)
        }
    }

    private var formattedTotal: String {
        if store.profiles.contains(where: { store.profileSizes[$0.id] == nil }) && totalBytes == 0 {
            return "Calculating…"
        }
        if totalBytes == 0 { return "0 KB" }
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: totalBytes)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                overviewCard

                if store.profiles.isEmpty {
                    ContentUnavailableView(
                        "No Profile Data",
                        systemImage: "internaldrive",
                        description: Text("Create a profile to inspect its isolated storage.")
                    )
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 32)
                    .glassCard()
                } else {
                    VStack(spacing: 0) {
                        ForEach(store.profiles) { profile in
                            storageRow(profile)
                            if profile.id != store.profiles.last?.id {
                                Divider().padding(.horizontal, 16)
                            }
                        }
                    }
                    .glassCard()
                }
            }
            .frame(maxWidth: 1150)
            .padding(28)
            .frame(maxWidth: .infinity)
        }
        .background(WorkspaceStyle.canvas)
    }

    private var overviewCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Profile Storage")
                        .font(.title2.weight(.bold))
                        .accessibilityAddTraits(.isHeader)
                    Text("\(formattedTotal) across \(store.profiles.count == 1 ? "1 profile" : "\(store.profiles.count) profiles")")
                        .font(.callout.weight(.medium))
                        .foregroundStyle(WorkspaceStyle.muted)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .animation(.snappy, value: totalBytes)
                }

                Spacer()

                Button {
                    store.refreshAllDiskUsage()
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .buttonStyle(WorkspaceButtonStyle())
                .disabled(store.profiles.isEmpty)
            }

            if totalBytes > 0 && !store.profiles.isEmpty {
                GeometryReader { proxy in
                    HStack(spacing: 2) {
                        ForEach(store.profiles) { profile in
                            let bytes = max(0, store.profileSizes[profile.id] ?? 0)
                            if bytes > 0 {
                                let fraction = CGFloat(bytes) / CGFloat(totalBytes)
                                Rectangle()
                                    .fill(profile.badgeColor.gradient)
                                    .frame(width: max(6, (proxy.size.width - CGFloat(max(0, store.profiles.count - 1) * 2)) * fraction))
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(WorkspaceStyle.subtle)
                    .clipShape(Capsule())
                }
                .frame(height: 12)
                .animation(.spring(response: 0.4, dampingFraction: 0.85), value: totalBytes)

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 12)], alignment: .leading, spacing: 6) {
                    ForEach(store.profiles) { profile in
                        HStack(spacing: 6) {
                            Circle()
                                .fill(profile.badgeColor)
                                .frame(width: 8, height: 8)
                            Text(profile.name)
                                .font(.caption.weight(.medium))
                                .lineLimit(1)
                            Text(store.formattedSize(for: profile))
                                .font(.caption)
                                .foregroundStyle(WorkspaceStyle.muted)
                                .monospacedDigit()
                        }
                    }
                }
            }

            Text("Shared Downloads, Desktop, and Documents folders are excluded.")
                .font(.caption)
                .foregroundStyle(WorkspaceStyle.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .glassCard()
    }

    private func storageRow(_ profile: ZaloProfile) -> some View {
        let running = store.isRunning(profile)
        let stopping = store.stoppingProfileIDs.contains(profile.id)

        return HStack(spacing: 12) {
            ProfileBadge(symbol: profile.iconName, color: profile.badgeColor, size: 36)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(profile.name)
                        .font(.headline)
                        .lineLimit(1)
                        .help(profile.name)
                    if running || stopping {
                        StatusPill(running: running, stopping: stopping)
                    }
                }

                Text(store.formattedSize(for: profile))
                    .font(.callout)
                    .foregroundStyle(WorkspaceStyle.muted)
                    .monospacedDigit()
                    .changeEffect(.shine(duration: 0.7), value: store.profileSizes[profile.id] ?? 0, isEnabled: !reduceMotion)
            }

            Spacer()

            Button {
                store.openProfileFolder(for: profile)
            } label: {
                Label("Show Folder", systemImage: "folder")
            }
            .buttonStyle(WorkspaceButtonStyle())

            Button {
                store.clearCaches(for: profile)
            } label: {
                Label("Clear Caches", systemImage: "trash.slash")
            }
            .buttonStyle(WorkspaceButtonStyle())
            .disabled(running || stopping)
            .help(running ? "Stop this profile to clear its caches" : "Clear temporary files for this profile")
        }
        .padding(16)
    }
}
