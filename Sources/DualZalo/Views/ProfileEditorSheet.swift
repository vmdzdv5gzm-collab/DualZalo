import Pow
import SwiftUI

enum ProfileEditorMode: Identifiable {
    case create
    case edit(ZaloProfile)

    var id: String { profile?.id.uuidString ?? "create" }
    var profile: ZaloProfile? {
        if case .edit(let profile) = self { return profile }
        return nil
    }
}

struct ProfileEditorSheet: View {
    let mode: ProfileEditorMode
    let onSave: (String, String, String) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var nameFocused: Bool
    @State private var name: String
    @State private var colorHex: String
    @State private var iconName: String

    init(mode: ProfileEditorMode, onSave: @escaping (String, String, String) -> Void) {
        self.mode = mode
        self.onSave = onSave
        _name = State(initialValue: mode.profile?.name ?? "")
        _colorHex = State(initialValue: mode.profile?.colorHex ?? ProfileAppearancePresets.colors[2].hex)
        _iconName = State(initialValue: mode.profile?.iconName ?? ProfileAppearancePresets.icons[0])
    }

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var activeColor: Color { Color(hex: colorHex) }
    private var previewTitle: String {
        trimmed.isEmpty ? (mode.profile == nil ? "New Profile" : "Edit Profile") : trimmed
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 14) {
                ProfileBadge(symbol: iconName, color: activeColor, size: 56)
                    .changeEffect(.jump(height: 6), value: iconName, isEnabled: !reduceMotion)
                    .animation(.spring(response: 0.3, dampingFraction: 0.75), value: colorHex)

                VStack(alignment: .leading, spacing: 3) {
                    Text(previewTitle)
                        .font(.title2.weight(.bold))
                        .lineLimit(1)
                    Text("Isolated Zalo sandbox profile")
                        .font(.callout)
                        .foregroundStyle(WorkspaceStyle.muted)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(WorkspaceStyle.subtle.opacity(0.6), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

            VStack(alignment: .leading, spacing: 7) {
                Text("Profile Name")
                    .font(.headline)
                TextField("e.g. Personal or Work", text: $name)
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.large)
                    .focused($nameFocused)
                    .accessibilityLabel("Profile name")
            }

            VStack(alignment: .leading, spacing: 9) {
                Text("Color")
                    .font(.headline)
                HStack(spacing: 10) {
                    ForEach(ProfileAppearancePresets.colors) { choice in
                        let selected = choice.hex == colorHex
                        Button {
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.72)) {
                                colorHex = choice.hex
                            }
                        } label: {
                            ZStack {
                                Circle()
                                    .fill(Color(hex: choice.hex))
                                    .frame(width: 24, height: 24)
                                if selected {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundStyle(.white)
                                }
                            }
                            .frame(width: 32, height: 32)
                            .overlay {
                                Circle()
                                    .strokeBorder(selected ? Color(hex: choice.hex) : .clear, lineWidth: 2)
                                    .scaleEffect(selected ? 1.0 : 0.75)
                            }
                        }
                        .buttonStyle(.plain)
                        .help(choice.name)
                        .accessibilityLabel(choice.name)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
            }

            VStack(alignment: .leading, spacing: 9) {
                Text("Icon")
                    .font(.headline)
                HStack(spacing: 8) {
                    ForEach(ProfileAppearancePresets.icons, id: \.self) { symbol in
                        let selected = symbol == iconName
                        Button {
                            iconName = symbol
                        } label: {
                            Image(systemName: symbol)
                                .font(.system(size: 15, weight: .medium))
                                .frame(width: 36, height: 36)
                                .foregroundStyle(selected ? .white : WorkspaceStyle.muted)
                                .background(
                                    selected ? activeColor : WorkspaceStyle.subtle,
                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                )
                                .overlay {
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .strokeBorder(selected ? activeColor : WorkspaceStyle.line.opacity(0.6), lineWidth: 1)
                                }
                        }
                        .buttonStyle(.plain)
                        .help(ProfileAppearancePresets.name(for: symbol))
                        .accessibilityLabel(ProfileAppearancePresets.name(for: symbol))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
            }

            Divider()

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(mode.profile == nil ? "Create Profile" : "Save Changes") {
                    onSave(trimmed, colorHex, iconName)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .tint(activeColor)
                .keyboardShortcut(.defaultAction)
                .disabled(trimmed.isEmpty)
            }
        }
        .padding(24)
        .frame(width: 416)
        .background(.regularMaterial)
        .onAppear { nameFocused = true }
    }
}
