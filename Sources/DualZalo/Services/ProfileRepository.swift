import Foundation

/// Persists `ZaloProfile` lists atomically as ISO-8601 JSON.
final class ProfileRepository: @unchecked Sendable {
    let fileURL: URL
    private let fileManager: FileManager

    private let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    private let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    init(baseDirectory: URL, fileManager: FileManager = .default) {
        self.fileURL = baseDirectory.appendingPathComponent("profiles.json")
        self.fileManager = fileManager
    }

    func load() throws -> [ZaloProfile]? {
        try fileManager.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard fileManager.fileExists(atPath: fileURL.path) else {
            return nil
        }
        let data = try Data(contentsOf: fileURL)
        return try decoder.decode([ZaloProfile].self, from: data)
    }

    func save(_ profiles: [ZaloProfile]) throws {
        try fileManager.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try encoder.encode(profiles)
        try data.write(to: fileURL, options: .atomic)
    }
}
