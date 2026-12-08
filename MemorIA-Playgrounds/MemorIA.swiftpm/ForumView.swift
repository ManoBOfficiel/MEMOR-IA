import SwiftUI

private let reportReasons = ["Message blessant", "Haine ou insulte", "Spam", "Usurpation ou contenu trompeur", "Autre"]

private let forumRules = [
    "Tu publies en ton nom de membre. Pas d'insultes, de haine, de harcèlement ni de contenu trompeur.",
    "Les messages publiés sont conservés sans limite de durée. Ils ne disparaissent pas tout seuls.",
    "Un message n'est retiré que si son auteur le supprime, ou si un modérateur le masque ou le retire.",
    "Tu peux signaler un message et bloquer un membre. Un signalement ne l'efface pas.",
    "Memor'ia n'est pas un service médical ni un espace d'urgence. En cas de détresse : 3114. En cas d'urgence : 112.",
    "Les proches, souvenirs et livres d'or restent sur ton appareil. Les messages du forum sont partagés avec les membres connectés."
]

struct ForumView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.colorScheme) private var scheme
    @State private var draft = ""
    @State private var formError = ""
    @State private var replyDrafts: [String: String] = [:]
    @State private var replyErrors: [String: String] = [:]
    @State private var openReply: String?

    var body: some View {
        MemoriaScreen(eyebrow: "Communauté", title: "Forum") {
            if app.configStatus != .ok {
                ClosedNote(kind: "forum", status: app.configStatus)
            } else if app.remoteError && app.session == nil {
                ServerProblemCard { Task { await app.retry() } }
            } else if app.session == nil {
                LoginPrompt(fromChat: false) { app.open(.account) }
            } else if !app.sharedReady {
                ClosedNote(kind: "forum", status: .empty)
                MemoriaButton(title: "Se déconnecter", kind: .secondary) { Task { await app.signOut() } }
            } else if app.remoteError || app.profile == nil {
                ServerProblemCard { Task { await app.retry() } }
                MemoriaButton(title: "Se déconnecter", kind: .secondary) { Task { await app.signOut() } }
            } else if !app.termsOK {
                termsCard
            } else {
                forumBody
            }
        }
        .refreshable { await app.refreshRemote() }
    }

    private var forumBody: some View {
        VStack(alignment: .leading, spacing: 14) {
            Card {
                Text("Échange avec des personnes du monde entier autour de la mémoire.")
                Text("Les messages restent, sans date de fin. Seul leur auteur ou un modérateur peut les retirer.")
                    .font(.subheadline)
                    .foregroundStyle(MemoriaTheme.muted(scheme))
            }
            if app.suspended {
                Card {
                    Text("Écriture suspendue")
                        .font(.system(size: 22, weight: .semibold, design: .serif))
                    Text("La modération a suspendu ta participation. Tu peux encore lire les messages.")
                }
            } else {
                composer
            }
            if visiblePosts.isEmpty {
                Card(centered: true) {
                    EmptyMark()
                    Text("Aucun message pour le moment")
                        .font(.system(size: 22, weight: .semibold, design: .serif))
                    Text(app.suspended ? "Les prochains messages des membres apparaîtront ici." : "Tu peux écrire le premier, avec douceur.")
                        .multilineTextAlignment(.center)
                }
            } else {
                ForEach(visiblePosts) { post in
                    postCard(post)
                }
            }
            PrivateDesk()
            MemoriaButton(title: "Actualiser", kind: .secondary) { Task { await app.retry() } }
        }
    }

    private var composer: some View {
        Card {
            Text("Partager un message")
                .font(.system(size: 22, weight: .semibold, design: .serif))
            MemoriaEditor(text: $draft, axisMin: 120)
            if !formError.isEmpty { FormErrorText(message: formError) }
            MemoriaButton(title: "Publier") { Task { await publish() } }
        }
    }

    private var termsCard: some View {
        TermsCard { error in
            formError = error
        }
    }

    private var visiblePosts: [ForumPost] {
        app.posts.filter { post in
            !app.hiddenAuthorIDs.contains(post.authorID) || post.authorID == app.session?.userID || app.isModerator
        }
    }

    private func postCard(_ post: ForumPost) -> some View {
        Card {
            postHead(name: post.authorName, verified: post.authorVerified, date: post.createdAt, status: post.status)
            Text(post.body)
            SharedItemActions(authorID: post.authorID, kind: SharedTable.post, itemID: post.id, status: post.status, replyTitle: "Répondre") {
                openReply = openReply == post.id ? nil : post.id
            }
            let replies = visibleReplies(post)
            if !replies.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(replies) { reply in
                        VStack(alignment: .leading, spacing: 8) {
                            postHead(name: reply.authorName, verified: reply.authorVerified, date: reply.createdAt, status: reply.status)
                            Text(reply.body)
                            SharedItemActions(authorID: reply.authorID, kind: SharedTable.reply, itemID: reply.id, status: reply.status)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(MemoriaTheme.soft(scheme), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }
            }
            if openReply == post.id && !app.suspended {
                MemoriaEditor(text: replyBinding(post.id), axisMin: 90)
                if let error = replyErrors[post.id], !error.isEmpty {
                    FormErrorText(message: error)
                }
                MemoriaButton(title: "Publier la réponse") {
                    Task { await publishReply(post.id) }
                }
            }
        }
    }

    private func postHead(name: String, verified: Bool, date: Date, status: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            MemberName(name: name, verified: verified)
            Text(French.formatStamp(date))
                .font(.subheadline)
                .foregroundStyle(MemoriaTheme.muted(scheme))
            if status == "hidden" || status == "removed" {
                Text(status == "hidden" ? "Masqué" : "Retiré")
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(MemoriaTheme.soft(scheme), in: Capsule())
                    .foregroundStyle(MemoriaTheme.accentText(scheme))
            }
        }
    }

    private func visibleReplies(_ post: ForumPost) -> [ForumReply] {
        post.replies.filter { reply in
            let masked = reply.status == "hidden" || reply.status == "removed"
            if masked && reply.authorID != app.session?.userID && !app.isModerator { return false }
            if app.hiddenAuthorIDs.contains(reply.authorID) && reply.authorID != app.session?.userID && !app.isModerator { return false }
            return true
        }
    }

    private func replyBinding(_ id: String) -> Binding<String> {
        Binding(
            get: { replyDrafts[id] ?? "" },
            set: { replyDrafts[id] = $0 }
        )
    }

    private func publish() async {
        if Safety.isBlocked(draft) {
            draft = ""
            formError = ""
            app.showToast("Message supprimé automatiquement : contenu interdit.")
            return
        }
        if let error = await app.publishPost(body: draft) {
            formError = error
        } else {
            draft = ""
            formError = ""
        }
    }

    private func publishReply(_ id: String) async {
        let text = replyDrafts[id] ?? ""
        if Safety.isBlocked(text) {
            replyDrafts[id] = ""
            replyErrors[id] = ""
            app.showToast("Message supprimé automatiquement : contenu interdit.")
            return
        }
        if let error = await app.publishReply(postID: id, body: text) {
            replyErrors[id] = error
        } else {
            replyDrafts[id] = ""
            replyErrors[id] = ""
            openReply = nil
        }
    }
}

