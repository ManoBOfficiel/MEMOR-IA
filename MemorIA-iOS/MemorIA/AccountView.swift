import SwiftUI

struct AccountView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.colorScheme) private var scheme
    @State private var signup = false
    @State private var displayName = ""
    @State private var email = ""
    @State private var password = ""
    @State private var formError = ""
    @State private var profileName = ""
    @State private var profileError = ""
    @State private var confirmDelete = false
    @State private var deleteError = ""

    var body: some View {
        MemoriaScreen(eyebrow: "Memor'ia", title: "Compte") {
            if app.configStatus != .ok {
                ClosedNote(kind: "account", status: app.configStatus)
            } else if app.remoteError && app.session == nil {
                ServerProblemCard { Task { await app.retry() } }
            } else if app.session == nil {
                authCard
            } else {
                profileCard
                if app.remoteError {
                    ServerProblemCard { Task { await app.retry() } }
                } else {
                    if app.suspended {
                        Card {
                            Text("Écriture suspendue")
                                .font(.system(size: 22, weight: .semibold, design: .serif))
                            Text("La modération a suspendu ta participation au forum.")
                        }
                    }
                    blockedCard
                    if app.isModerator {
                        moderationCard
                    }
                }
                deleteCard
            }
            Text("Les proches, les souvenirs, les livres d'or et les témoignages de cet appareil ne sont pas envoyés sur le serveur. Ils restent ici.")
                .font(.subheadline)
                .foregroundStyle(MemoriaTheme.muted(scheme))
            settingsCard
        }
    }

    private var authCard: some View {
        Card {
            Text(signup ? "Créer un compte" : "Se connecter")
                .font(.system(size: 22, weight: .semibold, design: .serif))
            Text("Avec un e-mail et un mot de passe, ou un lien magique envoyé dans ta boîte.")
            if signup {
                labeled("Nom affiché") {
                    TextField("Nom affiché", text: $displayName)
                        .textInputAutocapitalization(.words)
                        .textContentType(.nickname)
                        .inputChrome()
                }
            }
            labeled("E-mail") {
                TextField("E-mail", text: $email)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.emailAddress)
                    .textContentType(.emailAddress)
                    .autocorrectionDisabled()
                    .inputChrome()
            }
            labeled(signup ? "Mot de passe (8 caractères minimum)" : "Mot de passe") {
                SecureField("Mot de passe", text: $password)
                    .textContentType(signup ? .newPassword : .password)
                    .inputChrome()
            }
            if !formError.isEmpty { FormErrorText(message: formError) }
            MemoriaButton(title: signup ? "Créer le compte" : "Se connecter", fills: true) {
                Task { await submitPassword() }
            }
            MemoriaButton(title: "Recevoir un lien magique", kind: .secondary, fills: true) {
                Task { await submitMagic() }
            }
            MemoriaButton(title: signup ? "J'ai déjà un compte" : "Créer un compte", kind: .ghost) {
                signup.toggle()
                formError = ""
            }
            Text("Le lien magique ouvre Memor'ia si l'adresse memoria://auth-callback est autorisée dans Supabase. Le mot de passe, lui, se saisit ici.")
                .font(.subheadline)
                .foregroundStyle(MemoriaTheme.muted(scheme))
        }
    }

    private var profileCard: some View {
        Card {
            Text("Ton compte")
                .font(.system(size: 22, weight: .semibold, design: .serif))
            MemberName(name: app.profile?.displayName ?? "Membre", verified: app.profile?.isVerified == true)
            Text(app.session?.email ?? "")
            labeled("Nom affiché") {
                TextField("Nom affiché", text: $profileName)
                    .textInputAutocapitalization(.words)
                    .textContentType(.nickname)
                    .inputChrome()
            }
            if !profileError.isEmpty { FormErrorText(message: profileError) }
            MemoriaButton(title: "Enregistrer le nom") {
                Task {
                    if let error = await app.saveDisplayName(profileName) {
                        profileError = error
                    } else {
                        profileError = ""
                    }
                }
            }
            Text(app.termsOK ? "Règles du forum acceptées." : "Les règles du forum ne sont pas encore acceptées.")
                .font(.subheadline)
                .foregroundStyle(MemoriaTheme.muted(scheme))
            MemoriaButton(title: "Se déconnecter", kind: .secondary) {
                Task { await app.signOut() }
            }
        }
        .onAppear { profileName = app.profile?.displayName ?? "" }
        .onChange(of: app.profile?.displayName) { _, name in
            if let name, profileName.isEmpty || !profileError.isEmpty {
                profileName = name
            }
        }
    }

    private var blockedCard: some View {
        Card {
            Text("Personnes bloquées")
                .font(.system(size: 22, weight: .semibold, design: .serif))
            if app.blocks.isEmpty {
                Text("Tu n'as bloqué personne.")
                    .foregroundStyle(MemoriaTheme.muted(scheme))
            } else {
                ForEach(app.blocks) { row in
                    HStack {
                        Text(row.displayName)
                        Spacer()
                        MemoriaButton(title: "Débloquer", kind: .secondary) {
                            Task { await app.unblock(userID: row.blockedID) }
                        }
                    }
                }
            }
        }
    }

    private var moderationCard: some View {
        Card {
            Text("Modération")
                .font(.system(size: 22, weight: .semibold, design: .serif))
            Text("Cet espace n'est visible que pour les modérateurs. Les messages restent tant que tu ne les masques pas ou ne les retires pas.")
                .font(.subheadline)
                .foregroundStyle(MemoriaTheme.muted(scheme))
            if !app.sharedReady {
                Text("La modération en ligne arrive bientôt.")
            } else if app.reports.isEmpty {
                Text("Aucun signalement.")
                    .foregroundStyle(MemoriaTheme.muted(scheme))
            } else {
                ForEach(app.reports) { report in
                    VStack(alignment: .leading, spacing: 8) {
                        Text("\(label(report.targetType)) · \(French.formatStamp(report.createdAt)) · \(report.reason)")
                        if report.targetType == SharedTable.post || report.targetType == SharedTable.reply || report.targetType == SharedTable.testimony || report.targetType == SharedTable.liveComment {
                            WrapLayout(spacing: 8) {
                                MemoriaButton(title: "Masquer", kind: .secondary) {
                                    Task { await app.moderate(kind: report.targetType, id: report.targetID, status: "hidden") }
                                }
                                MemoriaButton(title: "Retirer", kind: .danger) {
                                    Task { await app.moderate(kind: report.targetType, id: report.targetID, status: "removed") }
                                }
                                MemoriaButton(title: "Rétablir", kind: .secondary) {
                                    Task { await app.moderate(kind: report.targetType, id: report.targetID, status: "visible") }
                                }
                            }
                        }
                    }
                }
            }
            if app.isAdmin {
                PrivateInbox()
            }
            MemoriaButton(title: "Actualiser", kind: .secondary) { Task { await app.retry() } }
        }
    }

    private var deleteCard: some View {
        Card {
            Text("Supprimer mon compte")
                .font(.system(size: 22, weight: .semibold, design: .serif))
            Text("Tes proches, souvenirs et témoignages sur cet iPhone restent. Pour les messages publiés, le choix par défaut est de les garder, signés « Membre parti ». Rien ne s'efface tout seul.")
            if !deleteError.isEmpty { FormErrorText(message: deleteError) }
            MemoriaButton(title: "Supprimer mon compte", kind: .danger) { confirmDelete = true }
        }
        .confirmationDialog("Supprimer ton compte ?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Garder mes messages (« Membre parti »)") {
                Task { await finishDelete(mode: "anonymize") }
            }
            Button("Retirer aussi mes messages", role: .destructive) {
                Task { await finishDelete(mode: "delete") }
            }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Par défaut, tes messages restent sans date de fin, sous le nom « Membre parti ». Tu peux aussi demander qu'ils ne soient plus visibles.")
        }
    }

    private var settingsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Réglages")
                .font(.system(size: 22, weight: .semibold, design: .serif))
            Text(statusLine)
                .font(.subheadline)
                .foregroundStyle(MemoriaTheme.muted(scheme))
            CrisisResources()
            credits
            Text("Memor'ia \(version)")
                .font(.footnote)
                .foregroundStyle(MemoriaTheme.muted(scheme))
        }
    }

    private var credits: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Crédits")
                .font(.body.weight(.bold))
            Text("Musique de fond : Hallelujah, chœur du Messie (HWV 56) de Georg Friedrich Haendel. Enregistrement du 2 avril 1926 au Royal Albert Hall, Londres, par le Royal Choral Society et le Royal Albert Hall Orchestra, sous la direction de Malcolm Sargent (Electrola EJ 39).")
            Text("Source : Wikimedia Commons, fichier du Public Domain Project. Licence : domaine public, droits voisins expirés, aucune restriction connue.")
            Text("https://commons.wikimedia.org/wiki/File:PDP-CH_-_Royal_Choral_Society_-_Malcolm_Sargent_-_Messiah_-_Hallelujah_Chorus_-_Electrola-ej39-04871.flac")
        }
        .font(.footnote)
        .foregroundStyle(MemoriaTheme.muted(scheme))
    }

    private var statusLine: String {
        switch app.configStatus {
        case .empty:
            "Le serveur n'est pas encore renseigné. Le forum, le compte en ligne et IA MEMORIA affichent « bientôt »."
        case .ok:
            "Le serveur est configuré. La clé d'IA, elle, reste uniquement sur la fonction memoria-chat."
        case .invalid:
            "L'adresse ou la clé dans Supabase.plist n'est pas utilisable."
        case .serviceRole:
            "Une clé secrète a été collée. Il faut la clé anon publique, jamais service_role."
        }
    }

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }

    private func labeled<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.body.weight(.bold))
            content()
        }
    }

    private func finishDelete(mode: String) async {
        if let error = await app.deleteAccount(mode: mode) {
            deleteError = error
        } else {
            deleteError = ""
        }
    }

    private func label(_ type: String) -> String {
        switch type {
        case SharedTable.reply: "Réponse"
        case SharedTable.testimony: "Témoignage partagé"
        case SharedTable.liveComment: "Commentaire du direct"
        case SharedTable.privateMessage: "Message privé"
        case "user": "Membre"
        default: "Message"
        }
    }

    private func submitPassword() async {
        let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard validEmail(trimmed) else {
            formError = "Indique un e-mail valide."
            return
        }
        if signup {
            formError = await app.signUp(email: trimmed, password: password, displayName: displayName) ?? ""
        } else {
            if password.isEmpty {
                formError = "Indique le mot de passe."
                return
            }
            formError = await app.signIn(email: trimmed, password: password) ?? ""
        }
        if formError.isEmpty {
            password = ""
        }
    }

    private func submitMagic() async {
        let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard validEmail(trimmed) else {
            formError = "Indique un e-mail valide."
            return
        }
        formError = await app.magicLink(email: trimmed, displayName: signup ? displayName : nil) ?? ""
    }

    private func validEmail(_ value: String) -> Bool {
        let parts = value.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return false }
        return !parts[0].isEmpty && parts[1].contains(".") && !parts[1].hasPrefix(".") && !parts[1].hasSuffix(".")
    }
}
