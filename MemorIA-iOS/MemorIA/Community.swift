import SwiftUI
import WebKit

struct PrivateMessage: Identifiable, Equatable, Sendable {
    var id: String
    var senderID: String
    var recipientID: String?
    var parentID: String?
    var kind: String
    var category: String
    var subject: String
    var body: String
    var createdAt: Date
    var readAt: Date?
    var status: String
    var senderName: String
    var senderVerified: Bool

    var unread: Bool { readAt == nil }
}

struct LiveSession: Identifiable, Equatable, Sendable {
    var id: String
    var title: String
    var youtubeURL: String
    var videoID: String?
    var status: String
    var createdAt: Date

    var statusLabel: String {
        switch status {
        case "live": "En direct"
        case "ended": "Replay"
        default: "Annoncé"
        }
    }
}

struct LiveComment: Identifiable, Equatable, Sendable {
    var id: String
    var sessionID: String
    var authorID: String
    var authorName: String
    var authorVerified: Bool
    var body: String
    var status: String
    var createdAt: Date
}

enum YouTubeID {
    static func parse(_ raw: String) -> String? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let plain = sanitize(text), !text.contains("/") && !text.contains(".") { return plain }
        guard let url = URL(string: text), let host = url.host?.lowercased() else { return nil }
        let allowed = [
            "youtube.com", "www.youtube.com", "m.youtube.com",
            "youtu.be", "www.youtu.be",
            "youtube-nocookie.com", "www.youtube-nocookie.com"
        ]
        guard allowed.contains(host) else { return nil }
        if host.contains("youtu.be") {
            return sanitize(url.path.replacingOccurrences(of: "/", with: ""))
        }
        if let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
           let value = items.first(where: { $0.name == "v" })?.value {
            return sanitize(value)
        }
        let parts = url.path.split(separator: "/").map(String.init)
        if let index = parts.firstIndex(where: { $0 == "embed" || $0 == "live" || $0 == "shorts" }),
           index + 1 < parts.count {
            return sanitize(parts[index + 1])
        }
        return nil
    }

    static func embed(_ id: String) -> URL? {
        guard sanitize(id) != nil else { return nil }
        var components = URLComponents()
        components.scheme = "https"
        components.host = "www.youtube-nocookie.com"
        components.path = "/embed/\(id)"
        components.queryItems = [URLQueryItem(name: "playsinline", value: "1")]
        return components.url
    }

    private static func sanitize(_ value: String) -> String? {
        let id = value.split(separator: "&").first.map(String.init) ?? value
        guard id.range(of: "^[A-Za-z0-9_-]{6,20}$", options: .regularExpression) != nil else { return nil }
        return id
    }
}

struct YouTubePlayer: UIViewRepresentable {
    let videoID: String

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        let web = WKWebView(frame: .zero, configuration: configuration)
        web.scrollView.isScrollEnabled = false
        web.isOpaque = false
        web.backgroundColor = .black
        return web
    }

    func updateUIView(_ web: WKWebView, context: Context) {
        guard let url = YouTubeID.embed(videoID) else { return }
        if web.url != url {
            web.load(URLRequest(url: url))
        }
    }
}

struct MemberName: View {
    var name: String
    var verified: Bool
    var font: Font = .body.weight(.bold)

    var body: some View {
        HStack(spacing: 4) {
            Text(name).font(font)
            if verified {
                Image(systemName: "checkmark.seal.fill")
                    .font(.caption)
                    .foregroundStyle(Color(red: 0.12, green: 0.45, blue: 0.95))
                    .accessibilityLabel("Profil vérifié")
            }
        }
    }
}

