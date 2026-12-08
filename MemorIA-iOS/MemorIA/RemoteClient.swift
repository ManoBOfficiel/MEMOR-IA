import CryptoKit
import Foundation
import Security

enum RemoteFailure: Error {
    case notConfigured
    case transport
    case schemaMissing
    case rejected(String)

    func french(auth: Bool) -> String {
        switch self {
        case .notConfigured, .schemaMissing:
            return "Cette partie arrive bientôt."
        case .transport:
            return auth
                ? "La connexion n'a pas abouti. Réessaie dans un instant."
                : "L'envoi n'a pas abouti. Réessaie."
        case .rejected(let message):
            return message
        }
    }
}

struct UserProfile: Equatable, Sendable {
    var id: String
    var displayName: String
    var role: String
    var termsAcceptedAt: Date?
    var termsVersion: String?
    var isVerified: Bool = false

    var acceptedTerms: Bool {
        termsAcceptedAt != nil && termsVersion == AppConfig.termsVersion
    }

    var isModerator: Bool { role == "moderator" }
}

struct ForumReply: Identifiable, Equatable, Sendable {
    var id: String
    var body: String
    var createdAt: Date
    var authorID: String
    var status: String
    var authorName: String
    var authorVerified: Bool = false
}

struct ForumPost: Identifiable, Equatable, Sendable {
    var id: String
    var body: String
    var createdAt: Date
    var authorID: String
    var status: String
    var authorName: String
    var authorVerified: Bool = false
    var replies: [ForumReply]
}

struct SharedTestimony: Identifiable, Equatable, Sendable {
    var id: String
    var title: String
    var body: String
    var category: String
    var authorID: String
    var authorName: String
    var authorVerified: Bool = false
    var status: String
    var createdAt: Date
    var occurredOn: String?
}

enum SharedTable {
    static let post = "post"
    static let reply = "reply"
    static let testimony = "testimonies"
    static let liveComment = "live_comment"
    static let privateMessage = "private_message"
    static let departedName = "Membre parti"

    static func name(for kind: String) -> String {
        switch kind {
        case reply: return "replies"
        case testimony: return "testimonies"
        case liveComment: return "live_comments"
        case privateMessage: return "private_messages"
        default: return "posts"
        }
    }
}

struct BlockRow: Identifiable, Equatable, Sendable {
    var id: String { blockedID }
    var blockedID: String
    var displayName: String
}

struct ReportRow: Identifiable, Equatable, Sendable {
    var id: String
    var targetType: String
    var targetID: String
    var reason: String
    var createdAt: Date
}

struct SuspensionRow: Identifiable, Equatable, Sendable {
    var id: String { userID }
    var userID: String
    var displayName: String
    var reason: String
}

struct MemoriaReply: Sendable {
    var ok: Bool
    var reply: String
    var crisis: Bool
    var code: String
}

