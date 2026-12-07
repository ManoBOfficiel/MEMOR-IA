import Foundation
import Observation
import SwiftData

enum AppTab: String, CaseIterable, Identifiable {
    case home
    case people
    case testimonies
    case chat
    case forum
    case account

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: "Accueil"
        case .people: "Proches"
        case .testimonies: "Témoignages"
        case .chat: "IA"
        case .forum: "Forum"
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
    var sharedReady = false
    var blocks: [BlockRow] = []
    var posts: [ForumPost] = []
    var sharedTestimonies: [SharedTestimony] = []
    var reports: [ReportRow] = []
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
            suspended = false
            moderator = false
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
            suspended = false
            moderator = false
            sharedReady = false
            remoteError = false
            return
        }
        do {
            let nextProfile = try await client.ensureProfile()
            profile = nextProfile
            session = await client.current()
            moderator = await client.loadIsModerator(profileRole: nextProfile.role)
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

    private var blockedToast: String { "Message supprimé automatiquement : contenu interdit." }

    private func clearAccountState() {
        session = nil
        profile = nil
        posts = []
        blocks = []
        reports = []
        sharedTestimonies = []
        suspended = false
        moderator = false
        sharedReady = false
        remoteError = false
    }
}