struct SharedItemActions: View {
    @Environment(AppModel.self) private var app
    let authorID: String
    let kind: String
    let itemID: String
    let status: String
    var replyTitle: String? = nil
    var onReply: (() -> Void)? = nil
    @State private var report: ReportRequest?
    @State private var confirm: ConfirmStep?

    var body: some View {
        WrapLayout(spacing: 8) {
            if let onReply, let replyTitle {
                MemoriaButton(title: replyTitle, kind: .secondary, action: onReply)
            }
            if authorID == app.session?.userID {
                MemoriaButton(title: "Supprimer", kind: .danger) {
                    confirm = ConfirmStep(
                        title: "Retirer ton message ?",
                        message: "Il ne sera plus visible. Il ne s'efface pas tout seul : un modérateur peut encore le rétablir.",
                        confirm: "Retirer",
                        danger: true
                    ) { Task { await app.removeContent(kind: kind, id: itemID) } }
                }
            } else {
                MemoriaButton(title: "Signaler", kind: .ghost) {
                    report = ReportRequest(kind: kind, targetID: itemID)
                }
                MemoriaButton(title: "Bloquer", kind: .ghost) {
                    confirm = ConfirmStep(
                        title: "Bloquer ce membre ?",
                        message: "Tu ne verras plus ses messages, et cette personne ne pourra plus répondre aux tiens.",
                        confirm: "Bloquer",
                        danger: true
                    ) { Task { await app.block(userID: authorID) } }
                }
            }
            if app.isModerator {
                if status != "hidden" {
                    MemoriaButton(title: "Masquer", kind: .secondary) {
                        ask(status: "hidden", title: "Masquer ce message ?", message: "Il disparaît du fil public. Il n'est pas détruit.", confirm: "Masquer", danger: false)
                    }
                }
                if status != "removed" {
                    MemoriaButton(title: "Retirer", kind: .danger) {
                        ask(status: "removed", title: "Retirer ce message ?", message: "Il n'est plus visible. Il reste dans l'historique de modération.", confirm: "Retirer", danger: true)
                    }
                }
                if status != "visible" {
                    MemoriaButton(title: "Rétablir", kind: .secondary) {
                        ask(status: "visible", title: "Rétablir ce message ?", message: "Il redevient visible pour les membres.", confirm: "Rétablir", danger: false)
                    }
                }
            }
        }
        .sheet(item: $report) { request in
            ReportSheet(request: request)
        }
        .alert(
            confirm?.title ?? "Confirmation",
            isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } })
        ) {
            if confirm?.danger == true {
                Button(confirm?.confirm ?? "Continuer", role: .destructive) {
                    confirm?.perform()
                    confirm = nil
                }
            } else {
                Button(confirm?.confirm ?? "Continuer") {
                    confirm?.perform()
                    confirm = nil
                }
            }
            Button("Annuler", role: .cancel) { confirm = nil }
        } message: {
            Text(confirm?.message ?? "")
        }
    }

    private func ask(status: String, title: String, message: String, confirm label: String, danger: Bool) {
        confirm = ConfirmStep(title: title, message: message, confirm: label, danger: danger) {
            Task { await app.moderate(kind: kind, id: itemID, status: status) }
        }
    }
}

