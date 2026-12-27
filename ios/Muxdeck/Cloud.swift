import Foundation
import Security

struct CloudError: Error {
    let status: Int
}

/// The muxdeck cloud account API. A device token (kept in the Keychain) is
/// the credential of record; each refresh trades it for a short session.
enum Cloud {
    static let base = URL(string: "https://cloud.muxdeck.app")!
    static let signInURL = URL(string: "https://cloud.muxdeck.app/?app=1")!

    static func data(_ method: String, _ path: String, session: String? = nil, body: [String: String]? = nil) async throws -> Data {
        var req = URLRequest(url: base.appendingPathComponent(path))
        req.httpMethod = method
        req.timeoutInterval = 20
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let session { req.setValue("Bearer " + session, forHTTPHeaderField: "Authorization") }
        if let body { req.httpBody = try JSONSerialization.data(withJSONObject: body) }
        let (data, res) = try await URLSession.shared.data(for: req)
        let status = (res as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw CloudError(status: status) }
        return data
    }

    static func get<T: Decodable>(_ path: String, session: String) async throws -> T {
        try JSONDecoder().decode(T.self, from: try await data("GET", path, session: session))
    }

    static func session(token: String) async throws -> String {
        struct Reply: Decodable { let session: String }
        let d = try await data("POST", "/api/session", body: ["token": token])
        return try JSONDecoder().decode(Reply.self, from: d).session
    }
}

enum Keychain {
    private static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "com.josecarlosrivas.muxdeck",
        kSecAttrAccount as String: "device-token",
    ]

    static var token: String? {
        get {
            var q = query
            q[kSecReturnData as String] = true
            var out: AnyObject?
            guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
            return String(data: d, encoding: .utf8)
        }
        set {
            SecItemDelete(query as CFDictionary)
            guard let newValue else { return }
            var q = query
            q[kSecValueData as String] = Data(newValue.utf8)
            q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            SecItemAdd(q as CFDictionary, nil)
        }
    }
}
