import AppKit
import SwiftUI
import WebKit

@MainActor
final class WebPaneController: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    let profileID: UUID
    let webView: WKWebView

    @Published var isLoading: Bool = false
    @Published var canGoBack: Bool = false
    @Published var canGoForward: Bool = false
    @Published var currentURLString: String = ZaloWebSite.home.absoluteString
    @Published var lastError: String?

    init(profileID: UUID) {
        self.profileID = profileID

        let config = WKWebViewConfiguration()
        config.websiteDataStore = WKWebsiteDataStore(forIdentifier: profileID)
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        config.preferences.javaScriptCanOpenWindowsAutomatically = true

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.customUserAgent = ZaloWebSite.desktopUserAgent
        webView.allowsBackForwardNavigationGestures = true
        self.webView = webView

        super.init()

        webView.navigationDelegate = self
        webView.uiDelegate = self
        loadHome()
    }

    func loadHome() {
        lastError = nil
        webView.load(URLRequest(url: ZaloWebSite.home))
    }

    func reload() {
        lastError = nil
        if webView.url == nil {
            loadHome()
        } else {
            webView.reload()
        }
    }

    func goBack() {
        if webView.canGoBack {
            webView.goBack()
        }
    }

    func goForward() {
        if webView.canGoForward {
            webView.goForward()
        }
    }

    func clearWebsiteData() {
        let dataStore = webView.configuration.websiteDataStore
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        dataStore.removeData(ofTypes: types, modifiedSince: .distantPast) { [weak self] in
            Task { @MainActor [weak self] in
                self?.loadHome()
            }
        }
    }

    // MARK: - WKNavigationDelegate

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        isLoading = true
        lastError = nil
        syncNavState()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isLoading = false
        syncNavState()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        isLoading = false
        syncNavState()
        handleNavigationError(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        isLoading = false
        syncNavState()
        handleNavigationError(error)
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }

        if navigationAction.navigationType == .linkActivated,
           let host = url.host?.lowercased(),
           !ZaloWebSite.contains(host: host) {
            NSWorkspace.shared.open(url)
            decisionHandler(.cancel)
            return
        }

        decisionHandler(.allow)
    }

    // MARK: - WKUIDelegate

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if let url = navigationAction.request.url {
            if let host = url.host?.lowercased(), ZaloWebSite.contains(host: host) {
                webView.load(navigationAction.request)
            } else {
                NSWorkspace.shared.open(url)
            }
        }
        return nil
    }

    func webView(
        _ webView: WKWebView,
        runOpenPanelWith parameters: WKOpenPanelParameters,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping ([URL]?) -> Void
    ) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = parameters.allowsDirectories
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection

        if let window = webView.window {
            panel.beginSheetModal(for: window) { response in
                completionHandler(response == .OK ? panel.urls : nil)
            }
        } else {
            let response = panel.runModal()
            completionHandler(response == .OK ? panel.urls : nil)
        }
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptAlertPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping () -> Void
    ) {
        let alert = NSAlert()
        alert.messageText = "Zalo Web"
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        alert.runModal()
        completionHandler()
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptConfirmPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (Bool) -> Void
    ) {
        let alert = NSAlert()
        alert.messageText = "Zalo Web"
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        completionHandler(alert.runModal() == .alertFirstButtonReturn)
    }

    func webView(
        _ webView: WKWebView,
        requestMediaCapturePermissionFor origin: WKSecurityOrigin,
        initiatedByFrame frame: WKFrameInfo,
        type: WKMediaCaptureType,
        decisionHandler: @escaping (WKPermissionDecision) -> Void
    ) {
        let host = origin.host.lowercased()
        if ZaloWebSite.contains(host: host) {
            decisionHandler(.grant)
        } else {
            decisionHandler(.prompt)
        }
    }

    // MARK: - Private Helpers

    private func syncNavState() {
        canGoBack = webView.canGoBack
        canGoForward = webView.canGoForward
        currentURLString = webView.url?.absoluteString ?? ZaloWebSite.home.absoluteString
    }

    private func handleNavigationError(_ error: Error) {
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
            return
        }
        lastError = error.localizedDescription
    }


}

@MainActor
final class DualWebSessionStore: ObservableObject {
    private var controllers: [UUID: WebPaneController] = [:]

    func controller(for profileID: UUID) -> WebPaneController {
        if let existing = controllers[profileID] {
            return existing
        }
        let created = WebPaneController(profileID: profileID)
        controllers[profileID] = created
        return created
    }

    func removeController(for profileID: UUID) {
        controllers.removeValue(forKey: profileID)
    }
}

private struct WebViewContainer: NSViewRepresentable {
    let webView: WKWebView

    func makeNSView(context: Context) -> NSView {
        let host = NSView(frame: .zero)
        attach(webView, to: host)
        return host
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        if webView.superview !== nsView {
            nsView.subviews.forEach { $0.removeFromSuperview() }
            attach(webView, to: nsView)
        }
    }

    private func attach(_ webView: WKWebView, to host: NSView) {
        webView.removeFromSuperview()
        webView.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(webView)
        NSLayoutConstraint.activate([
            webView.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            webView.topAnchor.constraint(equalTo: host.topAnchor),
            webView.bottomAnchor.constraint(equalTo: host.bottomAnchor)
        ])
    }
}