actor RemoteClient {
    private var baseURL: URL?
    private var anonKey = ""
    private var session: StoredSession?
    private var isRefreshing = false
    private var refreshWaiters: [CheckedContinuation<String, Error>] = []

    func prepare(url: URL, anonKey: String) {
        self.baseURL = url
        self.anonKey = anonKey
        if session == nil {
            session = SessionVault.load()
        }
    }

    func current() -> StoredSession? { session }

    func signIn(email: String, password: String) async throws -> StoredSession {
        let (data, status) = try await call(
            method: "POST",
            path: "/auth/v1/token",
            query: [URLQueryItem(name: "grant_type", value: "password")],
            body: ["email": email, "password": password],
            token: nil
        )
        if !(200...299).contains(status) {
            throw RemoteFailure.rejected(RemoteMessages.auth(data: data))
        }
        return try parseSession(from: data)
    }

    func signUp(email: String, password: String, displayName: String) async throws -> StoredSession? {
        let (data, status) = try await call(
            method: "POST",
            path: "/auth/v1/signup",
            body: [
                "email": email,
                "password": password,
                "data": ["display_name": displayName]
            ],
            token: nil
        )
        if !(200...299).contains(status) {
            throw RemoteFailure.rejected(RemoteMessages.auth(data: data))
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              json["access_token"] is String else {
            return nil
        }
        return try parseSession(from: data)
    }

    func sendMagicLink(email: String, displayName: String?) async throws {
        let verifier = PKCE.verifier()
        KeychainStore.set(Data(verifier.utf8), account: PKCE.account)
        var body: [String: Any] = [
            "email": email,
            "create_user": true,
            "code_challenge": PKCE.challenge(for: verifier),
            "code_challenge_method": "s256"
        ]
        if let displayName, !displayName.isEmpty {
            body["data"] = ["display_name": displayName]
        }
        let (data, status) = try await call(
            method: "POST",
            path: "/auth/v1/otp",
            query: [URLQueryItem(name: "redirect_to", value: AppConfig.redirectURL)],
            body: body,
            token: nil
        )
        if !(200...299).contains(status) {
            throw RemoteFailure.rejected(RemoteMessages.auth(data: data))
        }
    }

    func completeCallback(_ url: URL) async throws -> StoredSession {
        let params = URLAuth.parameters(url)
        if let access = params["access_token"], let refresh = params["refresh_token"] {
            let expires = Double(params["expires_in"] ?? "") ?? 3600
            let userID = JWT.subject(access) ?? ""
            if userID.isEmpty { throw RemoteFailure.transport }
            let stored = StoredSession(
                accessToken: access,
                refreshToken: refresh,
                expiresAt: Date().addingTimeInterval(expires),
                userID: userID,
                email: params["email"] ?? "",
                displayNameHint: nil
            )
            session = stored
            SessionVault.save(stored)
            return stored
        }
        guard let code = params["code"], !code.isEmpty else {
            throw RemoteFailure.rejected("La connexion n'a pas abouti. Réessaie dans un instant.")
        }
        guard let verifierData = KeychainStore.data(account: PKCE.account),
              let verifier = String(data: verifierData, encoding: .utf8), !verifier.isEmpty else {
            throw RemoteFailure.rejected("Ce lien n'est plus valable. Demande-en un nouveau.")
        }
        let (data, status) = try await call(
            method: "POST",
            path: "/auth/v1/token",
            query: [URLQueryItem(name: "grant_type", value: "pkce")],
            body: ["auth_code": code, "code_verifier": verifier],
            token: nil
        )
        KeychainStore.remove(account: PKCE.account)
        if !(200...299).contains(status) {
            throw RemoteFailure.rejected(RemoteMessages.auth(data: data))
        }
        return try parseSession(from: data)
    }

    func signOut() async {
        if let session {
            _ = try? await call(
                method: "POST",
                path: "/auth/v1/logout",
                body: ["scope": "local"],
                token: session.accessToken
            )
        }
        session = nil
        SessionVault.clear()
        KeychainStore.remove(account: PKCE.account)
    }

    func ensureProfile() async throws -> UserProfile {
        guard let session else { throw RemoteFailure.rejected("Reconnecte-toi.") }
        if let existing = try await loadProfile(id: session.userID) { return existing }
        let hint = session.displayNameHint?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let name = hint.count >= 2 ? String(hint.prefix(40)) : "Membre"
        _ = try await rest(
            method: "POST",
            table: "profiles",
            query: [URLQueryItem(name: "on_conflict", value: "id")],
            body: ["id": session.userID, "display_name": name],
            prefer: "resolution=ignore-duplicates,return=minimal"
        )
        if let existing = try await loadProfile(id: session.userID) { return existing }
        throw RemoteFailure.transport
    }

    func loadProfile(id: String) async throws -> UserProfile? {
        let columns = [
            "id,display_name,role,terms_accepted_at,terms_version,is_verified",
            "id,display_name,role,terms_accepted_at,terms_version",
            "id,display_name,terms_accepted_at,terms_version"
        ]
        var lastError: Error = RemoteFailure.transport
        for select in columns {
            do {
                let data = try await rest(
                    method: "GET",
                    table: "profiles",
                    query: [
                        URLQueryItem(name: "select", value: select),
                        URLQueryItem(name: "id", value: "eq.\(id)"),
                        URLQueryItem(name: "limit", value: "1")
                    ]
                )
                return try RemoteJSON.rows(data).compactMap(RemoteJSON.profile).first
            } catch RemoteFailure.schemaMissing {
                lastError = RemoteFailure.schemaMissing
                continue
            }
        }
        throw lastError
    }

    func loadIsAdmin() async -> Bool {
        guard let session else { return false }
        do {
            let data = try await rest(
                method: "GET",
                table: "moderators",
                query: [
                    URLQueryItem(name: "select", value: "is_admin"),
                    URLQueryItem(name: "user_id", value: "eq.\(session.userID)"),
                    URLQueryItem(name: "limit", value: "1")
                ]
            )
            let rows = try RemoteJSON.rows(data)
            return RemoteJSON.flag(rows.first?["is_admin"])
        } catch {
            return false
        }
    }

    func loadIsModerator(profileRole: String?) async -> Bool {
        guard let session else { return profileRole == "moderator" }
        do {
            let data = try await rest(
                method: "GET",
                table: "moderators",
                query: [
                    URLQueryItem(name: "select", value: "user_id"),
                    URLQueryItem(name: "user_id", value: "eq.\(session.userID)"),
                    URLQueryItem(name: "limit", value: "1")
                ]
            )
            return try !RemoteJSON.rows(data).isEmpty
        } catch RemoteFailure.schemaMissing {
            return profileRole == "moderator"
        } catch {
            return profileRole == "moderator"
        }
    }

    func loadForum(moderator: Bool) async throws -> [ForumPost] {
        guard let session else { throw RemoteFailure.rejected("Reconnecte-toi.") }
        let filter = moderator
            ? "(moderation_status.eq.visible,moderation_status.eq.hidden,moderation_status.eq.removed)"
            : "(moderation_status.eq.visible,author_id.eq.\(session.userID))"
        let base = "id,body,created_at,author_id,moderation_status,author:profiles!posts_author_id_fkey(display_name),replies(id,body,created_at,author_id,moderation_status,author:profiles!replies_author_id_fkey(display_name))"
        let withBadge = base.replacingOccurrences(of: "display_name)", with: "display_name,is_verified)")
        let rows = try await rowsTrying(table: "posts", selects: [withBadge, base], extra: [
            URLQueryItem(name: "or", value: filter),
            URLQueryItem(name: "order", value: "created_at.desc"),
            URLQueryItem(name: "limit", value: "200")
        ])
        return rows.compactMap(RemoteJSON.post)
    }

    func loadSharedTestimonies(moderator: Bool) async throws -> [SharedTestimony] {
        guard let session else { throw RemoteFailure.rejected("Reconnecte-toi.") }
        let filter = moderator
            ? "(moderation_status.eq.visible,moderation_status.eq.hidden,moderation_status.eq.removed)"
            : "(moderation_status.eq.visible,author_id.eq.\(session.userID))"
        let withBadge = "id,title,body,category,author_id,moderation_status,created_at,experience_date,author:profiles!testimonies_author_id_fkey(display_name,is_verified)"
        let base = withBadge.replacingOccurrences(of: ",is_verified", with: "")
        let rows = try await rowsTrying(table: "testimonies", selects: [withBadge, base], extra: [
            URLQueryItem(name: "or", value: filter),
            URLQueryItem(name: "order", value: "created_at.desc"),
            URLQueryItem(name: "limit", value: "200")
        ])
        return RemoteJSON.sharedTestimonies(rows)
    }

    func loadBlocks() async throws -> [BlockRow] {
        guard let session else { return [] }
        let data = try await rest(
            method: "GET",
            table: "blocks",
            query: [
                URLQueryItem(name: "select", value: "blocked_id,created_at,blocked:profiles!blocks_blocked_id_fkey(display_name)"),
                URLQueryItem(name: "blocker_id", value: "eq.\(session.userID)")
            ]
        )
        return try RemoteJSON.blocks(from: data)
    }

    func loadReports() async throws -> [ReportRow] {
        let data = try await rest(
            method: "GET",
            table: "reports",
            query: [
                URLQueryItem(name: "select", value: "id,target_type,target_id,reason,created_at,reporter_id"),
                URLQueryItem(name: "order", value: "created_at.desc"),
                URLQueryItem(name: "limit", value: "100")
            ]
        )
        return try RemoteJSON.reports(from: data)
    }

    func acceptTerms() async throws {
        guard let session else { throw RemoteFailure.rejected("Reconnecte-toi.") }
        _ = try await rest(
            method: "PATCH",
            table: "profiles",
            query: [URLQueryItem(name: "id", value: "eq.\(session.userID)")],
            body: [
                "terms_accepted_at": APIDate.string(Date()),
                "terms_version": AppConfig.termsVersion
            ],
            prefer: "return=minimal"
        )
    }

    func updateDisplayName(_ name: String) async throws {
        guard let session else { throw RemoteFailure.rejected("Reconnecte-toi.") }
        _ = try await rest(
            method: "PATCH",
            table: "profiles",
            query: [URLQueryItem(name: "id", value: "eq.\(session.userID)")],
            body: ["display_name": name],
            prefer: "return=minimal"
        )
    }

    func publishPost(body: String) async throws {
        guard let session else { throw RemoteFailure.rejected("Reconnecte-toi.") }
        _ = try await rest(
            method: "POST",
            table: "posts",
            body: ["author_id": session.userID, "body": body, "moderation_status": "visible"],
            prefer: "return=minimal"
        )
    }

    func publishReply(postID: String, body: String) async throws {
        guard let session else { throw RemoteFailure.rejected("Reconnecte-toi.") }
        _ = try await rest(
            method: "POST",
            table: "replies",
            body: ["author_id": session.userID, "post_id": postID, "body": body, "moderation_status": "visible"],
            prefer: "return=minimal"
        )
    }

    func publishSharedTestimony(title: String, body: String, category: String, occurredOn: String?) async throws {
        guard let session else { throw RemoteFailure.rejected("Reconnecte-toi.") }
        var payload: [String: Any] = [
            "author_id": session.userID,
            "title": title,
            "body": body,
            "category": category,
            "moderation_status": "visible"
        ]
        if let occurredOn, !occurredOn.isEmpty {
            payload["experience_date"] = occurredOn
        }
        _ = try await rest(
            method: "POST",
            table: "testimonies",
            body: payload,
            prefer: "return=minimal"
        )
    }

    func setStatus(kind: String, id: String, status: String) async throws {
        _ = try await rest(
            method: "PATCH",
            table: SharedTable.name(for: kind),
            query: [URLQueryItem(name: "id", value: "eq.\(id)")],
            body: ["moderation_status": status],
            prefer: "return=minimal"
        )
    }

    func report(kind: String, targetID: String, reason: String) async throws {
        guard let session else { throw RemoteFailure.rejected("Reconnecte-toi.") }
        _ = try await rest(
            method: "POST",
            table: "reports",
            body: [
                "reporter_id": session.userID,
                "target_type": kind,
                "target_id": targetID,
                "reason": reason
            ],
            prefer: "return=minimal"
        )
    }

    func block(userID: String) async throws {
        guard let session else { throw RemoteFailure.rejected("Reconnecte-toi.") }
        _ = try await rest(
            method: "POST",
            table: "blocks",
            body: ["blocker_id": session.userID, "blocked_id": userID],
            prefer: "return=minimal"
        )
    }

    func unblock(userID: String) async throws {
        guard let session else { throw RemoteFailure.rejected("Reconnecte-toi.") }
        _ = try await rest(
            method: "DELETE",
            table: "blocks",
            query: [
                URLQueryItem(name: "blocker_id", value: "eq.\(session.userID)"),
                URLQueryItem(name: "blocked_id", value: "eq.\(userID)")
            ],
            prefer: "return=minimal"
        )
    }

    func deleteAccount(mode: String) async throws {
        let token = try await accessToken()
        let (data, status) = try await call(
            method: "POST",
            path: "/rest/v1/rpc/delete_own_account",
            body: ["mode": mode == "delete" ? "delete" : "anonymize"],
            token: token
        )
        if !(200...299).contains(status) {
            let json = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
            let code = json["code"] as? String ?? ""
            if code == "PGRST202" || status == 404 || RemoteMessages.isMissingSchema(data) {
                throw RemoteFailure.schemaMissing
            }
            throw RemoteFailure.rejected(RemoteMessages.write(data: data))
        }
        session = nil
        SessionVault.clear()
    }

    func sendChat(messages: [[String: String]]) async -> MemoriaReply {
        do {
            let token = try await accessToken()
            let (data, status) = try await call(
                method: "POST",
                path: "/functions/v1/memoria-chat",
                body: ["messages": messages],
                token: token
            )
            let json = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
            if (200...299).contains(status), let reply = json["reply"] as? String, !reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return MemoriaReply(ok: true, reply: reply, crisis: json["crisis"] as? Bool ?? false, code: "ok")
            }
            let code = json["error"] as? String ?? ""
            if code == "ai_unconfigured" || status == 503 {
                return MemoriaReply(ok: false, reply: "", crisis: false, code: "unconfigured")
            }
            if status == 404 {
                return MemoriaReply(ok: false, reply: "", crisis: false, code: "missing")
            }
            if code == "auth" || status == 401 {
                return MemoriaReply(ok: false, reply: "", crisis: false, code: "auth")
            }
            return MemoriaReply(ok: false, reply: "", crisis: false, code: "unavailable")
        } catch {
            return MemoriaReply(ok: false, reply: "", crisis: false, code: "transport")
        }
    }

    func rowsTrying(table: String, selects: [String], extra: [URLQueryItem], anon: Bool = false) async throws -> [[String: Any]] {
        var last: Error = RemoteFailure.schemaMissing
        for select in selects {
            do {
                let data = try await rest(
                    method: "GET",
                    table: table,
                    query: [URLQueryItem(name: "select", value: select)] + extra,
                    anon: anon
                )
                return try RemoteJSON.rows(data)
            } catch {
                last = error
                if case RemoteFailure.schemaMissing = error { continue }
                if case RemoteFailure.rejected = error { continue }
                throw error
            }
        }
        throw last
    }

    func rest(
        method: String,
        table: String,
        query: [URLQueryItem] = [],
        body: Any? = nil,
        prefer: String? = nil,
        anon: Bool = false
    ) async throws -> Data {
        let token: String?
        if anon && session == nil {
            token = nil
        } else {
            token = try await accessToken()
        }
        let (data, status) = try await call(
            method: method,
            path: "/rest/v1/\(table)",
            query: query,
            body: body,
            token: token,
            prefer: prefer
        )
        if !(200...299).contains(status) {
            if RemoteMessages.isMissingSchema(data) {
                throw RemoteFailure.schemaMissing
            }
            throw RemoteFailure.rejected(RemoteMessages.write(data: data))
        }
        return data
    }

    private func accessToken() async throws -> String {
        guard let session else {
            throw RemoteFailure.rejected("Reconnecte-toi.")
        }
        if session.expiresAt.timeIntervalSinceNow > 60 {
            return session.accessToken
        }
        if isRefreshing {
            return try await withCheckedThrowingContinuation { continuation in
                refreshWaiters.append(continuation)
            }
        }
        isRefreshing = true
        do {
            let token = try await performRefresh()
            isRefreshing = false
            let waiters = refreshWaiters
            refreshWaiters.removeAll()
            for waiter in waiters {
                waiter.resume(returning: token)
            }
            return token
        } catch {
            isRefreshing = false
            let waiters = refreshWaiters
            refreshWaiters.removeAll()
            for waiter in waiters {
                waiter.resume(throwing: error)
            }
            throw error
        }
    }

    private func performRefresh() async throws -> String {
        guard let current = session else {
            throw RemoteFailure.rejected("La session a expiré. Reconnecte-toi.")
        }
        let (data, status) = try await call(
            method: "POST",
            path: "/auth/v1/token",
            query: [URLQueryItem(name: "grant_type", value: "refresh_token")],
            body: ["refresh_token": current.refreshToken],
            token: nil
        )
        if !(200...299).contains(status) {
            session = nil
            SessionVault.clear()
            throw RemoteFailure.rejected("La session a expiré. Reconnecte-toi.")
        }
        return try parseSession(from: data).accessToken
    }

    @discardableResult
    private func parseSession(from data: Data) throws -> StoredSession {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let access = json["access_token"] as? String,
              let refresh = json["refresh_token"] as? String else {
            throw RemoteFailure.rejected("La connexion n'a pas abouti. Réessaie dans un instant.")
        }
        let expiresIn: Double
        if let number = json["expires_in"] as? Double {
            expiresIn = number
        } else if let number = json["expires_in"] as? Int {
            expiresIn = Double(number)
        } else {
            expiresIn = 3600
        }
        let user = json["user"] as? [String: Any]
        let userID = (user?["id"] as? String) ?? JWT.subject(access) ?? ""
        if userID.isEmpty { throw RemoteFailure.transport }
        let meta = user?["user_metadata"] as? [String: Any]
        let stored = StoredSession(
            accessToken: access,
            refreshToken: refresh,
            expiresAt: Date().addingTimeInterval(expiresIn),
            userID: userID,
            email: user?["email"] as? String ?? "",
            displayNameHint: meta?["display_name"] as? String
        )
        session = stored
        SessionVault.save(stored)
        return stored
    }

    private func call(
        method: String,
        path: String,
        query: [URLQueryItem] = [],
        body: Any? = nil,
        token: String?,
        prefer: String? = nil
    ) async throws -> (Data, Int) {
        guard let baseURL, !anonKey.isEmpty else { throw RemoteFailure.notConfigured }
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            throw RemoteFailure.notConfigured
        }
        let basePath = components.path.hasSuffix("/") ? String(components.path.dropLast()) : components.path
        components.path = basePath + path
        if !query.isEmpty {
            components.queryItems = query
        }
        guard let url = components.url else { throw RemoteFailure.transport }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 30
        request.setValue(anonKey, forHTTPHeaderField: "apikey")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(token ?? anonKey)", forHTTPHeaderField: "Authorization")
        if let prefer {
            request.setValue(prefer, forHTTPHeaderField: "Prefer")
        }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            do {
                request.httpBody = try JSONSerialization.data(withJSONObject: body)
            } catch {
                throw RemoteFailure.transport
            }
        }
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw RemoteFailure.transport }
            return (data, http.statusCode)
        } catch let failure as RemoteFailure {
            throw failure
        } catch {
            throw RemoteFailure.transport
        }
    }
}