extension RemoteClient {
    func loadPrivateMessages(moderator: Bool) async throws -> [PrivateMessage] {
        guard let session else { throw RemoteFailure.rejected("Reconnecte-toi.") }
        let full = "id,sender_id,recipient_id,parent_id,kind,category,subject,body,created_at,read_at,moderation_status,sender:profiles!private_messages_sender_id_fkey(display_name,is_verified)"
        let named = full.replacingOccurrences(of: ",is_verified", with: "")
        let plain = "id,sender_id,recipient_id,parent_id,kind,category,subject,body,created_at,read_at,moderation_status"
        var extra = [
            URLQueryItem(name: "order", value: "created_at.asc"),
            URLQueryItem(name: "limit", value: "200")
        ]
        if !moderator {
            extra.append(URLQueryItem(name: "or", value: "(sender_id.eq.\(session.userID),recipient_id.eq.\(session.userID))"))
        }
        let rows = try await rowsTrying(table: "private_messages", selects: [full, named, plain], extra: extra)
        let mine = session.userID
        return rows.compactMap(PrivateMessage.init(row:)).filter { message in
            moderator || message.senderID == mine || message.recipientID == mine
        }
    }

    func sendProposal(category: String, subject: String, body: String) async throws {
        guard let session else { throw RemoteFailure.rejected("Reconnecte-toi.") }
        _ = try await rest(
            method: "POST",
            table: "private_messages",
            body: [
                "sender_id": session.userID,
                "kind": "proposal",
                "category": category,
                "subject": subject,
                "body": body,
                "moderation_status": "visible"
            ],
            prefer: "return=minimal"
        )
    }

    func replyPrivate(parentID: String, recipientID: String, subject: String, body: String) async throws {
        guard let session else { throw RemoteFailure.rejected("Reconnecte-toi.") }
        _ = try await rest(
            method: "POST",
            table: "private_messages",
            body: [
                "sender_id": session.userID,
                "recipient_id": recipientID,
                "parent_id": parentID,
                "kind": "reply",
                "category": "Réponse",
                "subject": subject,
                "body": body,
                "moderation_status": "visible"
            ],
            prefer: "return=minimal"
        )
    }

    func markPrivateRead(_ id: String) async throws {
        _ = try await rest(
            method: "PATCH",
            table: "private_messages",
            query: [URLQueryItem(name: "id", value: "eq.\(id)")],
            body: ["read_at": APIDate.string(Date())],
            prefer: "return=minimal"
        )
    }

    func loadLiveSessions() async throws -> [LiveSession] {
        let rows = try await rowsTrying(
            table: "live_sessions",
            selects: [
                "id,title,youtube_url,youtube_video_id,status,created_at",
                "id,title,youtube_url,status,created_at",
                "id,title,youtube_video_id,status,created_at"
            ],
            extra: [
                URLQueryItem(name: "order", value: "created_at.desc"),
                URLQueryItem(name: "limit", value: "40")
            ]
        )
        return rows.compactMap(LiveSession.init(row:))
    }

    func createLive(title: String, youtubeURL: String, status: String) async throws {
        guard let session else { throw RemoteFailure.rejected("Reconnecte-toi.") }
        let videoID = YouTubeID.parse(youtubeURL) ?? ""
        let payloads: [[String: Any]] = [
            ["title": title, "youtube_url": youtubeURL, "youtube_video_id": videoID, "status": status, "created_by": session.userID],
            ["title": title, "youtube_url": youtubeURL, "youtube_video_id": videoID, "status": status],
            ["title": title, "youtube_url": youtubeURL, "status": status],
            ["title": title, "youtube_video_id": videoID, "status": status]
        ]
        var last: Error = RemoteFailure.schemaMissing
        for payload in payloads {
            do {
                _ = try await rest(method: "POST", table: "live_sessions", body: payload, prefer: "return=minimal")
                return
            } catch {
                last = error
                if case RemoteFailure.schemaMissing = error { continue }
                if case RemoteFailure.rejected = error { continue }
                throw error
            }
        }
        throw last
    }

