import Foundation
import Observation
import SwiftData

enum AppTab: String, CaseIterable, Identifiable {
    case home
    case people
    case testimonies
    case chat
    case forum
    case live
    case cinema
    case messe
    case account

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: "Accueil"
        case .people: "Proches"
        case .testimonies: "Témoignages"
        case .chat: "IA"
        case .forum: "Forum"
        case .live: "Direct"
        case .cinema: "Cinéma"
        case .messe: "Messe"
        case .account: "Compte"
        }
    }

    var symbol: String {
        switch self {
        case .home: "house"
        case .people: "heart.fill"
        case .testimonies: "text.book.closed"
        case .chat: "bubble.left"
        case .forum: "bubble.left.and.bubble.right"
        case .live: "video"
        case .cinema: "film"
        case .messe: "building.columns"
        case .account: "person"
        }
    }
}

@MainActor
@Observable
final class AppModel {
    var configStatus: ConfigStatus = .empty
    var session: StoredSession?
    var profile: UserProfile?
    var suspended = false
    var moderator = false
    var admin = false
    var sharedReady = false
    var blocks: [BlockRow] = []
    var posts: [ForumPost] = []
    var sharedTestimonies: [SharedTestimony] = []
    var reports: [ReportRow] = []
    var privateMessages: [PrivateMessage] = []
    var privateReady = false
    var lives: [LiveSession] = []
    var liveReady = false
    var focusedLiveID: String?
    var liveComments: [LiveComment] = []
    var liveHeartCount = 0
    var liveLiked = false
    var films: [CinemaFilm] = []
    var cinemaReady = false
    var remoteError = false
    var chatPending = false
    var toast: String?
    var requestedTab: AppTab?
    var requestedPersonID: UUID?
    var requestNewPerson = false

    private var toastToken = UUID()
    private let client = RemoteClient()

    var termsOK: Bool { profile?.acceptedTerms == true }
    var isModerator: Bool { moderator }
    var isAdmin: Bool { admin }
    var hiddenAuthorIDs: Set<String> { Set(blocks.map(\.blockedID)) }

    func open(_ tab: AppTab) {
        requestedTab = tab
    }

    func showToast(_ message: String) {
        toast = message
        let token = UUID()
        toastToken = token
        Task {
            try? await Task.sleep(nanoseconds: 4_200_000_000)
            if toastToken == token {
                toast = nil
            }
        }
    }

    func boot() async {
        await refreshRemote()
    }

    func refreshRemote() async {
        configStatus = AppConfig.status()
        guard let credentials = AppConfig.credentials else {
            session = nil
            profile = nil
            posts = []
            blocks = []
            reports = []
            sharedTestimonies = []
            privateMessages = []
            privateReady = false
            lives = []
            liveReady = false
            films = []
            cinemaReady = false
            suspended = false
            moderator = false
            admin = false
            sharedReady = false
            remoteError = false
            return
        }
        await client.prepare(url: credentials.url, anonKey: credentials.anonKey)
        guard await client.current() != nil else {
            session = nil
            profile = nil
            posts = []
            blocks = []
            reports = []
            sharedTestimonies = []
            privateMessages = []
            privateReady = false
            lives = []
            liveReady = false
            suspended = false
            moderator = false
            admin = false
            sharedReady = false
            remoteError = false
            await loadCinema()
            return
        }
        do {
            let nextProfile = try await client.ensureProfile()
            profile = nextProfile
            session = await client.current()
            moderator = await client.loadIsModerator(profileRole: nextProfile.role)
            admin = await client.loadIsAdmin()
            suspended = false
            do {
                blocks = try await client.loadBlocks()
                reports = moderator ? try await client.loadReports() : []
                if nextProfile.acceptedTerms {
                    posts = try await client.loadForum(moderator: moderator)
                    do {
                        sharedTestimonies = try await client.loadSharedTestimonies(moderator: moderator)
                    } catch {
                        sharedTestimonies = []
                    }
                } else {
                    posts = []
                    sharedTestimonies = []
                }
                sharedReady = true
            } catch RemoteFailure.schemaMissing {
                blocks = []
                reports = []
                posts = []
                sharedTestimonies = []
                sharedReady = false
            }
            await loadCommunity()
            await loadCinema()
            remoteError = false
        } catch {
            session = await client.current()
            remoteError = true
        }
    }

    func retry() async {
        await refreshRemote()
        showToast(remoteError ? "Le serveur ne répond pas." : "C'est à jour.")
    }