private enum PKCE {
    static let account = "pkce-verifier"

    static func verifier() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        if status != errSecSuccess {
            for index in bytes.indices {
                bytes[index] = UInt8.random(in: .min ... .max)
            }
        }
        return base64URL(Data(bytes))
    }

    static func challenge(for verifier: String) -> String {
        let digest = SHA256.hash(data: Data(verifier.utf8))
        return base64URL(Data(digest))
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

private enum JWT {
    static func subject(_ token: String) -> String? {
        AppConfig.jwtPayload(token)?["sub"] as? String
    }
}

private enum URLAuth {
    static func parameters(_ url: URL) -> [String: String] {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return [:] }
        var items: [String: String] = [:]
        for item in components.queryItems ?? [] {
            if let value = item.value {
                items[item.name] = value
            }
        }
        guard let fragment = components.fragment else { return items }
        for pair in fragment.split(separator: "&") {
            let parts = pair.split(separator: "=", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { continue }
            let name = parts[0].removingPercentEncoding ?? parts[0]
            let value = parts[1].removingPercentEncoding ?? parts[1]
            items[name] = value
        }
        return items
    }
}

enum RemoteMessages {
    static func auth(data: Data) -> String {
        let json = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        let code = string(json["error_code"]) ?? string(json["code"]) ?? string(json["error"]) ?? ""
        let msg = [
            string(json["msg"]),
            string(json["message"]),
            string(json["error_description"])
        ].compactMap { $0 }.joined(separator: " ")
        let combined = "\(code) \(msg)"
        if code == "invalid_credentials" || combined.range(of: "invalid login", options: .caseInsensitive) != nil {
            return "E-mail ou mot de passe incorrect."
        }
        if code == "email_not_confirmed" || combined.range(of: "not confirmed", options: .caseInsensitive) != nil {
            return "Confirme d'abord l'e-mail reçu, puis reviens te connecter."
        }
        if code == "user_already_exists" || combined.range(of: "already registered", options: .caseInsensitive) != nil {
            return "Un compte existe déjà avec cet e-mail. Connecte-toi ou demande un lien magique."
        }
        if code == "over_email_send_rate_limit" || combined.range(of: "rate limit", options: .caseInsensitive) != nil {
            return "Trop de tentatives. Réessaie dans quelques minutes."
        }
        if code == "weak_password" || combined.range(of: "password", options: .caseInsensitive) != nil {
            return "Choisis un mot de passe d'au moins 8 caractères."
        }
        if combined.range(of: "redirect", options: .caseInsensitive) != nil {
            return "L'adresse de retour n'est pas autorisée dans Supabase. Ajoute memoria://auth-callback dans Authentication, puis URL Configuration."
        }
        return "La connexion n'a pas abouti. Réessaie dans un instant."
    }

    static func write(data: Data) -> String {
        let json = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        let msg = [
            string(json["message"]),
            string(json["details"]),
            string(json["error"]),
            string(json["hint"]),
            string(json["code"])
        ].compactMap { $0 }.joined(separator: " ")
        if msg.range(of: "contenu interdit|nom refus", options: [.regularExpression, .caseInsensitive]) != nil {
            return "Ce message contient un mot qui n'est pas accepté ici."
        }
        if msg.range(of: "trop de messages", options: .caseInsensitive) != nil {
            return "Tu as beaucoup écrit. Réessaie un peu plus tard."
        }
        if msg.range(of: "row-level security|42501", options: [.regularExpression, .caseInsensitive]) != nil {
            return "Cette action n'est pas autorisée. Vérifie que tu as accepté les règles du forum."
        }
        if msg.range(of: "duplicate|unique|23505", options: [.regularExpression, .caseInsensitive]) != nil {
            return "C'est déjà fait."
        }
        if msg.range(of: "nom invalide", options: .caseInsensitive) != nil {
            return "Le nom affiché doit contenir entre 2 et 40 caractères."
        }
        if msg.range(of: "message invalide|message vide", options: [.regularExpression, .caseInsensitive]) != nil {
            return "Le message est vide ou trop long."
        }
        if msg.range(of: "action impossible", options: .caseInsensitive) != nil {
            return "Cette action n'est pas possible."
        }
        if msg.range(of: "introuvable", options: .caseInsensitive) != nil {
            return "Ce contenu n'est plus disponible."
        }
        return "L'envoi n'a pas abouti. Réessaie."
    }

    static func isMissingSchema(_ data: Data) -> Bool {
        let json = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        let code = string(json["code"]) ?? ""
        if ["PGRST204", "PGRST205", "42P01", "42703"].contains(code) { return true }
        let msg = [
            string(json["message"]),
            string(json["details"]),
            string(json["hint"]),
            string(json["error"])
        ].compactMap { $0 }.joined(separator: " ").lowercased()
        return msg.contains("schema cache") || msg.contains("does not exist") || msg.contains("could not find")
    }

    private static func string(_ value: Any?) -> String? {
        if let text = value as? String { return text }
        if let number = value as? Int { return String(number) }
        return nil
    }
}

enum RemoteJSON {
    static func rows(_ data: Data) throws -> [[String: Any]] {
        if data.isEmpty { return [] }
        guard let rows = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            throw RemoteFailure.transport
        }
        return rows
    }

    static func profile(_ row: [String: Any]) -> UserProfile? {
        guard let id = row["id"] as? String,
              let name = row["display_name"] as? String else { return nil }
        return UserProfile(
            id: id,
            displayName: name,
            role: row["role"] as? String ?? "member",
            termsAcceptedAt: APIDate.parse(row["terms_accepted_at"] as? String),
            termsVersion: row["terms_version"] as? String,
            isVerified: flag(row["is_verified"])
        )
    }

    static func posts(from data: Data) throws -> [ForumPost] {
        try rows(data).compactMap(Self.post)
    }

    static func post(_ row: [String: Any]) -> ForumPost? {
        guard let id = row["id"] as? String,
              let body = row["body"] as? String,
              let authorID = row["author_id"] as? String,
              let created = APIDate.parse(row["created_at"] as? String) else { return nil }
        let replies = (row["replies"] as? [[String: Any]] ?? []).compactMap(reply).sorted { $0.createdAt < $1.createdAt }
        return ForumPost(
            id: id,
            body: body,
            createdAt: created,
            authorID: authorID,
            status: row["moderation_status"] as? String ?? "visible",
            authorName: displayName(row["author"]) ?? "Membre",
            authorVerified: flag(verifiedValue(row["author"])),
            replies: replies
        )
    }

    static func reply(_ row: [String: Any]) -> ForumReply? {
        guard let id = row["id"] as? String,
              let body = row["body"] as? String,
              let authorID = row["author_id"] as? String,
              let created = APIDate.parse(row["created_at"] as? String) else { return nil }
        return ForumReply(
            id: id,
            body: body,
            createdAt: created,
            authorID: authorID,
            status: row["moderation_status"] as? String ?? "visible",
            authorName: displayName(row["author"]) ?? "Membre",
            authorVerified: flag(verifiedValue(row["author"]))
        )
    }

    static func sharedTestimonies(from data: Data) throws -> [SharedTestimony] {
        try sharedTestimonies(rows(data))
    }

    static func sharedTestimonies(_ list: [[String: Any]]) -> [SharedTestimony] {
        list.compactMap { row in
            guard let id = row["id"] as? String,
                  let title = row["title"] as? String,
                  let body = row["body"] as? String,
                  let category = row["category"] as? String,
                  let authorID = row["author_id"] as? String,
                  let created = APIDate.parse(row["created_at"] as? String) else { return nil }
            return SharedTestimony(
                id: id,
                title: title,
                body: body,
                category: category,
                authorID: authorID,
                authorName: displayName(row["author"]) ?? "Membre",
                authorVerified: flag(verifiedValue(row["author"])),
                status: row["moderation_status"] as? String ?? "visible",
                createdAt: created,
                occurredOn: row["experience_date"] as? String
            )
        }
    }

    static func blocks(from data: Data) throws -> [BlockRow] {
        try rows(data).compactMap { row in
            guard let id = row["blocked_id"] as? String else { return nil }
            return BlockRow(blockedID: id, displayName: displayName(row["blocked"]) ?? "Membre")
        }
    }

    static func reports(from data: Data) throws -> [ReportRow] {
        try rows(data).compactMap { row in
            guard let id = row["id"] as? String,
                  let type = row["target_type"] as? String,
                  let target = row["target_id"] as? String,
                  let reason = row["reason"] as? String,
                  let created = APIDate.parse(row["created_at"] as? String) else { return nil }
            return ReportRow(id: id, targetType: type, targetID: target, reason: reason, createdAt: created)
        }
    }

    static func suspensions(from data: Data) throws -> [SuspensionRow] {
        try rows(data).compactMap { row in
            guard let id = row["user_id"] as? String else { return nil }
            return SuspensionRow(
                userID: id,
                displayName: displayName(row["person"]) ?? "Membre",
                reason: row["reason"] as? String ?? ""
            )
        }
    }

    static func displayName(_ value: Any?) -> String? {
        if let object = value as? [String: Any] {
            return object["display_name"] as? String
        }
        if let list = value as? [[String: Any]] {
            return list.first?["display_name"] as? String
        }
        return nil
    }

    static func verifiedValue(_ value: Any?) -> Any? {
        if let object = value as? [String: Any] { return object["is_verified"] }
        if let list = value as? [[String: Any]] { return list.first?["is_verified"] }
        return nil
    }

    static func flag(_ value: Any?) -> Bool {
        if let bit = value as? Bool { return bit }
        if let number = value as? Int { return number != 0 }
        if let text = value as? String { return text == "true" || text == "t" }
        return false
    }
}
