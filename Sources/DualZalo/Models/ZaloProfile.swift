import Foundation
import SwiftUI

struct ZaloProfile: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var name: String
    var colorHex: String
    var iconName: String
    var autoLaunch: Bool
    var lastLaunched: Date?
    var isSelected: Bool

    enum CodingKeys: String, CodingKey {
        case id, name, colorHex, iconName, autoLaunch, lastLaunched, isSelected
    }

    init(
        id: UUID = UUID(),
        name: String,
        colorHex: String = "#0068FF",
        iconName: String = "person.fill",
        autoLaunch: Bool = false,
        lastLaunched: Date? = nil,
        isSelected: Bool = true
    ) {
        self.id = id
        self.name = name
        self.colorHex = colorHex
        self.iconName = iconName
        self.autoLaunch = autoLaunch
        self.lastLaunched = lastLaunched
        self.isSelected = isSelected
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        colorHex = try container.decode(String.self, forKey: .colorHex)
        iconName = try container.decode(String.self, forKey: .iconName)
        autoLaunch = try container.decode(Bool.self, forKey: .autoLaunch)
        lastLaunched = try container.decodeIfPresent(Date.self, forKey: .lastLaunched)
        isSelected = try container.decodeIfPresent(Bool.self, forKey: .isSelected) ?? true
    }

    var badgeColor: Color {
        Color(hex: colorHex)
    }

    var sanitizedBundleName: String {
        let forbidden = CharacterSet(charactersIn: "/:\\\"?*|<>")
        let cleaned = name
            .components(separatedBy: forbidden)
            .joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "Profile" : cleaned
    }

    static func defaultProfiles() -> [ZaloProfile] {
        [
            ZaloProfile(
                id: UUID(uuidString: "D0A10001-0000-4000-8000-000000000001") ?? UUID(),
                name: "Zalo 1 — Personal",
                colorHex: "#0068FF",
                iconName: "person.fill",
                autoLaunch: false,
                lastLaunched: nil
            ),
            ZaloProfile(
                id: UUID(uuidString: "D0A10002-0000-4000-8000-000000000002") ?? UUID(),
                name: "Zalo 2 — Work",
                colorHex: "#10B981",
                iconName: "briefcase.fill",
                autoLaunch: false,
                lastLaunched: nil
            )
        ]
    }
}

enum ProfileAppearancePresets {
    struct ColorChoice: Identifiable, Hashable {
        let name: String
        let hex: String
        var id: String { hex }
    }

    static let colors: [ColorChoice] = [
        ColorChoice(name: "Zalo Blue", hex: "#0068FF"),
        ColorChoice(name: "Emerald", hex: "#10B981"),
        ColorChoice(name: "Indigo", hex: "#6366F1"),
        ColorChoice(name: "Amber", hex: "#F59E0B"),
        ColorChoice(name: "Rose", hex: "#F43F5E"),
        ColorChoice(name: "Purple", hex: "#A855F7"),
        ColorChoice(name: "Teal", hex: "#14B8A6")
    ]

    static func name(for symbol: String) -> String {
        switch symbol {
        case "person.fill": "Person"
        case "briefcase.fill": "Briefcase"
        case "building.2.fill": "Buildings"
        case "star.fill": "Star"
        case "bolt.fill": "Lightning"
        case "cart.fill": "Shopping cart"
        case "headphones": "Headphones"
        case "shield.fill": "Shield"
        default: symbol
        }
    }

    static let icons: [String] = [
        "person.fill",
        "briefcase.fill",
        "building.2.fill",
        "star.fill",
        "bolt.fill",
        "cart.fill",
        "headphones",
        "shield.fill"
    ]
}

extension Color {
    init(hex: String) {
        let sanitized = hex
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")

        var rgb: UInt64 = 0
        guard sanitized.count == 6, Scanner(string: sanitized).scanHexInt64(&rgb) else {
            self = .accentColor
            return
        }

        let red = Double((rgb & 0xFF0000) >> 16) / 255.0
        let green = Double((rgb & 0x00FF00) >> 8) / 255.0
        let blue = Double(rgb & 0x0000FF) / 255.0
        self.init(.sRGB, red: red, green: green, blue: blue, opacity: 1.0)
    }
}
