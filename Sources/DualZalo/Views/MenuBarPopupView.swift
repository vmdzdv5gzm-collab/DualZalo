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
                HStack(spacing: 5) {
                    Circle()
                        .fill(store.anyRunning ? WorkspaceStyle.live : WorkspaceStyle.muted)
                        .frame(width: 6, height: 6)
                    Text("\(store.runningCount) running")
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .animation(.snappy, value: store.runningCount)
                }
                .foregroundStyle(store.anyRunning ? WorkspaceStyle.live : WorkspaceStyle.muted)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background((store.anyRunning ? WorkspaceStyle.live : WorkspaceStyle.muted).opacity(0.12), in: Capsule())
            }

            if store.profiles.isEmpty {
                Text("Create a profile in the dashboard to get started.")
                    .font(.callout)
                    .foregroundStyle(WorkspaceStyle.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(WorkspaceStyle.line.opacity(0.6))
                    }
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
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(WorkspaceStyle.line.opacity(0.6))
                }
            }

            if store.shouldShowQuickLaunch || store.anyRunning {
                HStack(spacing: 8) {
                    if store.shouldShowQuickLaunch {
                        Button { store.launchBoth() } label: {
                            Label(store.quickLaunchTitle, systemImage: store.quickLaunchSymbol)
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(WorkspaceButtonStyle(foreground: WorkspaceStyle.accent, background: WorkspaceStyle.selection))
                        .disabled(!store.canQuickLaunch)
                        .help(store.quickLaunchHelp)
                    }

                    if store.anyRunning {
                        Button {
                            store.stopAll()
                        } label: {
                            Text("Stop All")
                                .frame(maxWidth: store.shouldShowQuickLaunch ? nil : .infinity)
                        }
                        .buttonStyle(WorkspaceButtonStyle(foreground: .red, background: Color.red.opacity(0.12)))
                        .disabled(!store.canStopAll)
                    }
                }
            }

            Divider()

            HStack {
                Button {
                    openDashboardWindow()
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

    private func openDashboardWindow() {
        NSApp.activate()
        openWindow(id: "dashboard")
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
                    Circle()
                        .fill(stopping ? Color.orange : running ? WorkspaceStyle.live : WorkspaceStyle.muted.opacity(0.6))
                        .frame(width: 6, height: 6)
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
