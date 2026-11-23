import AppKit
import Pow
import SwiftUI

private enum WorkspacePage: String, CaseIterable, Hashable {
    case desktop = "Desktop"
    case web = "Split View"
    case storage = "Storage"

    var symbol: String {
        switch self {
        case .desktop: "square.grid.2x2"
        case .web: "rectangle.split.2x1"
        case .storage: "internaldrive"
        }
    }
}

struct MainDashboardView: View {
    @ObservedObject var store: ProfileStore
    @ObservedObject var webStore: DualWebSessionStore
    @State private var page: WorkspacePage? = .desktop
    @State private var editor: ProfileEditorMode?
    @State private var webSelection = WebPaneSelection()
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
                .navigationSubtitle(subtitle)
                .toolbar { toolbarContent }
        }
        .tint(WorkspaceStyle.accent)
        .frame(minWidth: 760, minHeight: 520)
        .overlay(alignment: .top) {
            toast
                .changeEffect(.shake(rate: .fast), value: errorShakeCount, isEnabled: !reduceMotion)
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.82), value: store.statusBanner)
        .onChange(of: store.statusBanner?.id) { _, _ in
            if store.statusBanner?.kind == .error {
                errorShakeCount += 1
            }
        }
        .onChange(of: current) { _, newPage in
            // Give the two web panes the full window, like Safari's split layout.
            withAnimation { columnVisibility = newPage == .web ? .detailOnly : .all }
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

    private var subtitle: String {
        let profiles = store.profiles.count == 1 ? "1 profile" : "\(store.profiles.count) profiles"
        return "\(profiles) · \(store.runningCount) running"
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
                Circle()
                    .fill(running ? WorkspaceStyle.live : Color.clear)
                    .frame(width: 7, height: 7)
                    .overlay { if !running { Circle().strokeBorder(WorkspaceStyle.muted.opacity(0.5)) } }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(running ? "\(profile.name) is running — click to show its window" : profile.name)
        .contextMenu {
            Button(running ? "Show Window" : "Launch") { running ? store.focus(profile) : store.launch(profile) }
                .disabled(!running && !store.isZaloInstalled)
            if running { Button("Stop") { store.stop(profile) } }
            Divider()
            Button("Edit Profile…") { editor = .edit(profile) }
            Button("Show Profile Folder") { store.openProfileFolder(for: profile) }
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
                    Circle().fill(store.isZaloInstalled ? WorkspaceStyle.live : .orange).frame(width: 6, height: 6)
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
            if store.anyRunning {
                Button { store.stopAll() } label: { Label("Stop All", systemImage: "stop.circle") }
                    .disabled(!store.canStopAll)
                    .help("Gracefully quit every running Zalo profile")
            }
            if store.shouldShowQuickLaunch {
                Button { store.launchBoth() } label: { Label(store.quickLaunchTitle, systemImage: store.quickLaunchSymbol) }
                    .disabled(!store.canQuickLaunch)
                    .help(store.quickLaunchHelp)
            }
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
        case .web:
            DualWebSplitView(store: store, webStore: webStore, selection: $webSelection) {
                editor = .create
            }
        case .storage:
            ProfileStorageView(store: store)
        }
    }

    private var desktopPage: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    hero
                    if !store.isZaloInstalled {
                        HStack {
                            Label("Install Zalo in Applications to launch desktop profiles.", systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                            Spacer()
                            Button("Use Split View") { page = .web }
                        }
                        .font(.callout)
                        .padding(14)
                        .glassCard(radius: 12)
                    }
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            Text("Your Profiles")
                                .font(.title2.weight(.bold))
                                .accessibilityAddTraits(.isHeader)
                            Spacer()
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
                                    ProfileCardView(profile: profile, store: store,
                                                    highlighted: highlightedProfile == profile.id) { editor = .edit($0) }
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

    private var hero: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Two Zalo accounts.\nOne Mac.")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .tracking(-0.6)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                HStack(spacing: 8) {
                    Text(store.profiles.count == 1 ? "1 profile" : "\(store.profiles.count) profiles")
                    Circle().fill(.white.opacity(0.55)).frame(width: 3, height: 3)
                    Text("\(store.runningCount) running")
                        .contentTransition(.numericText())
                        .animation(.snappy, value: store.runningCount)
                }
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.white.opacity(0.85))
                if store.shouldShowQuickLaunch || store.anyRunning {
                    quickActions.padding(.top, 8)
                }
            }
            .layoutPriority(1)
            Spacer(minLength: 8)
            WorkspaceArtwork().frame(maxWidth: 268).frame(height: 160)
        }
        .padding(.leading, 28)
        .padding(.trailing, 14)
        .padding(.vertical, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(.white)
        .background {
            ZStack {
                LinearGradient(colors: [Color(hex: "0A2A8F"), Color(hex: "0068FF"), Color(hex: "3D8BFF")],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                RadialGradient(colors: [.white.opacity(0.22), .clear], center: .topTrailing, startRadius: 10, endRadius: 360)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .shadow(color: Color(hex: "0068FF").opacity(0.25), radius: 18, y: 8)
        // A one-shot sheen sweeps the banner whenever an instance starts or stops.
        .changeEffect(.shine(duration: 0.9), value: store.runningCount, isEnabled: !reduceMotion)
    }

    private var quickActions: some View {
        HStack(spacing: 8) {
            if store.shouldShowQuickLaunch {
                Button { store.launchBoth() } label: {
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
    }

    // MARK: Toast

    @ViewBuilder
    private var toast: some View {
        if let banner = store.statusBanner {
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                Image(systemName: banner.kind == .error ? "exclamationmark.triangle.fill" :
                        (banner.kind == .success ? "checkmark.circle.fill" : "info.circle.fill"))
                    .foregroundStyle(banner.kind == .error ? .red : banner.kind == .success ? WorkspaceStyle.live : WorkspaceStyle.accent)
                Text(banner.message)
                    .font(.callout)
                    .lineLimit(3)
                    .textSelection(.enabled)
                if let url = banner.revealURL {
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                }
                Button { store.statusBanner = nil } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .accessibilityLabel("Dismiss message")
            }
            .buttonStyle(.borderless)
            .padding(.vertical, 10)
            .padding(.horizontal, 16)
            .background(.thickMaterial, in: Capsule())
            .overlay { Capsule().strokeBorder(WorkspaceStyle.line.opacity(0.6)) }
            .shadow(color: .black.opacity(0.18), radius: 16, y: 6)
            .frame(maxWidth: 560)
            .padding(.top, 10)
            .id(banner.id)
            .transition(reduceMotion ? .opacity : .movingParts.move(edge: .top).combined(with: .opacity))
            .task(id: banner.id) {
                // Auto-dismiss non-error toasts like macOS notifications.
                guard banner.kind != .error else { return }
                try? await Task.sleep(for: .seconds(4))
                if store.statusBanner?.id == banner.id { store.statusBanner = nil }
            }
        }
    }
}