    func loadLiveComments(sessionID: String) async throws -> [LiveComment] {
        let full = "id,live_session_id,author_id,body,moderation_status,created_at,author:profiles!live_comments_author_id_fkey(display_name,is_verified)"
        let named = full.replacingOccurrences(of: ",is_verified", with: "")
        let plain = "id,live_session_id,author_id,body,moderation_status,created_at"
        let rows = try await rowsTrying(table: "live_comments", selects: [full, named, plain], extra: [
            URLQueryItem(name: "live_session_id", value: "eq.\(sessionID)"),
            URLQueryItem(name: "order", value: "created_at.asc"),
            URLQueryItem(name: "limit", value: "300")
        ])
        return rows.compactMap(LiveComment.init(row:))
    }

    func postLiveComment(sessionID: String, body: String) async throws {
        guard let session else { throw RemoteFailure.rejected("Reconnecte-toi.") }
        _ = try await rest(
            method: "POST",
            table: "live_comments",
            body: [
                "live_session_id": sessionID,
                "author_id": session.userID,
                "body": body,
                "moderation_status": "visible"
            ],
            prefer: "return=minimal"
        )
    }

    func sendHeart(sessionID: String) async throws {
        guard let session else { throw RemoteFailure.rejected("Reconnecte-toi.") }
        _ = try await rest(
            method: "POST",
            table: "live_reactions",
            body: [
                "live_session_id": sessionID,
                "user_id": session.userID,
                "kind": "heart"
            ],
            prefer: "return=minimal"
        )
    }

    func heartCount(sessionID: String) async throws -> Int {
        let rows = try await rowsTrying(table: "live_reactions", selects: ["id"], extra: [
            URLQueryItem(name: "live_session_id", value: "eq.\(sessionID)"),
            URLQueryItem(name: "kind", value: "eq.heart"),
            URLQueryItem(name: "limit", value: "1000")
        ])
        return rows.count
    }

    func isLiked(sessionID: String) async throws -> Bool {
        guard let session else { return false }
        let rows = try await rowsTrying(table: "live_reactions", selects: ["id"], extra: [
            URLQueryItem(name: "live_session_id", value: "eq.\(sessionID)"),
            URLQueryItem(name: "user_id", value: "eq.\(session.userID)"),
            URLQueryItem(name: "kind", value: "eq.like"),
            URLQueryItem(name: "limit", value: "1")
        ])
        return !rows.isEmpty
    }

    func toggleLike(sessionID: String) async throws -> Bool {
        guard let session else { throw RemoteFailure.rejected("Reconnecte-toi.") }
        let existing = try await rowsTrying(table: "live_reactions", selects: ["id"], extra: [
            URLQueryItem(name: "live_session_id", value: "eq.\(sessionID)"),
            URLQueryItem(name: "user_id", value: "eq.\(session.userID)"),
            URLQueryItem(name: "kind", value: "eq.like"),
            URLQueryItem(name: "limit", value: "1")
        ])
        if let id = existing.first?["id"] as? String {
            _ = try await rest(
                method: "DELETE",
                table: "live_reactions",
                query: [URLQueryItem(name: "id", value: "eq.\(id)")],
                prefer: "return=minimal"
            )
            return false
        }
        _ = try await rest(
            method: "POST",
            table: "live_reactions",
            body: [
                "live_session_id": sessionID,
                "user_id": session.userID,
                "kind": "like"
            ],
            prefer: "return=minimal"
        )
        return true
    }
}

extension PrivateMessage {
    init?(row: [String: Any]) {
        guard let id = row["id"] as? String,
              let senderID = row["sender_id"] as? String,
              let body = row["body"] as? String,
              let created = APIDate.parse(row["created_at"] as? String) else { return nil }
        self.id = id
        self.senderID = senderID
        self.recipientID = row["recipient_id"] as? String
        self.parentID = row["parent_id"] as? String
        self.kind = row["kind"] as? String ?? "proposal"
        self.category = row["category"] as? String ?? ""
        self.subject = row["subject"] as? String ?? ""
        self.body = body
        self.createdAt = created
        self.readAt = APIDate.parse(row["read_at"] as? String)
        self.status = row["moderation_status"] as? String ?? "visible"
        self.senderName = RemoteJSON.displayName(row["sender"]) ?? "Membre"
        self.senderVerified = RemoteJSON.flag(RemoteJSON.verifiedValue(row["sender"]))
    }
}

