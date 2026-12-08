import SwiftUI

struct HomeView: View {
    @Environment(AppModel.self) private var app
    @Environment(Journal.self) private var journal
    @Environment(\.colorScheme) private var scheme
    private var lovedOnes: [LovedOne] { journal.lovedOnes.sorted { $0.updatedAt > $1.updatedAt } }
    private var notes: [GuestbookEntry] { journal.notes.sorted { $0.createdAt > $1.createdAt } }
    private var memories: [MemoryEntry] { journal.memories }
    var storeDegraded: Bool
    @Binding var tab: AppTab

    private var people: [LovedOne] { lovedOnes.filter { $0.deletedAt == nil } }
    private var highlights: [GuestbookEntry] { notes.filter { $0.deletedAt == nil }.prefix(5).map { $0 } }

    var body: some View {
        MemoriaScreen(eyebrow: "Memor'ia", title: "Accueil") {
            if storeDegraded {
                Card {
                    Text("Le stockage de cet appareil n'a pas pu s'ouvrir. Les souvenirs de cette session ne seront pas conservés après la fermeture.")
                }
            }
            Card {
                Text("Bienvenue")
                    .font(.system(size: 13, weight: .bold))
                    .tracking(1.4)
                    .textCase(.uppercase)
                    .foregroundStyle(MemoriaTheme.accentText(scheme))
                Text("Un espace pour garder ce qui ne doit pas être oublié.")
                    .font(.system(size: 26, weight: .semibold, design: .serif))
                MemoriaButton(title: "Parler à IA MEMORIA", fills: true) {
                    tab = .chat
                }
            }
            Button {
                tab = .cinema
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Cinéma")
                        .font(.system(size: 13, weight: .bold))
                        .tracking(1.4)
                        .textCase(.uppercase)
                    Text("Films sur Dieu et Jésus-Christ")
                        .font(.system(size: 22, weight: .semibold, design: .serif))
                    Text("Regarder, avec le mode cinéma.")
                        .font(.subheadline)
                }
                .foregroundStyle(MemoriaTheme.accentInk(scheme))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(18)
                .background(MemoriaTheme.accent(scheme), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Cinéma, films sur Dieu et Jésus-Christ")
            Button {
                tab = .messe
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Messe")
                        .font(.system(size: 13, weight: .bold))
                        .tracking(1.4)
                        .textCase(.uppercase)
                    Text("Entrer dans la salle")
                        .font(.system(size: 22, weight: .semibold, design: .serif))
                    Text("Image, lumière, et chant.")
                        .font(.subheadline)
                }
                .foregroundStyle(Color(red: 0.96, green: 0.9, blue: 0.78))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(18)
                .background(Color(red: 0.2, green: 0.13, blue: 0.08), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Messe, entrer dans la salle")
            VStack(alignment: .leading, spacing: 12) {
                SectionHeading(title: "Proches", actionTitle: "Ajouter") {
                    app.requestNewPerson = true
                    tab = .people
                }
                if people.isEmpty {
                    Card(centered: true) {
                        EmptyMark()
                        Text("Aucun proche ajouté")
                            .font(.system(size: 22, weight: .semibold, design: .serif))
                        Text("Ajoute une personne pour commencer à construire son espace mémoire.")
                            .multilineTextAlignment(.center)
                            .foregroundStyle(MemoriaTheme.muted(scheme))
                    }
                } else {
                    ForEach(Array(people.prefix(4))) { person in
                        PersonRow(person: person, memories: memoryCount(person.uuid), notes: noteCount(person.uuid)) {
                            app.requestedPersonID = person.uuid
                            tab = .people
                        }
                    }
                    if people.count > 4 {
                        MemoriaButton(title: "Voir tous les proches", kind: .ghost) { tab = .people }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 12) {
                Text("Livre d'or")
                    .font(.system(size: 22, weight: .semibold, design: .serif))
                Text("Les hommages laissés sur cet appareil.")
                    .font(.subheadline)
                    .foregroundStyle(MemoriaTheme.muted(scheme))
                if highlights.isEmpty {
                    Card {
                        Text("Les hommages et les souvenirs partagés apparaîtront ici.")
                    }
                } else {
                    ForEach(highlights) { note in
                        Button {
                            app.requestedPersonID = note.lovedOneID
                            tab = .people
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(personName(note.lovedOneID))
                                    .font(.body.weight(.bold))
                                Text("\(note.authorName) · \(French.formatStamp(note.createdAt))")
                                    .font(.subheadline)
                                    .foregroundStyle(MemoriaTheme.muted(scheme))
                                Text(note.message)
                                    .lineLimit(4)
                                    .multilineTextAlignment(.leading)
                            }
                            .foregroundStyle(MemoriaTheme.ink(scheme))
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(MemoriaTheme.card(scheme), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .stroke(MemoriaTheme.line(scheme), lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            MemoriaButton(title: "Lire les témoignages", kind: .secondary, fills: true) {
                tab = .testimonies
            }
        }
    }

    private func memoryCount(_ id: UUID) -> Int {
        memories.filter { $0.deletedAt == nil && $0.lovedOneID == id }.count
    }

    private func noteCount(_ id: UUID) -> Int {
        notes.filter { $0.deletedAt == nil && $0.lovedOneID == id }.count
    }

    private func personName(_ id: UUID) -> String {
        people.first { $0.uuid == id }?.name ?? "Proche"
    }
}

struct PersonRow: View {
    @Environment(\.colorScheme) private var scheme
    let person: LovedOne
    let memories: Int
    let notes: Int
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                PersonAvatar(name: person.name, filename: person.photoFilename)
                VStack(alignment: .leading, spacing: 2) {
                    Text(person.name)
                        .font(.body.weight(.bold))
                        .foregroundStyle(MemoriaTheme.ink(scheme))
                    Text(French.counts(relation: person.relation, memories: memories, notes: notes))
                        .font(.subheadline)
                        .foregroundStyle(MemoriaTheme.muted(scheme))
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(MemoriaTheme.card(scheme), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(MemoriaTheme.line(scheme), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}
