import AppKit
import SwiftUI

struct MenuBarPopupView: View {
    @ObservedObject var store: ProfileStore
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                ProfileBadge(symbol: "bubble.left.and.bubble.right.fill", color: Color(hex: "325CE4"), size: 32)
                Text("DualZalo")
                    .font(.headline)
                Spacer()
                RunningCountBadge(count: store.runningCount, anyRunning: store.anyRunning)
            }

            if store.profiles.isEmpty {
                Text("Create a profile in the dashboard to get started.")
                    .font(.callout)
                    .foregroundStyle(WorkspaceStyle.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .insetSurfaceCard()
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(store.profiles) { profile in
                            MenuBarProfileRow(profile: profile, store: store)
                            if profile.id != store.profiles.last?.id {
                                Divider().padding(.horizontal, 10)
                            }
                        }
                    }
                }
                .frame(height: min(CGFloat(store.profiles.count) * 50, 250))
                .insetSurfaceCard()
            }

            QuickLaunchControls(store: store, presentation: .menuBar)

            Divider()

            HStack {
                Button {
                    NSApp.activate()
                    openWindow(id: "dashboard")
                } label: {
                    Label("Open Dashboard", systemImage: "macwindow")
                }
                Spacer()
                Button("Quit DualZalo") { NSApp.terminate(nil) }
                    .foregroundStyle(.secondary)
            }
            .font(.callout)
            .buttonStyle(.borderless)
        }
        .padding(14)
        .frame(width: 328)
        .foregroundStyle(WorkspaceStyle.ink)
        .tint(WorkspaceStyle.accent)
    }
}

private struct MenuBarProfileRow: View {
    let profile: ZaloProfile
    @ObservedObject var store: ProfileStore
    @State private var hovering = false

    private var running: Bool { store.isRunning(profile) }
    private var stopping: Bool { store.stoppingProfileIDs.contains(profile.id) }

    var body: some View {
        HStack(spacing: 10) {
            ProfileBadge(symbol: profile.iconName, color: profile.badgeColor, size: 28)

            VStack(alignment: .leading, spacing: 2) {
                Text(profile.name)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .help(profile.name)

                HStack(spacing: 5) {
                    StatusDot(
                        color: stopping ? Color.orange : running ? WorkspaceStyle.live : WorkspaceStyle.muted.opacity(0.6),
                        size: 6
                    )
                    Text(stopping ? "Stopping…" : running ? "Running" : "Stopped")
                        .font(.caption)
                        .foregroundStyle(running && !stopping ? WorkspaceStyle.live : WorkspaceStyle.muted)
                }
            }

            Spacer(minLength: 4)

            HStack(spacing: 6) {
                Button {
                    if running { store.focus(profile) } else { store.launch(profile) }
                } label: {
                    Image(systemName: running ? "macwindow" : "play.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .frame(width: 26, height: 24)
                        .foregroundStyle(running ? profile.badgeColor : WorkspaceStyle.ink)
                        .background(running ? profile.badgeColor.opacity(0.14) : WorkspaceStyle.subtle, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(stopping || (!running && !store.isZaloInstalled))
                .help(running ? "Show \(profile.name)" : "Launch \(profile.name)")
                .accessibilityLabel(running ? "Show \(profile.name)" : "Launch \(profile.name)")

                if running {
                    Button {
                        store.stop(profile)
                    } label: {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 10, weight: .semibold))
                            .frame(width: 26, height: 24)
                            .foregroundStyle(.red)
                            .background(Color.red.opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(stopping)
                    .help("Stop \(profile.name)")
                    .accessibilityLabel("Stop \(profile.name)")
                }
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 50)
        .background(hovering ? WorkspaceStyle.subtle.opacity(0.6) : .clear)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }
}