    func handle(url: URL) async {
        guard url.scheme?.lowercased() == "memoria" else { return }
        configStatus = AppConfig.status()
        guard let credentials = AppConfig.credentials else {
            open(.account)
            showToast("La connexion n'est pas encore configurée.")
            return
        }
        await client.prepare(url: credentials.url, anonKey: credentials.anonKey)
        do {
            session = try await client.completeCallback(url)
            open(.account)
            await refreshRemote()
            showToast("Te voilà connecté.")
        } catch {
            open(.account)
            showToast((error as? RemoteFailure)?.french(auth: true) ?? "La connexion n'a pas abouti. Réessaie dans un instant.")
        }
    }

    func signIn(email: String, password: String) async -> String? {
        do {
            session = try await client.signIn(email: email, password: password)
            await refreshRemote()
            showToast("Te voilà connecté.")
            return nil
        } catch {
            return (error as? RemoteFailure)?.french(auth: true) ?? "La connexion n'a pas abouti. Réessaie dans un instant."
        }
    }

    func signUp(email: String, password: String, displayName: String) async -> String? {
        let name = French.cleanLine(displayName, max: 40)
        if name.count < 2 { return "Le nom doit contenir au moins 2 caractères." }
        if Safety.isBlocked(name) { return "Ce nom n'est pas accepté." }
        if password.count < 8 { return "Choisis un mot de passe d'au moins 8 caractères." }
        do {
            if let created = try await client.signUp(email: email, password: password, displayName: name) {
                session = created
                await refreshRemote()
                showToast("Compte créé.")
            } else {
                showToast("Compte créé. Ouvre l'e-mail de confirmation, puis reviens te connecter.")
            }
            return nil
        } catch {
            return (error as? RemoteFailure)?.french(auth: true) ?? "La connexion n'a pas abouti. Réessaie dans un instant."
        }
    }

    func magicLink(email: String, displayName: String?) async -> String? {
        let name = French.cleanLine(displayName ?? "", max: 40)
        if !name.isEmpty && Safety.isBlocked(name) { return "Ce nom n'est pas accepté." }
        do {
            try await client.sendMagicLink(email: email, displayName: name.count >= 2 ? name : nil)
            showToast("Lien envoyé. Ouvre-le sur cet iPhone, puis reviens dans Memor'ia.")
            return nil
        } catch {
            return (error as? RemoteFailure)?.french(auth: true) ?? "La connexion n'a pas abouti. Réessaie dans un instant."
        }
    }

    func signOut() async {
        await client.signOut()
        clearAccountState()
        showToast("Tu es déconnecté.")
    }

    func deleteAccount(mode: String) async -> String? {
        do {
            try await client.deleteAccount(mode: mode)
            clearAccountState()
            if mode == "delete" {
                showToast("Compte supprimé. Tes messages publiés ne sont plus visibles. Tes souvenirs restent sur cet appareil.")
            } else {
                showToast("Compte supprimé. Tes messages restent, signés « \(SharedTable.departedName) ».")
            }
            return nil
        } catch RemoteFailure.schemaMissing {
            return "La suppression du compte n'est pas encore activée sur le serveur."
        } catch {
            return (error as? RemoteFailure)?.french(auth: false) ?? "L'envoi n'a pas abouti. Réessaie."
        }
    }

    func saveDisplayName(_ raw: String) async -> String? {
        let name = French.cleanLine(raw, max: 40)
        if name.count < 2 { return "Le nom doit contenir au moins 2 caractères." }
        if Safety.isBlocked(name) { return "Ce nom n'est pas accepté." }
        do {
            try await client.updateDisplayName(name)
            profile?.displayName = name
            showToast("Nom enregistré.")
            return nil
        } catch {
            return (error as? RemoteFailure)?.french(auth: false) ?? "L'envoi n'a pas abouti. Réessaie."
        }
    }

    func acceptTerms() async -> String? {
        do {
            try await client.acceptTerms()
            await refreshRemote()
            showToast("Merci. Tu peux participer au forum.")
            return nil
        } catch {
            return (error as? RemoteFailure)?.french(auth: false) ?? "L'envoi n'a pas abouti. Réessaie."
        }
    }

    func publishPost(body: String) async -> String? {
        let text = French.cleanText(body, max: 2000)
        if text.isEmpty { return "Le message est vide ou trop long." }
        if Safety.isBlocked(text) { return blockedToast }
        do {
            try await client.publishPost(body: text)
            await refreshRemote()
            showToast("Message publié.")
            return nil
        } catch {
            return (error as? RemoteFailure)?.french(auth: false) ?? "L'envoi n'a pas abouti. Réessaie."
        }
    }

