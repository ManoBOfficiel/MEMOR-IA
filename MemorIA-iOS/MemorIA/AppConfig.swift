import Foundation

/// Même lecture que `config.js` : vide, utilisable, clé secrète collée par erreur, ou valeur inutilisable.
enum ConfigStatus: String, Equatable {
    case empty
    case ok
    case serviceRole
    case invalid
}

enum AppConfig {
    static let termsVersion = "2026-12"
    static let redirectURL = "memoria://auth-callback"

    static func status(url rawURL: String? = nil, key rawKey: String? = nil) -> ConfigStatus {
        let url = (rawURL ?? bundled("SUPABASE_URL")).trimmingCharacters(in: .whitespacesAndNewlines)
        let key = (rawKey ?? bundled("SUPABASE_ANON_KEY")).trimmingCharacters(in: .whitespacesAndNewlines)
        if url.isEmpty && key.isEmpty { return .empty }
        if url.isEmpty || key.isEmpty { return .invalid }
        guard let parsed = URL(string: url), let host = parsed.host?.lowercased(), let scheme = parsed.scheme?.lowercased() else {
            return .invalid
        }
        let local = host == "localhost" || host == "127.0.0.1"
        if scheme != "https" && !(local && scheme == "http") { return .invalid }
        if key.range(of: "^sb_secret_", options: [.regularExpression, .caseInsensitive]) != nil {
            return .serviceRole
        }
        if let role = jwtPayload(key)?["role"] as? String, role == "service_role" {
            return .serviceRole
        }
        if key.count < 20 { return .invalid }
        return .ok
    }

    static var credentials: (url: URL, anonKey: String)? {
        let urlString = bundled("SUPABASE_URL").trimmingCharacters(in: .whitespacesAndNewlines)
        let key = bundled("SUPABASE_ANON_KEY").trimmingCharacters(in: .whitespacesAndNewlines)
        guard status(url: urlString, key: key) == .ok, let url = URL(string: urlString) else { return nil }
        return (url, key)
    }

    static func jwtPayload(_ key: String) -> [String: Any]? {
        let parts = key.split(separator: ".")
        guard parts.count >= 2 else { return nil }
        var base64 = String(parts[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        let remainder = base64.count % 4
        if remainder > 0 {
            base64 += String(repeating: "=", count: 4 - remainder)
        }
        guard let data = Data(base64Encoded: base64),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        return object
    }

    private static func bundled(_ key: String) -> String {
        guard let url = Bundle.main.url(forResource: "Supabase", withExtension: "plist"),
              let data = try? Data(contentsOf: url),
              let object = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let value = object[key] as? String else {
            return ""
        }
        return value
    }
}