extension LiveSession {
    init?(row: [String: Any]) {
        guard let id = row["id"] as? String,
              let title = row["title"] as? String,
              let created = APIDate.parse(row["created_at"] as? String) else { return nil }
        let url = row["youtube_url"] as? String ?? ""
        let stored = row["youtube_video_id"] as? String
        self.id = id
        self.title = title
        self.youtubeURL = url
        self.videoID = YouTubeID.parse(stored ?? "") ?? YouTubeID.parse(url)
        self.status = row["status"] as? String ?? "scheduled"
        self.createdAt = created
    }
}

extension LiveComment {
    init?(row: [String: Any]) {
        guard let id = row["id"] as? String,
              let sessionID = row["live_session_id"] as? String,
              let authorID = row["author_id"] as? String,
              let body = row["body"] as? String,
              let created = APIDate.parse(row["created_at"] as? String) else { return nil }
        self.id = id
        self.sessionID = sessionID
        self.authorID = authorID
        self.authorName = RemoteJSON.displayName(row["author"]) ?? "Membre"
        self.authorVerified = RemoteJSON.flag(RemoteJSON.verifiedValue(row["author"]))
        self.body = body
        self.status = row["moderation_status"] as? String ?? "visible"
        self.createdAt = created
    }
}

private let proposalCategories = ["Idée", "Question", "Témoignage confidentiel", "Autre"]
private let liveStatuses = [("scheduled", "Annoncé"), ("live", "En direct"), ("ended", "Replay")]