    func publishReply(postID: String, body: String) async -> String? {
        let text = French.cleanText(body, max: 2000)
        if text.isEmpty { return "Le message est vide ou trop long." }
        if Safety.isBlocked(text) { return blockedToast }
        do {
            try await client.publishReply(postID: postID, body: text)
            await refreshRemote()
            showToast("Réponse publiée.")
            return nil
        } catch {
            return (error as? RemoteFailure)?.french(auth: false) ?? "L'envoi n'a pas abouti. Réessaie."
        }
    }

    func removeContent(kind: String, id: String) async {
        await moderate(kind: kind, id: id, status: "removed", author: true)
    }

    func publishSharedTestimony(title: String, text: String, category: String, occurredOn: String?) async -> String? {
        let cleanTitle = French.cleanLine(title, max: 120)
        let cleanBody = French.cleanText(text, max: 4000)
        if cleanTitle.isEmpty || cleanBody.isEmpty { return "Le récit est incomplet." }
        if Safety.isBlocked(cleanTitle) || Safety.isBlocked(cleanBody) { return blockedToast }
        do {
            try await client.publishSharedTestimony(title: cleanTitle, body: cleanBody, category: category, occurredOn: occurredOn)
            await refreshRemote()
            showToast("Récit partagé. Il reste aussi sur cet appareil, sans date de fin.")
            return nil
        } catch RemoteFailure.schemaMissing {
            return "Le partage des témoignages arrive bientôt."
        } catch {
            return (error as? RemoteFailure)?.french(auth: false) ?? "L'envoi n'a pas abouti. Réessaie."
        }
    }

    func sendReport(kind: String, targetID: String, reason: String) async {
        let text = String(reason.prefix(500))
        if Safety.isBlocked(text) {
            showToast(blockedToast)
            return
        }
        do {
            try await client.report(kind: kind, targetID: targetID, reason: text)
            await refreshRemote()
            showToast("Signalement envoyé. Le message reste visible tant qu'un modérateur ne le retire pas.")
        } catch RemoteFailure.schemaMissing {
            showToast("Le signalement arrive bientôt.")
        } catch {
            showToast((error as? RemoteFailure)?.french(auth: false) ?? "L'envoi n'a pas abouti. Réessaie.")
        }
    }

    func block(userID: String) async {
        do {
            try await client.block(userID: userID)
            await refreshRemote()
            showToast("Membre bloqué.")
        } catch {
            showToast((error as? RemoteFailure)?.french(auth: false) ?? "L'envoi n'a pas abouti. Réessaie.")
        }
    }

    func unblock(userID: String) async {
        do {
            try await client.unblock(userID: userID)
            await refreshRemote()
            showToast("Membre débloqué.")
        } catch {
            showToast((error as? RemoteFailure)?.french(auth: false) ?? "L'envoi n'a pas abouti. Réessaie.")
        }
    }

    func moderate(kind: String, id: String, status: String, author: Bool = false) async {
        do {
            try await client.setStatus(kind: kind, id: id, status: status)
            await refreshRemote()
            if author {
                showToast("Ton message n'est plus visible. Il ne s'efface pas tout seul : un modérateur peut encore le rétablir.")
            } else if status == "hidden" {
                showToast("Message masqué.")
            } else if status == "removed" {
                showToast("Message retiré. Il reste dans l'historique de modération.")
            } else {
                showToast("Message rétabli.")
            }
        } catch RemoteFailure.schemaMissing {
            showToast("Cette action arrive bientôt.")
        } catch {
            showToast((error as? RemoteFailure)?.french(auth: false) ?? "L'envoi n'a pas abouti. Réessaie.")
        }
    }

    func sendChat(_ raw: String, context: ModelContext) async {
        let text = French.cleanText(raw, max: 2000)
        if text.isEmpty || chatPending || session == nil { return }
        chatPending = true
        let acute = Safety.isAcuteCrisis(text)
        do {
            _ = try Library.addChat(role: "user", content: text, crisis: acute, context: context)
        } catch {
            chatPending = false
            showToast(LibraryError.saveFailed.errorDescription ?? "L'enregistrement n'a pas abouti.")
            return
        }
        let history = Library.chat(context).suffix(12).map { ["role": $0.role, "content": $0.content] }
        let result = await client.sendChat(messages: history)
        if result.ok {
            var reply = result.reply
            if Safety.mentionsDistress(text) && !reply.contains("3114") {
                reply += "\n\n\(Safety.distressNote)"
            }
            _ = try? Library.addChat(role: "assistant", content: reply, crisis: result.crisis || acute, context: context)
        } else if acute {
            _ = try? Library.addChat(role: "assistant", content: Safety.crisisReply, crisis: true, context: context)
        } else if result.code == "unconfigured" {
            showToast("IA MEMORIA arrive bientôt : la clé du serveur n'est pas encore en place.")
        } else if result.code == "missing" {
            showToast("IA MEMORIA arrive bientôt : la fonction du serveur n'est pas encore publiée.")
        } else if result.code == "transport" {
            showToast(Safety.mentionsDistress(text) ? Safety.distressNote : "La connexion a été interrompue. Réessaie dans un instant.")
        } else if Safety.mentionsDistress(text) {
            showToast("IA MEMORIA n'a pas pu répondre. \(Safety.distressNote)")
        } else {
            showToast("IA MEMORIA n'a pas pu répondre. Réessaie dans un instant.")
        }
        chatPending = false
    }

