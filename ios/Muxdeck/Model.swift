import AuthenticationServices
import SwiftUI
import WebKit

struct Machine: Identifiable, Decodable, Hashable {
    let id: String
    let name: String
    let relayName: String?
    let lastSeenAt: String?
    /// Set only by the debug `-deck <url>` launch argument.
    var debugURL: URL? = nil

    private enum CodingKeys: String, CodingKey { case id, name, relayName, lastSeenAt }

    var title: String { name.isEmpty ? (relayName ?? "unnamed") : name }
    var host: String { debugURL?.host ?? relayName.map { $0 + ".muxdeck.app" } ?? "" }
    var url: URL? { debugURL ?? relayName.flatMap { URL(string: "https://\($0).muxdeck.app/") } }

    /// "seen 5m ago", in the account page's wording.
    var seen: String {
        guard var iso = lastSeenAt else { return "never seen" }
        // Drop fractional seconds; the server sends up to nine digits.
        if let r = iso.range(of: #"\.\d+"#, options: .regularExpression) { iso.removeSubrange(r) }
        guard let date = ISO8601DateFormatter().date(from: iso) else { return "" }
        let s = Date().timeIntervalSince(date)
        if s < 90 { return "seen just now" }
        if s < 5400 { return "seen \(Int((s / 60).rounded()))m ago" }
        if s < 129600 { return "seen \(Int((s / 3600).rounded()))h ago" }
        return "seen \(Int((s / 86400).rounded()))d ago"
    }
}

@MainActor
@Observable
final class AppModel {
    var token: String?
    var username = ""
    var machines: [Machine] = []
    var selected: Machine?
    var loading = false
    var problem: String?
    /// Runs on example data, with no account and no network.
    let example: Bool

    private var generation = 0
    private var signIn: SignInSession?

    init() {
        let args = UserDefaults.standard
        example = args.bool(forKey: "example")
        if example {
            username = "example"
            machines = [
                Machine(id: "1", name: "studio", relayName: "curious-meadow", lastSeenAt: nil),
                Machine(id: "2", name: "laptop", relayName: "quiet-harbor", lastSeenAt: nil),
                Machine(id: "3", name: "build box", relayName: "amber-ridge", lastSeenAt: nil),
            ]
            #if DEBUG
            if let s = args.string(forKey: "deck"), let u = URL(string: s) {
                machines[0].debugURL = u
            }
            #endif
            if args.string(forKey: "screen") == "deck" { selected = machines[0] }
        } else {
            token = Keychain.token
        }
    }

    var signedIn: Bool { example || token != nil }

    func startSignIn() {
        let s = SignInSession()
        signIn = s
        s.start { [weak self] url in
            Task { @MainActor in
                if let url { self?.handle(url) }
                self?.signIn = nil
            }
        }
    }

    /// muxdeck://signin#token=mdd_...
    func handle(_ url: URL) {
        guard url.scheme == "muxdeck", url.host == "signin", let f = url.fragment, f.hasPrefix("token=") else { return }
        let t = String(f.dropFirst("token=".count))
        guard !t.isEmpty, t.range(of: "^[A-Za-z0-9_]+$", options: .regularExpression) != nil, t != token else { return }
        Keychain.token = t
        token = t
        Task { await refresh() }
    }

    func refresh() async {
        guard !example, let token else { return }
        generation += 1
        let gen = generation
        loading = true
        defer { if gen == generation { loading = false } }
        do {
            struct Account: Decodable { let username: String }
            let session = try await Cloud.session(token: token)
            async let account: Account = Cloud.get("/api/account", session: session)
            async let list: [Machine]? = Cloud.get("/api/daemons", session: session)
            let (a, l) = try await (account, list)
            guard gen == generation else { return }
            username = a.username
            machines = (l ?? []).filter { $0.relayName != nil }
            problem = nil
            if let s = selected, !machines.contains(where: { $0.id == s.id }) { selected = nil }
        } catch let e as CloudError where e.status == 401 {
            // The device token was revoked: this install is signed out.
            if gen == generation { forget() }
        } catch {
            if gen == generation { problem = "Can't reach muxdeck cloud. Pull down to try again." }
        }
    }

    func signOut() async {
        if !example, let token {
            // Revoke the device token on the server; signing out locally still happens if this fails.
            if let session = try? await Cloud.session(token: token) {
                _ = try? await Cloud.data("POST", "/api/signout", session: session, body: ["token": token])
            }
        }
        forget()
    }

    private func forget() {
        generation += 1
        Keychain.token = nil
        token = nil
        username = ""
        machines = []
        selected = nil
        problem = nil
        // The relay cookies carry the same token.
        WKWebsiteDataStore.default().removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast) {}
    }
}

/// Sign-in runs in the system browser sheet, where the account's passkeys
/// already work; the page hands a device token back through the app's scheme.
final class SignInSession: NSObject, ASWebAuthenticationPresentationContextProviding {
    private var session: ASWebAuthenticationSession?

    func start(_ done: @escaping (URL?) -> Void) {
        let s = ASWebAuthenticationSession(url: Cloud.signInURL, callbackURLScheme: "muxdeck") { url, _ in done(url) }
        s.presentationContextProvider = self
        session = s
        s.start()
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.compactMap(\.keyWindow).first ?? ASPresentationAnchor()
    }
}
