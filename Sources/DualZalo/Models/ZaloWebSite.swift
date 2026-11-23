import Foundation

enum ZaloWebSite {
    static let home = URL(string: "https://chat.zalo.me/")!
    static let desktopUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.6 Safari/605.1.15"

    static func contains(host: String) -> Bool {
        let host = host.lowercased()
        return ["zalo.me", "zaloapp.com", "zadn.vn", "zdn.vn", "zing.vn"].contains {
            host == $0 || host.hasSuffix(".\($0)")
        }
    }
}