struct WebPaneSelection: Equatable {
    enum Side { case left, right }
    var left: UUID?
    var right: UUID?

    func resolved(in ids: [UUID]) -> Self {
        let left = left.flatMap { ids.contains($0) ? $0 : nil } ?? ids.first
        let right = right.flatMap { ids.contains($0) && $0 != left ? $0 : nil } ?? ids.first { $0 != left }
        return Self(left: left, right: right)
    }

    mutating func select(_ id: UUID, on side: Side) {
        switch side {
        case .left:
            if id == right { right = left }
            left = id
        case .right:
            if id == left { left = right }
            right = id
        }
    }
}

struct DualWebSplitView: View {
    @ObservedObject var store: ProfileStore
    @ObservedObject var webStore: DualWebSessionStore
    @Binding var selection: WebPaneSelection
    let newProfile: () -> Void

    var body: some View {
        let ids = store.profiles.map(\.id)
        let panes = selection.resolved(in: ids)
        Group {
            if let left = store.profiles.first(where: { $0.id == panes.left }) {
                HSplitView {
                    pane(for: left, side: .left, panes: panes)
                    if let right = store.profiles.first(where: { $0.id == panes.right }) {
                        pane(for: right, side: .right, panes: panes)
                    }
                }
            } else {
                ContentUnavailableView {
                    Label("No Web Profiles Yet", systemImage: "rectangle.split.2x1")
                } description: {
                    Text("Create a profile to open a Zalo Web session.")
                } actions: {
                    Button("New Profile", action: newProfile)
                        .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(WorkspaceStyle.canvas)
            }
        }
        .onChange(of: ids, initial: true) { _, ids in selection = selection.resolved(in: ids) }
    }

    private func pane(for profile: ZaloProfile, side: WebPaneSelection.Side, panes: WebPaneSelection) -> some View {
        WebSessionPaneContent(
            activeProfile: profile,
            profiles: store.profiles,
            selectedProfileID: Binding(get: { profile.id }, set: { id in
                var next = panes
                next.select(id, on: side)
                selection = next
            }),
            controller: webStore.controller(for: profile.id)
        )
        .id(profile.id)
        .frame(minWidth: 265, maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct WebSessionPaneContent: View {
    let activeProfile: ZaloProfile
    let profiles: [ZaloProfile]
    @Binding var selectedProfileID: UUID
    @ObservedObject var controller: WebPaneController
    @State private var showingClearConfirm = false

    private var hostDisplay: String {
        URL(string: controller.currentURLString)?.host ?? controller.currentURLString
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                ProfileBadge(symbol: activeProfile.iconName, color: activeProfile.badgeColor, size: 22)

                Picker("Web profile", selection: $selectedProfileID) {
                    ForEach(profiles) { profile in Text(profile.name).tag(profile.id) }
                }
                .labelsHidden()
                .frame(maxWidth: 165)
                .help("Choose a profile for this pane")

                HStack(spacing: 4) {
                    Button { controller.goBack() } label: { Image(systemName: "chevron.left") }
                        .disabled(!controller.canGoBack)
                        .help("Back")
                        .accessibilityLabel("Back")
                    Button { controller.goForward() } label: { Image(systemName: "chevron.right") }
                        .disabled(!controller.canGoForward)
                        .help("Forward")
                        .accessibilityLabel("Forward")
                }
                .buttonStyle(.borderless)
                .font(.system(size: 12, weight: .semibold))

                HStack(spacing: 6) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(WorkspaceStyle.muted)
                    Text(hostDisplay)
                        .font(.caption.weight(.medium))
                        .lineLimit(1)
                        .foregroundStyle(WorkspaceStyle.ink)
                    Spacer(minLength: 4)
                    if controller.isLoading {
                        ProgressView()
                            .controlSize(.mini)
                            .accessibilityLabel("Loading")
                    }
                    Button { controller.reload() } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(WorkspaceStyle.muted)
                    }
                    .buttonStyle(.borderless)
                    .help("Reload page")
                    .accessibilityLabel("Reload page")
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .frame(maxWidth: .infinity)
                .background(WorkspaceStyle.subtle, in: Capsule())

                Menu {
                    Button("Open Zalo Web Home") { controller.loadHome() }
                    Divider()
                    Button("Clear Web Session…", role: .destructive) { showingClearConfirm = true }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 14))
                        .foregroundStyle(WorkspaceStyle.muted)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("Session options for \(activeProfile.name)")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(.bar)

            Divider()

            if let error = controller.lastError {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(error)
                        .font(.caption)
                        .lineLimit(2)
                    Spacer()
                    Button("Retry") { controller.loadHome() }
                        .controlSize(.small)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Color.orange.opacity(0.10))
                Divider()
            }

            WebViewContainer(webView: controller.webView)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .confirmationDialog("Clear the web session for \(activeProfile.name)?",
                            isPresented: $showingClearConfirm, titleVisibility: .visible) {
            Button("Clear cookies and storage", role: .destructive) { controller.clearWebsiteData() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This signs this profile out of Zalo Web and removes its local website data.")
        }
    }
}
