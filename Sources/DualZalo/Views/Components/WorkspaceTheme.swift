import SwiftUI

/// Apple-native design tokens mapped to macOS semantic colors so the app follows
/// Light/Dark mode, the user's accent color, and Increase Contrast automatically.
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
                    .strokeBorder(
                        highlighted ? tint.opacity(0.55) : WorkspaceStyle.line.opacity(0.7),
                        lineWidth: highlighted ? 1.5 : 1
                    )
            }
            .shadow(color: .black.opacity(hovering ? 0.14 : 0.06), radius: hovering ? 14 : 6, y: hovering ? 6 : 2)
            .scaleEffect(hovering && !reduceMotion ? 1.012 : 1)
            .animation(.spring(response: 0.32, dampingFraction: 0.78), value: hovering)
            .onHover { hovering = $0 }
    }
}

/// Compact rounded inset material container used in Menu Bar popovers and grouped panels.
struct InsetSurfaceCard: ViewModifier {
    var radius: CGFloat = 12

    func body(content: Content) -> some View {
        content
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(WorkspaceStyle.line.opacity(0.6))
            }
    }
}

extension View {
    func glassCard(
        radius: CGFloat = WorkspaceStyle.cardRadius,
        highlighted: Bool = false,
        tint: Color = .accentColor
    ) -> some View {
        modifier(GlassCard(radius: radius, highlighted: highlighted, tint: tint))
    }

    func insetSurfaceCard(radius: CGFloat = 12) -> some View {
        modifier(InsetSurfaceCard(radius: radius))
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