struct PrivateDesk: View {
    @Environment(AppModel.self) private var app
    @Environment(\.colorScheme) private var scheme
    @State private var category = proposalCategories[0]
    @State private var subject = ""
    @State private var bodyText = ""
    @State private var formError = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
        Card {
            Text("Proposition confidentielle")
                .font(.system(size: 22, weight: .semibold, design: .serif))
            Text("Seule l'équipe Memor'ia lit ce message. Les autres membres ne le voient pas. Il est conservé sans date de fin.")
                .font(.subheadline)
                .foregroundStyle(MemoriaTheme.muted(scheme))
            if !app.privateReady {
                Text("Les messages privés arrivent bientôt.")
                    .foregroundStyle(MemoriaTheme.muted(scheme))
            } else if app.suspended {
                Text("La modération a suspendu ton écriture.")
            } else {
                Picker("Catégorie", selection: $category) {
                    ForEach(proposalCategories, id: \.self) { item in
                        Text(item).tag(item)
                    }
                }
                TextField("Sujet", text: $subject).inputChrome()
                MemoriaEditor(text: $bodyText, axisMin: 90)
                if !formError.isEmpty { FormErrorText(message: formError) }
                MemoriaButton(title: "Envoyer à l'équipe", fills: true) {
                    Task {
                        if let error = await app.sendProposal(category: category, subject: subject, body: bodyText) {
                            formError = error
                        } else {
                            formError = ""
                            subject = ""
                            bodyText = ""
                        }
                    }
                }
            }
        }
        if app.privateReady {
            Card {
                Text("Mes messages privés")
                    .font(.system(size: 22, weight: .semibold, design: .serif))
                if mine.isEmpty {
                    Text("Aucune proposition pour le moment.")
                        .foregroundStyle(MemoriaTheme.muted(scheme))
                } else {
                    ForEach(mine) { message in
                        VStack(alignment: .leading, spacing: 4) {
                            MemberName(name: message.senderName, verified: message.senderVerified, font: .subheadline.weight(.bold))
                            Text(message.subject).font(.body.weight(.bold))
                            Text(message.body)
                            Text(French.formatStamp(message.createdAt))
                                .font(.caption)
                                .foregroundStyle(MemoriaTheme.muted(scheme))
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(MemoriaTheme.soft(scheme), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
            }
        }
        }
    }

    private var mine: [PrivateMessage] {
        let userID = app.session?.userID
        return app.privateMessages.filter { message in
            message.senderID == userID || message.recipientID == userID
        }
    }
}

struct PrivateInbox: View {
    @Environment(AppModel.self) private var app
    @Environment(\.colorScheme) private var scheme
    @State private var drafts: [String: String] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Boîte de réception")
                .font(.body.weight(.bold))
            Text("Les propositions des membres, et tes réponses privées. Personne d'autre ne les voit.")
                .font(.subheadline)
                .foregroundStyle(MemoriaTheme.muted(scheme))
            if !app.privateReady {
                Text("Les messages privés arrivent bientôt.")
            } else if app.privateMessages.isEmpty {
                Text("Aucune proposition.")
                    .foregroundStyle(MemoriaTheme.muted(scheme))
            } else {
                ForEach(app.privateMessages) { message in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            MemberName(name: message.senderName, verified: message.senderVerified, font: .subheadline.weight(.bold))
                            if message.senderID != app.session?.userID && message.readAt == nil {
                                Text("Non lu")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(Color(red: 0.12, green: 0.45, blue: 0.95))
                            }
                        }
                        Text("\(message.category) · \(message.subject)").font(.subheadline)
                        Text(message.body)
                        if message.kind == "proposal" {
                            TextField("Réponse privée", text: binding(message.id)).inputChrome()
                            MemoriaButton(title: "Répondre en privé", kind: .secondary) {
                                Task {
                                    await app.replyPrivate(to: message, body: drafts[message.id] ?? "")
                                    drafts[message.id] = ""
                                }
                            }
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(MemoriaTheme.soft(scheme), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .task {
                        if message.readAt == nil && message.senderID != app.session?.userID {
                            await app.markPrivateRead(message.id)
                        }
                    }
                }
            }
        }
    }

    private func binding(_ id: String) -> Binding<String> {
        Binding(get: { drafts[id] ?? "" }, set: { drafts[id] = $0 })
    }
}

struct LiveSpaceView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.colorScheme) private var scheme
    @State private var title = ""
    @State private var youtube = ""
    @State private var status = "scheduled"
    @State private var formError = ""
    @State private var comment = ""
    @State private var bursts: [UUID] = []

    var body: some View {
        MemoriaScreen(eyebrow: "Manuel Balverde", title: "En direct") {
            if app.session == nil {
                LoginPrompt(fromChat: false) { app.open(.account) }
            } else if !app.liveReady {
                Card {
                    Text("Les directs arrivent bientôt.")
                    Text("Ils seront ceux de la chaîne YouTube de Manuel Balverde.")
                        .font(.subheadline)
                        .foregroundStyle(MemoriaTheme.muted(scheme))
                }
            } else {
                if app.isModerator { creator }
                if app.lives.isEmpty {
                    Card(centered: true) {
                        EmptyMark()
                        Text("Aucun direct pour le moment")
                            .font(.system(size: 22, weight: .semibold, design: .serif))
                    }
                } else {
                    ForEach(app.lives) { session in
                        Button {
                            Task { await app.focusLive(session.id) }
                        } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(session.title).font(.body.weight(.bold))
                                    Text(session.statusLabel).font(.subheadline)
                                }
                                Spacer()
                                if app.focusedLiveID == session.id {
                                    Image(systemName: "checkmark")
                                }
                            }
                            .foregroundStyle(MemoriaTheme.ink(scheme))
                        }
                        .buttonStyle(.plain)
                    }
                    if let current = app.lives.first(where: { $0.id == app.focusedLiveID }) ?? app.lives.first {
                        stage(current)
                    }
                }
            }
        }
        .task {
            await app.refreshLiveList()
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                if Task.isCancelled { break }
                await app.refreshLiveList()
            }
        }
    }

    private var creator: some View {
        Card {
            Text("Nouveau direct")
                .font(.system(size: 22, weight: .semibold, design: .serif))
            Text("Colle l'adresse YouTube de la chaîne Manuel Balverde.")
                .font(.subheadline)
                .foregroundStyle(MemoriaTheme.muted(scheme))
            TextField("Titre", text: $title).inputChrome()
            TextField("Adresse YouTube", text: $youtube)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .inputChrome()
            Picker("Statut", selection: $status) {
                ForEach(liveStatuses, id: \.0) { item in
                    Text(item.1).tag(item.0)
                }
            }
            if !formError.isEmpty { FormErrorText(message: formError) }
            MemoriaButton(title: "Publier le direct", fills: true) {
                Task {
                    if let error = await app.createLive(title: title, youtubeURL: youtube, status: status) {
                        formError = error
                    } else {
                        formError = ""
                        title = ""
                        youtube = ""
                    }
                }
            }
        }
    }

    private func stage(_ session: LiveSession) -> some View {
        Card {
            Text(session.title).font(.system(size: 22, weight: .semibold, design: .serif))
            Text(session.statusLabel)
                .font(.subheadline)
                .foregroundStyle(MemoriaTheme.muted(scheme))
            if let videoID = session.videoID {
                YouTubePlayer(videoID: videoID)
                    .frame(height: 210)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else {
                Text("Cette adresse YouTube n'a pas pu être lue.")
            }
            HStack {
                Button {
                    let id = UUID()
                    bursts.append(id)
                    Task {
                        await app.sendHeart(session.id)
                        try? await Task.sleep(nanoseconds: 900_000_000)
                        bursts.removeAll { $0 == id }
                    }
                } label: {
                    Label("\(app.liveHeartCount)", systemImage: "heart.fill")
                }
                .buttonStyle(.plain)
                .overlay(alignment: .top) {
                    ForEach(bursts, id: \.self) { _ in
                        Image(systemName: "heart.fill")
                            .foregroundStyle(.pink)
                            .offset(y: -28)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .animation(.easeOut(duration: 0.7), value: bursts.count)
                Spacer()
                Button {
                    Task { await app.toggleLike(session.id) }
                } label: {
                    Label(app.liveLiked ? "Aimé" : "J'aime", systemImage: app.liveLiked ? "hand.thumbsup.fill" : "hand.thumbsup")
                }
                .buttonStyle(.plain)
            }
            .font(.body.weight(.bold))
            Text("Les cœurs, les j'aime et les commentaires restent, sans date de fin.")
                .font(.caption)
                .foregroundStyle(MemoriaTheme.muted(scheme))
            ForEach(visibleComments) { item in
                VStack(alignment: .leading, spacing: 4) {
                    MemberName(name: item.authorName, verified: item.authorVerified, font: .subheadline.weight(.bold))
                    Text(item.body)
                    SharedItemActions(authorID: item.authorID, kind: SharedTable.liveComment, itemID: item.id, status: item.status)
                }
            }
            if !app.suspended {
                MemoriaEditor(text: $comment, axisMin: 70)
                MemoriaButton(title: "Commenter") {
                    Task {
                        await app.postLiveComment(comment)
                        comment = ""
                    }
                }
            }
        }
    }

    private var visibleComments: [LiveComment] {
        app.liveComments.filter { item in
            let masked = item.status == "hidden" || item.status == "removed"
            if masked && item.authorID != app.session?.userID && !app.isModerator { return false }
            if app.hiddenAuthorIDs.contains(item.authorID) && item.authorID != app.session?.userID && !app.isModerator { return false }
            return true
        }
    }
}