struct TermsCard: View {
    @Environment(AppModel.self) private var app
    var onError: (String) -> Void
    @State private var accepted = false
    @State private var error = ""

    var body: some View {
        Card {
            Text("Avant de publier")
                .font(.system(size: 22, weight: .semibold, design: .serif))
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(forumRules.enumerated()), id: \.offset) { index, rule in
                    Text("\(index + 1). \(rule)")
                }
            }
            Toggle(isOn: $accepted) {
                Text("J'accepte ces règles (version \(AppConfig.termsVersion)).")
            }
            .tint(MemoriaTheme.accent(.light))
            if !error.isEmpty { FormErrorText(message: error) }
            MemoriaButton(title: "J'accepte et je continue", enabled: accepted) {
                Task {
                    if let message = await app.acceptTerms() {
                        error = message
                        onError(message)
                    }
                }
            }
        }
    }
}

struct ReportRequest: Identifiable {
    let id = UUID()
    let kind: String
    let targetID: String
}

struct ReportSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var app
    @Environment(\.colorScheme) private var scheme
    let request: ReportRequest
    @State private var reason = reportReasons[0]
    @State private var detail = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(request.kind == "user"
                        ? "Dis-nous ce qui ne va pas. L'équipe pourra relire ce signalement."
                        : "Dis-nous ce qui ne va pas. Le message sera retiré de la vue publique en attendant une relecture.")
                    ForEach(reportReasons, id: \.self) { item in
                        Button {
                            reason = item
                        } label: {
                            HStack {
                                Image(systemName: reason == item ? "largecircle.fill.circle" : "circle")
                                Text(item)
                                Spacer()
                            }
                            .foregroundStyle(MemoriaTheme.ink(scheme))
                            .padding(10)
                            .frame(minHeight: 48)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(MemoriaTheme.line(scheme), lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                    Text("Précision, si tu veux").font(.body.weight(.bold))
                    TextField("Précision", text: $detail)
                        .inputChrome()
                    MemoriaButton(title: "Envoyer", fills: true) {
                        let text = detail.trimmingCharacters(in: .whitespacesAndNewlines)
                        let composed = text.isEmpty ? reason : "\(reason) — \(text)"
                        Task {
                            await app.sendReport(kind: request.kind, targetID: request.targetID, reason: String(composed.prefix(500)))
                            dismiss()
                        }
                    }
                }
                .padding(18)
            }
            .background(WarmBackground())
            .navigationTitle(request.kind == "user" ? "Signaler ce membre" : "Signaler")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
