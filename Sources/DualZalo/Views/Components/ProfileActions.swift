import Pow
import SwiftUI

/// Single source of truth for profile menu actions shared by ProfileCardView and sidebar context menus.
struct ProfileContextMenuItems: View {
    let profile: ZaloProfile
    @ObservedObject var store: ProfileStore
    var showPrimaryRunActions: Bool = false
    let onEdit: (ZaloProfile) -> Void
    var onDelete: (() -> Void)? = nil

    private var running: Bool { store.isRunning(profile) }
    private var stopping: Bool { store.stoppingProfileIDs.contains(profile.id) }
    private var hasDockApp: Bool { store.dockWrapperCreator.wrapperExists(for: profile) }

    var body: some View {
        if showPrimaryRunActions {
            Button(running ? "Show Window" : "Launch") {
                running ? store.focus(profile) : store.launch(profile)
            }
            .disabled(stopping || (!running && !store.isZaloInstalled))

            if running {
                Button("Stop") { store.stop(profile) }
                    .disabled(stopping)
            }
            Divider()
        }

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

        if let onDelete {
            Button(role: .destructive, action: onDelete) {
                Label("Delete Profile…", systemImage: "trash")
            }
        }
    }
}

/// Reusable quick-launch + Stop All controls rendered across the Hero banner, Toolbar, and Menu Bar.
struct QuickLaunchControls: View {
    enum Presentation {
        case hero
        case toolbar
        case menuBar
    }

    @ObservedObject var store: ProfileStore
    let presentation: Presentation

    var body: some View {
        switch presentation {
        case .toolbar:
            if store.anyRunning {
                Button { store.stopAll() } label: { Label("Stop All", systemImage: "stop.circle") }
                    .disabled(!store.canStopAll)
                    .help("Gracefully quit every running Zalo profile")
            }
            if store.shouldShowQuickLaunch {
                Button { store.launchSelected() } label: { Label(store.quickLaunchTitle, systemImage: store.quickLaunchSymbol) }
                    .disabled(!store.canQuickLaunch)
                    .help(store.quickLaunchHelp)
            }

        case .hero:
            HStack(spacing: 8) {
                if store.shouldShowQuickLaunch {
                    Button { store.launchSelected() } label: {
                        Label(store.quickLaunchTitle, systemImage: store.quickLaunchSymbol)
                    }
                    .buttonStyle(WorkspaceButtonStyle(foreground: Color(hex: "0A2A8F"), background: .white))
                    .disabled(!store.canQuickLaunch)
                    .help(store.quickLaunchHelp)
                    .transition(.movingParts.blur.combined(with: .opacity))
                }
                if store.anyRunning {
                    Button { store.stopAll() } label: { Label("Stop All", systemImage: "stop.fill") }
                        .buttonStyle(WorkspaceButtonStyle(foreground: .white, background: .white.opacity(0.2)))
                        .disabled(!store.canStopAll)
                        .transition(.movingParts.blur.combined(with: .opacity))
                }
            }
            .animation(.spring(response: 0.35, dampingFraction: 0.8), value: store.anyRunning)
            .animation(.spring(response: 0.35, dampingFraction: 0.8), value: store.shouldShowQuickLaunch)

        case .menuBar:
            if store.shouldShowQuickLaunch || store.anyRunning {
                HStack(spacing: 8) {
                    if store.shouldShowQuickLaunch {
                        Button { store.launchSelected() } label: {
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
        }
    }
}
