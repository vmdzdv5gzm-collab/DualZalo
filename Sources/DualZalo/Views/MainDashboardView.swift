import AppKit
import Pow
import SwiftUI

private enum WorkspacePage: String, CaseIterable, Hashable {
    case desktop = "Desktop"
    case storage = "Storage"

    var symbol: String {
        switch self {
        case .desktop: "square.grid.2x2"
        case .storage: "internaldrive"
        }
    }
}

struct MainDashboardView: View {
    @ObservedObject var store: ProfileStore
    @State private var page: WorkspacePage? = .desktop
    @State private var editor: ProfileEditorMode?
    @State private var columnVisibility = NavigationSplitViewVisibility.all
    @State private var highlightedProfile: UUID?
    @State private var errorShakeCount = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var current: WorkspacePage { page ?? .desktop }

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            sidebar
                .navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 260)
        } detail: {
            detail
                .navigationTitle(current.rawValue)
                .navigationSubtitle("\(ProfileCopy.countLabel(for: store.profiles.count)) · \(store.runningCount) running")
                .toolbar { toolbarContent }
        }
        .tint(WorkspaceStyle.accent)
        .frame(minWidth: 760, minHeight: 520)
        .overlay(alignment: .top) {
            StatusToastBanner(banner: $store.statusBanner, errorShakeCount: errorShakeCount)
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.82), value: store.statusBanner)
        .onChange(of: store.statusBanner?.id) { _, _ in
            if store.statusBanner?.kind == .error {
                errorShakeCount += 1
            }
        }
        .sheet(item: $editor) { mode in
            ProfileEditorSheet(mode: mode) { name, color, symbol in
                switch mode {
                case .create:
                    store.addProfile(name: name, colorHex: color, iconName: symbol)
                case .edit(let original):
                    if var profile = store.profiles.first(where: { $0.id == original.id }) {
                        profile.name = name
                        profile.colorHex = color
                        profile.iconName = symbol
                        store.updateProfile(profile)
                    }
                }
            }
        }
    }

    // MARK: Sidebar

    private var sidebar: some View {
        List(selection: $page) {
            Section("Workspace") {
                ForEach(WorkspacePage.allCases, id: \.self) { item in
                    Label(item.rawValue, systemImage: item.symbol).tag(item)
                }
            }

            if !store.profiles.isEmpty {
                Section("Profiles") {
                    ForEach(store.profiles) { profile in
                        sidebarProfileRow(profile)
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) { zaloStatus }
    }

    private func sidebarProfileRow(_ profile: ZaloProfile) -> some View {
        let running = store.isRunning(profile)
        return Button {
            page = .desktop
            highlightedProfile = profile.id
            if running { store.focus(profile) }
        } label: {
            HStack(spacing: 8) {
                ProfileBadge(symbol: profile.iconName, color: profile.badgeColor, size: 20)
                Text(profile.name).lineLimit(1)
                Spacer(minLength: 4)
                StatusDot(
                    color: running ? WorkspaceStyle.live : WorkspaceStyle.muted.opacity(0.5),
                    size: 7,
                    outlinedWhenInactive: true,
                    isActive: running
                )
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(running ? "\(profile.name) is running — click to show its window" : profile.name)
        .contextMenu {
            ProfileContextMenuItems(profile: profile, store: store, showPrimaryRunActions: true) {
                editor = .edit($0)
            }
        }
    }

    private var zaloStatus: some View {
        HStack(spacing: 9) {
            Image(systemName: "desktopcomputer")
                .font(.system(size: 15))
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text("Zalo PC").font(.subheadline.weight(.semibold))
                HStack(spacing: 5) {
                    StatusDot(color: store.isZaloInstalled ? WorkspaceStyle.live : .orange, size: 6)
                    Text(store.isZaloInstalled ? "Installed" : "Not installed")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(store.isZaloInstalled ? "Zalo PC installed" : "Zalo PC missing")
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            QuickLaunchControls(store: store, presentation: .toolbar)
            Button { editor = .create } label: { Label("New Profile", systemImage: "plus") }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .help("Create a new isolated Zalo profile")
        }
    }

    // MARK: Detail

    @ViewBuilder
    private var detail: some View {
        switch current {
        case .desktop:
            desktopPage
        case .storage:
            ProfileStorageView(store: store)
        }
    }

    private var desktopPage: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    WorkspaceHeroView(store: store)

                    if !store.isZaloInstalled {
                        HStack {
                            Label("Install Zalo in Applications to launch desktop profiles.", systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                            Spacer()
                            Button("Download Zalo") {
                                NSWorkspace.shared.open(URL(string: "https://zalo.me/pc")!)
                            }
                        }
                        .font(.callout)
                        .padding(14)
                        .glassCard(radius: 12)
                    }

                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 10) {
                            Text("Your Profiles")
                                .font(.title2.weight(.bold))
                                .accessibilityAddTraits(.isHeader)
                            if !store.profiles.isEmpty {
                                Text("\(store.selectedCount) of \(store.profiles.count) selected")
                                    .font(.subheadline)
                                    .foregroundStyle(WorkspaceStyle.muted)
                                    .monospacedDigit()
                            }
                            Spacer()
                            if store.profiles.count > 1 {
                                Button {
                                    store.setAllSelected(!store.allSelected)
                                } label: {
                                    Text(store.allSelected ? "Deselect All" : "Select All")
                                }
                                .buttonStyle(WorkspaceButtonStyle(foreground: WorkspaceStyle.ink, background: WorkspaceStyle.subtle))
                            }
                            Button { editor = .create } label: {
                                Label("New Profile", systemImage: "plus")
                            }
                            .buttonStyle(WorkspaceButtonStyle(foreground: WorkspaceStyle.accent, background: WorkspaceStyle.selection))
                        }

                        if store.profiles.isEmpty {
                            ContentUnavailableView {
                                Label("No Profiles Yet", systemImage: "person.crop.square")
                            } description: {
                                Text("Create a profile to sign in to Zalo PC.")
                            } actions: {
                                Button("New Profile") { editor = .create }.buttonStyle(.borderedProminent)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 30)
                            .glassCard()
                        } else {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 290), spacing: 16)], spacing: 16) {
                                ForEach(store.profiles) { profile in
                                    ProfileCardView(
                                        profile: profile,
                                        store: store,
                                        highlighted: highlightedProfile == profile.id
                                    ) {
                                        editor = .edit($0)
                                    }
                                    .id(profile.id)
                                    .transition(reduceMotion ? .opacity : .movingParts.pop(profile.badgeColor))
                                }
                            }
                            .animation(.spring(response: 0.45, dampingFraction: 0.8), value: store.profiles.map(\.id))
                        }
                    }
                }
                .frame(maxWidth: 1150)
                .padding(28)
                .frame(maxWidth: .infinity)
            }
            .background(WorkspaceStyle.canvas)
            .onChange(of: highlightedProfile) { _, id in
                guard let id else { return }
                withAnimation { proxy.scrollTo(id, anchor: .center) }
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
                    if highlightedProfile == id { highlightedProfile = nil }
                }
            }
        }
    }
}
