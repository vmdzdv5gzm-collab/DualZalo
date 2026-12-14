import AppKit
import Pow
import SwiftUI

struct ProfileBadge: View {
    let symbol: String
    let color: Color
    var size: CGFloat = 46

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous).fill(color.gradient)
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .fill(LinearGradient(colors: [.white.opacity(0.28), .clear], startPoint: .top, endPoint: .center))
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous).strokeBorder(.white.opacity(0.18))
            Image(systemName: symbol)
                .font(.system(size: size * 0.43, weight: .semibold))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.20), radius: 1, y: 1)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Reusable live/stopping/stopped indicator dot with optional Pow glow when live.
struct StatusDot: View {
    var color: Color
    var size: CGFloat = 7
    var glowActive: Bool = false
    var outlinedWhenInactive: Bool = false
    var isActive: Bool = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Circle()
            .fill(isActive ? color : .clear)
            .frame(width: size, height: size)
            .overlay {
                if !isActive && outlinedWhenInactive {
                    Circle().strokeBorder(color)
                }
            }
            .conditionalEffect(
                .repeat(.glow(color: WorkspaceStyle.live, radius: 6), every: 1.6),
                condition: glowActive && !reduceMotion
            )
    }
}

/// Running / Stopping / Stopped capsule with a Pow glow while live.
struct StatusPill: View {
    let running: Bool
    let stopping: Bool

    private var color: Color { stopping ? .orange : running ? WorkspaceStyle.live : WorkspaceStyle.muted }
    private var title: String { stopping ? "Stopping…" : running ? "Running" : "Stopped" }

    var body: some View {
        HStack(spacing: 5) {
            StatusDot(color: color, size: 7, glowActive: running && !stopping)
            Text(title).font(.caption.weight(.semibold))
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .foregroundStyle(color)
        .background(color.opacity(0.12), in: Capsule())
        .contentTransition(.opacity)
        .animation(.easeInOut(duration: 0.2), value: title)
        .accessibilityElement(children: .combine)
    }
}

struct RunningCountBadge: View {
    let count: Int
    let anyRunning: Bool

    var body: some View {
        HStack(spacing: 5) {
            StatusDot(color: anyRunning ? WorkspaceStyle.live : WorkspaceStyle.muted, size: 6)
            Text("\(count) running")
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .contentTransition(.numericText())
                .animation(.snappy, value: count)
        }
        .foregroundStyle(anyRunning ? WorkspaceStyle.live : WorkspaceStyle.muted)
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background((anyRunning ? WorkspaceStyle.live : WorkspaceStyle.muted).opacity(0.12), in: Capsule())
    }
}

struct StatusToastBanner: View {
    @Binding var banner: StatusBanner?
    var errorShakeCount: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if let banner {
                HStack(alignment: .firstTextBaseline, spacing: 9) {
                    Image(systemName: iconName(for: banner.kind))
                        .foregroundStyle(iconColor(for: banner.kind))
                    Text(banner.message)
                        .font(.callout)
                        .lineLimit(3)
                        .textSelection(.enabled)
                    if let url = banner.revealURL {
                        Button("Show in Finder") {
                            NSWorkspace.shared.activateFileViewerSelecting([url])
                        }
                    }
                    Button { self.banner = nil } label: {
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
                    guard banner.kind != .error else { return }
                    try? await Task.sleep(for: .seconds(4))
                    if self.banner?.id == banner.id { self.banner = nil }
                }
            }
        }
        .changeEffect(.shake(rate: .fast), value: errorShakeCount, isEnabled: !reduceMotion)
    }

    private func iconName(for kind: StatusBanner.Kind) -> String {
        switch kind {
        case .error: "exclamationmark.triangle.fill"
        case .success: "checkmark.circle.fill"
        case .info: "info.circle.fill"
        }
    }

    private func iconColor(for kind: StatusBanner.Kind) -> Color {
        switch kind {
        case .error: .red
        case .success: WorkspaceStyle.live
        case .info: WorkspaceStyle.accent
        }
    }
}
