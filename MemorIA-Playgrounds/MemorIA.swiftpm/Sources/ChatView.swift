import SwiftData
import SwiftUI

struct ChatView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.colorScheme) private var scheme
    @Environment(\.modelContext) private var context
    @Query(sort: \ChatTurn.createdAt, order: .forward) private var turns: [ChatTurn]
    @State private var draft = ""
    @State private var confirmClear = false

    var body: some View {
        MemoriaScreen(eyebrow: "Présence douce", title: "IA MEMORIA") {
            Card {
                Text("Je suis IA MEMORIA. Je ne suis pas la personne que tu as perdue, ni un thérapeute. Je peux t'écouter, doucement.")
            }
            if !turns.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(turns) { turn in
                        bubble(turn)
                    }
                    if app.chatPending {
                        Text("IA MEMORIA écrit…")
                            .italic()
                            .foregroundStyle(MemoriaTheme.muted(scheme))
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Conversation avec IA MEMORIA")
            }
            if app.configStatus != .ok {
                ClosedNote(kind: "chat", status: app.configStatus)
            } else if app.remoteError && app.session == nil {
                ServerProblemCard { Task { await app.retry() } }
            } else if app.session == nil {
                LoginPrompt(fromChat: true) { app.open(.account) }
            } else {
                composer
            }
            CrisisResources()
            if !turns.isEmpty {
                MemoriaButton(title: "Effacer la conversation", kind: .ghost) { confirmClear = true }
            }
        }
        .alert("Effacer la conversation ?", isPresented: $confirmClear) {
            Button("Effacer", role: .destructive) { clear() }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Les messages avec IA MEMORIA seront retirés de cet appareil.")
        }
    }

    private var composer: some View {
        Card {
            Text("Ton message").font(.body.weight(.bold))
            MemoriaEditor(text: $draft, axisMin: 90)
            Text("Tes mots sont envoyés au serveur pour que IA MEMORIA puisse répondre. L'historique affiché reste sur cet appareil.")
                .font(.subheadline)
                .foregroundStyle(MemoriaTheme.muted(scheme))
            MemoriaButton(title: "Envoyer", enabled: !app.chatPending && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
                let text = draft
                draft = ""
                Task { await app.sendChat(text, context: context) }
            }
        }
    }

    private func bubble(_ turn: ChatTurn) -> some View {
        let mine = turn.role == "user"
        return HStack {
            if mine { Spacer(minLength: 40) }
            Text(turn.content)
                .foregroundStyle(mine ? MemoriaTheme.accentInk(scheme) : MemoriaTheme.ink(scheme))
                .padding(12)
                .background(
                    mine ? MemoriaTheme.accent(scheme) : MemoriaTheme.card(scheme),
                    in: RoundedRectangle(cornerRadius: 18, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(turn.crisis && !mine ? MemoriaTheme.accent(scheme) : (mine ? Color.clear : MemoriaTheme.line(scheme)), lineWidth: 1)
                )
            if !mine { Spacer(minLength: 40) }
        }
    }

    private func clear() {
        do {
            try Library.clearChat(context)
            app.showToast("Conversation effacée.")
        } catch {
            app.showToast("L'enregistrement n'a pas abouti.")
        }
    }
}
