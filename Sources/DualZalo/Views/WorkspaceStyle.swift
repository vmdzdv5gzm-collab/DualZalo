import AppKit
import Pow
import SwiftUI

/// Apple-native design tokens. Everything maps to macOS semantic colors so the app
/// follows Light/Dark mode, the user's accent color, and Increase Contrast automatically.
enum WorkspaceStyle {
    static let canvas = Color(nsColor: .windowBackgroundColor)
    static let sidebar = Color(nsColor: .underPageBackgroundColor)
    static let surface = Color(nsColor: .controlBackgroundColor)
    static let subtle = Color(nsColor: .quaternaryLabelColor).opacity(0.45)
    static let ink = Color(nsColor: .labelColor)
    static let muted = Color(nsColor: .secondaryLabelColor)
    static let line = Color(nsColor: .separatorColor)
    static let accent = Color.accentColor
    static let selection = Color.accentColor.opacity(0.14)
    static let live = Color(nsColor: .systemGreen)

    static let cardRadius: CGFloat = 16
}

/// Glassy card used across the dashboard: system material, hairline border, soft lift on hover.
struct GlassCard: ViewModifier {
    var radius: CGFloat = WorkspaceStyle.cardRadius
    var highlighted = false
    var tint: Color = .accentColor
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(highlighted ? tint.opacity(0.55) : WorkspaceStyle.line.opacity(0.7),
                                  lineWidth: highlighted ? 1.5 : 1)
            }
            .shadow(color: .black.opacity(hovering ? 0.14 : 0.06), radius: hovering ? 14 : 6, y: hovering ? 6 : 2)
            .scaleEffect(hovering && !reduceMotion ? 1.012 : 1)
            .animation(.spring(response: 0.32, dampingFraction: 0.78), value: hovering)
            .onHover { hovering = $0 }
    }
}

extension View {
    func glassCard(radius: CGFloat = WorkspaceStyle.cardRadius, highlighted: Bool = false, tint: Color = .accentColor) -> some View {
        modifier(GlassCard(radius: radius, highlighted: highlighted, tint: tint))
    }
}

/// Running / Stopping / Stopped capsule with a Pow glow while live.
struct StatusPill: View {
    let running: Bool
    let stopping: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var color: Color { stopping ? .orange : running ? WorkspaceStyle.live : WorkspaceStyle.muted }
    private var title: String { stopping ? "Stopping…" : running ? "Running" : "Stopped" }

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(color)
                .frame(width: 7, height: 7)
                .conditionalEffect(.repeat(.glow(color: WorkspaceStyle.live, radius: 6), every: 1.6),
                                   condition: running && !stopping && !reduceMotion)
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

struct WorkspaceButtonStyle: ButtonStyle {
    var foreground: Color = WorkspaceStyle.ink
    var background: Color = WorkspaceStyle.subtle
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        HoverCapsule(
            label: configuration.label,
            foreground: foreground,
            background: background,
            isPressed: configuration.isPressed,
            enabled: enabled
        )
    }

    private struct HoverCapsule<Label: View>: View {
        let label: Label
        let foreground: Color
        let background: Color
        let isPressed: Bool
        let enabled: Bool
        @State private var hovering = false

        var body: some View {
            label
                .font(.system(size: 13, weight: .semibold))
                .padding(.horizontal, 13)
                .frame(minHeight: 30)
                .foregroundStyle(foreground)
                .background(background, in: Capsule())
                .overlay {
                    Capsule().fill(.white.opacity(hovering && enabled ? 0.12 : 0))
                }
                .contentShape(Capsule())
                .scaleEffect(isPressed ? 0.97 : 1)
                .opacity(enabled ? (isPressed ? 0.8 : 1) : 0.45)
                .animation(.spring(response: 0.25, dampingFraction: 0.7), value: isPressed)
                .animation(.easeOut(duration: 0.15), value: hovering)
                .onHover { hovering = $0 }
        }
    }
}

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

// Two overlapping chat windows echo the two sessions in the workspace.
struct WorkspaceArtwork: View {
    var body: some View {
        Canvas { context, size in
            let scale = min(size.width / 252, size.height / 154)
            context.translateBy(x: size.width / 2, y: size.height / 2)
            context.scaleBy(x: scale, y: scale)
            for x in stride(from: -150, through: 150, by: 12) {
                for y in stride(from: -100, through: 100, by: 12) {
                    let dot = CGRect(x: CGFloat(x), y: CGFloat(y), width: 1.6, height: 1.6)
                    context.fill(Path(ellipseIn: dot), with: .color(.white.opacity(0.19)))
                }
            }

            func window(x: CGFloat, y: CGFloat, angle: Double, rear: Bool) {
                var layer = context
                layer.translateBy(x: x, y: y)
                layer.rotate(by: .degrees(angle))
                layer.addFilter(.shadow(color: .black.opacity(rear ? 0.18 : 0.24), radius: rear ? 6 : 10, x: 0, y: 4))
                let bounds = CGRect(x: -59, y: -37, width: 118, height: 74)
                let shape = Path(roundedRect: bounds, cornerRadius: 12)
                layer.fill(shape, with: .color(Color(hex: rear ? "2A4FAF" : "F2F6FF")))
                layer.stroke(shape, with: .color(.white.opacity(rear ? 0.48 : 0.92)), lineWidth: 1.2)

                let trafficColors = [Color(hex: "FF5F57"), Color(hex: "FEBC2E"), Color(hex: "28C840")]
                for (index, dotColor) in trafficColors.enumerated() {
                    let dot = CGRect(x: -49.0 + Double(index) * 6.0, y: -29, width: 3.4, height: 3.4)
                    layer.fill(Path(ellipseIn: dot), with: .color(dotColor.opacity(rear ? 0.8 : 0.95)))
                }

                let muted = Color(hex: rear ? "9DB9FF" : "98B4ED")
                let rule = Path { line in
                    line.move(to: CGPoint(x: -58, y: -20))
                    line.addLine(to: CGPoint(x: 58, y: -20))
                }
                layer.stroke(rule, with: .color(muted.opacity(0.45)), lineWidth: 0.8)

                let avatarColor = Color(hex: rear ? "10B981" : "3B82F6")
                let avatar = CGRect(x: -47, y: -8, width: 20, height: 20)
                layer.fill(Path(ellipseIn: avatar), with: .color(avatarColor))
                layer.fill(Path(roundedRect: CGRect(x: -21, y: -6, width: 53, height: 8), cornerRadius: 4), with: .color(muted))
                layer.fill(Path(roundedRect: CGRect(x: -21, y: 7, width: 32, height: 5), cornerRadius: 2.5), with: .color(muted.opacity(0.6)))
                let bubbleColor = Color(hex: rear ? "6EE7B7" : "93C5FD")
                layer.fill(Path(roundedRect: CGRect(x: 4, y: 20, width: 43, height: 8), cornerRadius: 4), with: .color(bubbleColor))
            }

            window(x: 25, y: -19, angle: 10, rear: true)
            window(x: -20, y: 16, angle: -9, rear: false)
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}