    func sendProposal(category: String, subject: String, body: String) async -> String? {
        let title = French.cleanLine(subject, max: 140)
        let text = French.cleanText(body, max: 4000)
        let kind = French.cleanLine(category, max: 40)
        if title.isEmpty || text.isEmpty || kind.isEmpty { return "La proposition est incomplète." }
        if Safety.isBlocked(title) || Safety.isBlocked(text) { return blockedToast }
        do {
            try await client.sendProposal(category: kind, subject: title, body: text)
            await loadCommunity()
            showToast("Proposition envoyée à l'équipe. Elle reste, sans date de fin.")
            return nil
        } catch RemoteFailure.schemaMissing {
            return "Les messages privés arrivent bientôt."
        } catch {
            return (error as? RemoteFailure)?.french(auth: false) ?? "L'envoi n'a pas abouti. Réessaie."
        }
    }

    func replyPrivate(to message: PrivateMessage, body: String) async {
        let text = French.cleanText(body, max: 4000)
        if text.isEmpty { showToast("Écris quelques mots."); return }
        if Safety.isBlocked(text) { showToast(blockedToast); return }
        let recipient = message.senderID
        let subject = message.subject.hasPrefix("Re:") ? message.subject : "Re: \(message.subject)"
        guard admin else {
            showToast("Seule l'administration peut répondre en privé.")
            return
        }
        do {
            try await client.replyPrivate(parentID: message.parentID ?? message.id, recipientID: recipient, subject: French.cleanLine(subject, max: 140), body: text)
            await loadCommunity()
            showToast("Réponse privée envoyée. Elle reste, sans date de fin.")
        } catch RemoteFailure.schemaMissing {
            showToast("Les messages privés arrivent bientôt.")
        } catch {
            showToast((error as? RemoteFailure)?.french(auth: false) ?? "L'envoi n'a pas abouti. Réessaie.")
        }
    }

    func markPrivateRead(_ id: String) async {
        guard let index = privateMessages.firstIndex(where: { $0.id == id && $0.readAt == nil }) else { return }
        do {
            try await client.markPrivateRead(id)
            privateMessages[index].readAt = Date()
        } catch {
            return
        }
    }

    func refreshLiveList() async {
        guard session != nil else { return }
        do {
            lives = try await client.loadLiveSessions()
            liveReady = true
            if focusedLiveID == nil { focusedLiveID = lives.first?.id }
            if let id = focusedLiveID { await focusLive(id, quiet: true) }
        } catch RemoteFailure.schemaMissing {
            lives = []
            liveReady = false
        } catch {
            return
        }
    }

    func focusLive(_ id: String, quiet: Bool = false) async {
        focusedLiveID = id
        do {
            liveComments = try await client.loadLiveComments(sessionID: id)
            liveHeartCount = (try? await client.heartCount(sessionID: id)) ?? liveHeartCount
            liveLiked = (try? await client.isLiked(sessionID: id)) ?? liveLiked
        } catch RemoteFailure.schemaMissing {
            liveReady = false
        } catch {
            if !quiet { showToast("Le direct n'a pas pu être actualisé.") }
        }
    }

    func createLive(title: String, youtubeURL: String, status: String) async -> String? {
        let cleanTitle = French.cleanLine(title, max: 140)
        let url = youtubeURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleanTitle.count < 2 || YouTubeID.parse(url) == nil { return "Indique un titre et une adresse YouTube." }
        guard admin else { return "Seule l'administration peut publier un direct." }
        if Safety.isBlocked(cleanTitle) { return blockedToast }
        do {
            try await client.createLive(title: cleanTitle, youtubeURL: url, status: status)
            await refreshLiveList()
            showToast("Direct publié. Il reste, sans date de fin.")
            return nil
        } catch RemoteFailure.schemaMissing {
            return "Les directs arrivent bientôt."
        } catch {
            return (error as? RemoteFailure)?.french(auth: false) ?? "L'envoi n'a pas abouti. Réessaie."
        }
    }

