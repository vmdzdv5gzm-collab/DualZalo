import Pow
import SwiftUI

/// Two overlapping chat windows echoing multiple isolated Zalo sessions.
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

struct WorkspaceHeroView: View {
    @ObservedObject var store: ProfileStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Every Zalo account.\nZero conflicts.")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .tracking(-0.6)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)

                HStack(spacing: 8) {
                    Text(ProfileCopy.countLabel(for: store.profiles.count))
                    Circle().fill(.white.opacity(0.55)).frame(width: 3, height: 3)
                    Text("\(store.runningCount) running")
                        .contentTransition(.numericText())
                        .animation(.snappy, value: store.runningCount)
                }
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.white.opacity(0.85))

                if store.shouldShowQuickLaunch || store.anyRunning {
                    QuickLaunchControls(store: store, presentation: .hero)
                        .padding(.top, 8)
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
                LinearGradient(
                    colors: [Color(hex: "0A2A8F"), Color(hex: "0068FF"), Color(hex: "3D8BFF")],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                RadialGradient(colors: [.white.opacity(0.22), .clear], center: .topTrailing, startRadius: 10, endRadius: 360)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .shadow(color: Color(hex: "0068FF").opacity(0.25), radius: 18, y: 8)
        .changeEffect(.shine(duration: 0.9), value: store.runningCount, isEnabled: !reduceMotion)
    }
}