    func sendHeart(_ sessionID: String) async {
        do {
            try await client.sendHeart(sessionID: sessionID)
            if focusedLiveID == sessionID { liveHeartCount += 1 }
        } catch {
            showToast("Le cœur n'a pas pu être envoyé.")
        }
    }

    func toggleLike(_ sessionID: String) async {
        do {
            liveLiked = try await client.toggleLike(sessionID: sessionID)
        } catch {
            showToast("Le j'aime n'a pas pu être enregistré.")
        }
    }

    func postLiveComment(_ raw: String) async {
        guard let id = focusedLiveID else { return }
        let text = French.cleanText(raw, max: 1000)
        if text.isEmpty { return }
        if Safety.isBlocked(text) { showToast(blockedToast); return }
        do {
            try await client.postLiveComment(sessionID: id, body: text)
            await focusLive(id, quiet: true)
        } catch RemoteFailure.schemaMissing {
            showToast("Les commentaires arrivent bientôt.")
        } catch {
            showToast((error as? RemoteFailure)?.french(auth: false) ?? "L'envoi n'a pas abouti. Réessaie.")
        }
    }

    private func loadCommunity() async {
        guard session != nil else { return }
        do {
            privateMessages = try await client.loadPrivateMessages(admin: admin)
            privateReady = true
        } catch RemoteFailure.schemaMissing {
            privateMessages = []
            privateReady = false
        } catch {
            privateReady = false
        }
        await refreshLiveList()
    }

    func loadCinema() async {
        do {
            films = try await client.loadCinemaFilms(admin: admin && session != nil)
            cinemaReady = true
        } catch RemoteFailure.schemaMissing {
            films = []
            cinemaReady = false
        } catch {
            cinemaReady = false
        }
    }

    func saveFilm(id: String?, title: String, summary: String, link: String, category: String, published: Bool, position: Int?) async -> String? {
        let cleanTitle = French.cleanLine(title, max: 140)
        let text = French.cleanText(summary, max: 2000)
        guard let youtubeID = YouTubeID.parse(link) else { return "Indique une adresse YouTube." }
        if cleanTitle.count < 2 { return "Indique un titre." }
        if CinemaCategory(rawValue: category) == nil { return "Choisis une catégorie." }
        if Safety.isBlocked(cleanTitle) || Safety.isBlocked(text) { return blockedToast }
        let slot = position ?? (films.map(\.position).max() ?? -1) + 1
        do {
            try await client.saveCinemaFilm(id: id, title: cleanTitle, summary: text, youtubeID: youtubeID, category: category, isPublished: published, position: slot)
            await loadCinema()
            showToast(id == nil ? "Film ajouté." : "Film enregistré.")
            return nil
        } catch RemoteFailure.schemaMissing {
            return "Le cinéma arrive bientôt."
        } catch {
            return (error as? RemoteFailure)?.french(auth: false) ?? "L'enregistrement n'a pas abouti."
        }
    }

    func setFilmPublished(_ film: CinemaFilm, published: Bool) async {
        do {
            try await client.setCinemaPublished(film.id, published: published)
            await loadCinema()
        } catch {
            showToast("Le film n'a pas pu être modifié.")
        }
    }

    func deleteFilm(_ film: CinemaFilm) async {
        do {
            try await client.deleteCinemaFilm(film.id)
            await loadCinema()
            showToast("Film supprimé.")
        } catch {
            showToast("Le film n'a pas pu être supprimé.")
        }
    }

    func moveFilm(_ film: CinemaFilm, up: Bool) async {
        var ordered = films.sorted { $0.position < $1.position }
        guard let index = ordered.firstIndex(where: { $0.id == film.id }) else { return }
        let target = up ? index - 1 : index + 1
        guard ordered.indices.contains(target) else { return }
        ordered.swapAt(index, target)
        do {
            for (slot, item) in ordered.enumerated() {
                try await client.setCinemaPosition(item.id, position: slot)
            }
            await loadCinema()
        } catch {
            showToast("L'ordre n'a pas pu être enregistré.")
        }
    }

    private var blockedToast: String { "Message supprimé automatiquement : contenu interdit." }

    private func clearAccountState() {
        session = nil
        profile = nil
        posts = []
        blocks = []
        reports = []
        sharedTestimonies = []
        privateMessages = []
        privateReady = false
        lives = []
        liveReady = false
        focusedLiveID = nil
        liveComments = []
        liveHeartCount = 0
        liveLiked = false
        films = films.filter(\.isPublished)
        suspended = false
        moderator = false
        admin = false
        sharedReady = false
        remoteError = false
    }
}
