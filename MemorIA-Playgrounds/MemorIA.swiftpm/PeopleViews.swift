import PhotosUI
import SwiftUI

private let relations = ["Maman", "Papa", "Grand-mère", "Grand-père", "Conjoint", "Conjointe", "Enfant", "Frère", "Sœur", "Ami", "Amie"]

struct PeopleLink: Hashable {
    let id: UUID
}

struct PersonSheet: Identifiable {
    let id = UUID()
    let personID: UUID?
}

struct MemorySheet: Identifiable {
    let id = UUID()
    let personID: UUID
    let memoryID: UUID?
}

struct PeopleFlow: View {
    @Environment(AppModel.self) private var app
    @State private var path = NavigationPath()
    @State private var personSheet: PersonSheet?
    @State private var memorySheet: MemorySheet?

    var body: some View {
        NavigationStack(path: $path) {
            PeopleListView(
                onAdd: { personSheet = PersonSheet(personID: nil) },
                onOpen: { path.append(PeopleLink(id: $0)) }
            )
            .navigationDestination(for: PeopleLink.self) { link in
                PersonDetailView(
                    personID: link.id,
                    onEdit: { personSheet = PersonSheet(personID: link.id) },
                    onAddMemory: { memorySheet = MemorySheet(personID: link.id, memoryID: nil) },
                    onEditMemory: { memorySheet = MemorySheet(personID: link.id, memoryID: $0) },
                    onDeleted: { path = NavigationPath() }
                )
            }
            .toolbar(.hidden, for: .navigationBar)
        }
        .fullScreenCover(item: $personSheet) { sheet in
            PersonFormView(personID: sheet.personID) { saved in
                let wasNew = sheet.personID == nil
                personSheet = nil
                if wasNew {
                    path.append(PeopleLink(id: saved))
                }
            }
        }
        .fullScreenCover(item: $memorySheet) { sheet in
            MemoryFormView(personID: sheet.personID, memoryID: sheet.memoryID) {
                memorySheet = nil
            }
        }
        .onChange(of: app.requestedPersonID) { _, id in
            guard let id else { return }
            path = NavigationPath()
            path.append(PeopleLink(id: id))
            app.requestedPersonID = nil
        }
    }
}

struct PeopleListView: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(Journal.self) private var journal
    private var lovedOnes: [LovedOne] { journal.lovedOnes.sorted { $0.updatedAt > $1.updatedAt } }
    private var memories: [MemoryEntry] { journal.memories }
    private var notes: [GuestbookEntry] { journal.notes }
    let onAdd: () -> Void
    let onOpen: (UUID) -> Void

    private var people: [LovedOne] { lovedOnes.filter { $0.deletedAt == nil } }

    var body: some View {
        MemoriaScreen(eyebrow: "Souvenirs", title: "Proches") {
            HStack(alignment: .top) {
                Text("Chaque personne a son espace : souvenirs et livre d'or.")
                    .font(.subheadline)
                    .foregroundStyle(MemoriaTheme.muted(scheme))
                Spacer(minLength: 8)
                MemoriaButton(title: "Ajouter", action: onAdd)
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
                ForEach(people) { person in
                    PersonRow(
                        person: person,
                        memories: count(memories, person.uuid),
                        notes: countNotes(person.uuid),
                        action: { onOpen(person.uuid) }
                    )
                }
            }
        }
    }

    private func count(_ rows: [MemoryEntry], _ id: UUID) -> Int {
        rows.filter { $0.deletedAt == nil && $0.lovedOneID == id }.count
    }

    private func countNotes(_ id: UUID) -> Int {
        notes.filter { $0.deletedAt == nil && $0.lovedOneID == id }.count
    }
}

struct PersonDetailView: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    @Environment(Journal.self) private var journal
    @Environment(AppModel.self) private var app
    let personID: UUID
    let onEdit: () -> Void
    let onAddMemory: () -> Void
    let onEditMemory: (UUID) -> Void
    let onDeleted: () -> Void

    private var lovedOnes: [LovedOne] { journal.lovedOnes }
    private var memories: [MemoryEntry] { journal.memories }
    private var notes: [GuestbookEntry] { journal.notes }
    @State private var author = ""
    @State private var message = ""
    @State private var editingNote: UUID?
    @State private var formError = ""
    @State private var confirmDeletePerson = false
    @State private var confirmDeleteMemory: UUID?
    @State private var confirmDeleteNote: UUID?
    @State private var viewer: UIImage?

    private var person: LovedOne? { lovedOnes.first { $0.uuid == personID && $0.deletedAt == nil } }
    private var personMemories: [MemoryEntry] {
        memories
            .filter { $0.deletedAt == nil && $0.lovedOneID == personID }
            .sorted { memoryKey($0) > memoryKey($1) }
    }
    private var personNotes: [GuestbookEntry] {
        notes
            .filter { $0.deletedAt == nil && $0.lovedOneID == personID }
            .sorted { $0.createdAt > $1.createdAt }
    }

    var body: some View {
        MemoriaScreen(eyebrow: "Espace mémoire", title: person?.name ?? "Proche", onBack: { dismiss() }) {
            if let person {
                Card {
                    if let image = PersonAvatar.image(person.photoFilename) {
                        Button {
                            viewer = image
                        } label: {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFill()
                                .frame(maxWidth: .infinity)
                                .frame(height: 280)
                                .clipped()
                                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Agrandir la photo de \(person.name)")
                    } else {
                        Text(French.initial(person.name))
                            .font(.system(size: 40, weight: .semibold, design: .serif))
                            .foregroundStyle(MemoriaTheme.accentText(scheme))
                            .frame(width: 96, height: 96)
                            .background(MemoriaTheme.soft(scheme), in: Circle())
                    }
                    Text(person.relation)
                        .foregroundStyle(MemoriaTheme.muted(scheme))
                    let life = French.lifeDates(birth: person.birthDate, death: person.deathDate)
                    if !life.isEmpty {
                        Text(life)
                    }
                    WrapLayout(spacing: 8) {
                        MemoriaButton(title: "Modifier", kind: .secondary, action: onEdit)
                        MemoriaButton(title: "Supprimer", kind: .danger) { confirmDeletePerson = true }
                    }
                }
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeading(title: "Souvenirs", actionTitle: "Ajouter", action: onAddMemory)
                    if personMemories.isEmpty {
                        Card {
                            Text("Aucun souvenir pour le moment. Une phrase, une photo, une date : tout peut rester ici.")
                        }
                    } else {
                        ForEach(personMemories) { memory in
                            memoryCard(memory, name: person.name)
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 12) {
                    Text("Livre d'or")
                        .font(.system(size: 22, weight: .semibold, design: .serif))
                    Text("Un livre d'or conservé sur cet appareil, pour cette personne.")
                        .font(.subheadline)
                        .foregroundStyle(MemoriaTheme.muted(scheme))
                    guestForm
                    if personNotes.isEmpty {
                        Card {
                            Text("Les hommages et les souvenirs partagés apparaîtront ici.")
                        }
                    } else {
                        ForEach(personNotes) { note in
                            noteCard(note)
                        }
                    }
                }
            } else {
                Card {
                    Text("Ce proche n'est plus sur cet appareil.")
                    MemoriaButton(title: "Retour aux proches", kind: .secondary) {
                        onDeleted()
                    }
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .alert("Supprimer ce proche ?", isPresented: $confirmDeletePerson) {
            Button("Supprimer", role: .destructive) { deletePerson() }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("\(person?.name ?? "Cette personne") et tout son espace — souvenirs et livre d'or — seront retirés de cet appareil.")
        }
        .alert("Supprimer ce souvenir ?", isPresented: Binding(
            get: { confirmDeleteMemory != nil },
            set: { if !$0 { confirmDeleteMemory = nil } }
        )) {
            Button("Supprimer", role: .destructive) {
                if let id = confirmDeleteMemory { deleteMemory(id) }
            }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Il sera retiré de cet appareil.")
        }
        .alert("Supprimer cet hommage ?", isPresented: Binding(
            get: { confirmDeleteNote != nil },
            set: { if !$0 { confirmDeleteNote = nil } }
        )) {
            Button("Supprimer", role: .destructive) {
                if let id = confirmDeleteNote { deleteNote(id) }
            }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Il sera retiré du livre d'or sur cet appareil.")
        }
        .fullScreenCover(isPresented: Binding(get: { viewer != nil }, set: { if !$0 { viewer = nil } })) {
            if let viewer {
                PhotoViewer(image: viewer) { self.viewer = nil }
            }
        }
    }

    private var guestForm: some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                Text("Ton prénom (facultatif)").font(.body.weight(.bold))
                TextField("Prénom", text: $author)
                    .textInputAutocapitalization(.words)
                    .inputChrome()
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Ton message").font(.body.weight(.bold))
                MemoriaEditor(text: $message)
            }
            if !formError.isEmpty { FormErrorText(message: formError) }
            WrapLayout(spacing: 8) {
                MemoriaButton(title: editingNote == nil ? "Laisser un hommage" : "Enregistrer") {
                    saveGuest()
                }
                if editingNote != nil {
                    MemoriaButton(title: "Annuler", kind: .ghost) { resetGuest() }
                }
            }
        }
    }

    private func memoryCard(_ memory: MemoryEntry, name: String) -> some View {
        Card {
            Text(memoryDateLabel(memory))
                .font(.body.weight(.bold))
            if !memory.text.isEmpty {
                Text(memory.text)
            }
            if !memory.photoFilenames.isEmpty {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    ForEach(memory.photoFilenames, id: \.self) { filename in
                        if let image = PersonAvatar.image(filename) {
                            Button {
                                viewer = image
                            } label: {
                                Image(uiImage: image)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(height: 140)
                                    .frame(maxWidth: .infinity)
                                    .clipped()
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Agrandir la photo du souvenir de \(name)")
                        }
                    }
                }
            }
            WrapLayout(spacing: 8) {
                MemoriaButton(title: "Modifier", kind: .secondary) { onEditMemory(memory.uuid) }
                MemoriaButton(title: "Supprimer", kind: .danger) { confirmDeleteMemory = memory.uuid }
            }
        }
    }

    private func noteCard(_ note: GuestbookEntry) -> some View {
        Card {
            HStack {
                Text(note.authorName).font(.body.weight(.bold))
                Spacer()
                Text(French.formatStamp(note.createdAt))
                    .font(.subheadline)
                    .foregroundStyle(MemoriaTheme.muted(scheme))
            }
            Text(note.message)
            WrapLayout(spacing: 8) {
                MemoriaButton(title: "Modifier", kind: .secondary) {
                    editingNote = note.uuid
                    author = note.authorName == "Anonyme" ? "" : note.authorName
                    message = note.message
                    formError = ""
                }
                MemoriaButton(title: "Supprimer", kind: .danger) { confirmDeleteNote = note.uuid }
            }
        }
    }

    private func saveGuest() {
        do {
            _ = try Library.saveGuest(
                GuestDraft(author: author, message: message),
                existingID: editingNote,
                lovedOneID: personID,
                journal: journal
            )
            let edited = editingNote != nil
            resetGuest()
            app.showToast(edited ? "Hommage modifié." : "Hommage ajouté au livre d'or.")
        } catch {
            formError = (error as? LocalizedError)?.errorDescription ?? "L'enregistrement n'a pas abouti."
        }
    }

    private func resetGuest() {
        editingNote = nil
        author = ""
        message = ""
        formError = ""
    }

    private func deletePerson() {
        do {
            try Library.deleteLovedOne(personID, journal: journal)
            app.showToast("Proche retiré de cet appareil.")
            onDeleted()
        } catch {
            app.showToast((error as? LocalizedError)?.errorDescription ?? "L'enregistrement n'a pas abouti.")
        }
    }

    private func deleteMemory(_ id: UUID) {
        do {
            try Library.deleteMemory(id, journal: journal)
            app.showToast("Souvenir supprimé.")
        } catch {
            app.showToast((error as? LocalizedError)?.errorDescription ?? "L'enregistrement n'a pas abouti.")
        }
        confirmDeleteMemory = nil
    }

    private func deleteNote(_ id: UUID) {
        do {
            try Library.deleteGuest(id, journal: journal)
            if editingNote == id { resetGuest() }
            app.showToast("Hommage supprimé.")
        } catch {
            app.showToast((error as? LocalizedError)?.errorDescription ?? "L'enregistrement n'a pas abouti.")
        }
        confirmDeleteNote = nil
    }

    private func memoryDateLabel(_ memory: MemoryEntry) -> String {
        if let day = memory.memoryDate {
            let formatted = French.formatDay(day)
            if !formatted.isEmpty { return formatted }
        }
        return "Date non précisée"
    }

    private func memoryKey(_ memory: MemoryEntry) -> String {
        if let day = memory.memoryDate, !day.isEmpty { return day }
        return APIDate.string(memory.createdAt)
    }
}

struct PersonFormView: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    @Environment(Journal.self) private var journal
    @Environment(AppModel.self) private var app
    let personID: UUID?
    let onSaved: (UUID) -> Void

    @State private var name = ""
    @State private var relation = ""
    @State private var birth: String?
    @State private var death: String?
    @State private var existingPhoto: String?
    @State private var newJPEG: Data?
    @State private var removePhoto = false
    @State private var photoItem: PhotosPickerItem?
    @State private var formError = ""
    @State private var confirmLeave = false
    @State private var didLoad = false
    @State private var original = ""

    var body: some View {
        MemoriaScreen(
            eyebrow: "Proches",
            title: personID == nil ? "Nouveau proche" : "Modifier le proche",
            onBack: attemptLeave
        ) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Prénom ou nom").font(.body.weight(.bold))
                TextField("Prénom ou nom", text: $name)
                    .textInputAutocapitalization(.words)
                    .inputChrome()
            }
            WrapLayout(spacing: 8) {
                ForEach(relations, id: \.self) { item in
                    Button(item) { relation = item }
                        .font(.body)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 44)
                        .foregroundStyle(relation == item ? MemoriaTheme.accentInk(scheme) : MemoriaTheme.ink(scheme))
                        .background(relation == item ? MemoriaTheme.accent(scheme) : Color.clear, in: Capsule())
                        .overlay(Capsule().stroke(relation == item ? Color.clear : MemoriaTheme.lineStrong(scheme), lineWidth: 1))
                        .buttonStyle(.plain)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Lien").font(.body.weight(.bold))
                TextField("Maman, ami, conjoint…", text: $relation)
                    .textInputAutocapitalization(.words)
                    .inputChrome()
                Text("Maman, ami, conjoint… Tu peux écrire autre chose.")
                    .font(.subheadline)
                    .foregroundStyle(MemoriaTheme.muted(scheme))
            }
            OptionalDateField(title: "Date de naissance (facultatif)", iso: $birth, maximum: Date())
            OptionalDateField(title: "Date de décès (facultatif)", iso: $death, maximum: Date())
            VStack(alignment: .leading, spacing: 8) {
                Text("Photo (facultatif)").font(.body.weight(.bold))
                Text("Elle reste sur cet appareil.")
                    .font(.subheadline)
                    .foregroundStyle(MemoriaTheme.muted(scheme))
                if let preview {
                    Image(uiImage: preview)
                        .resizable()
                        .scaledToFill()
                        .frame(maxWidth: .infinity)
                        .frame(height: 220)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .accessibilityLabel("Aperçu de la photo")
                    MemoriaButton(title: "Retirer la photo", kind: .ghost) {
                        newJPEG = nil
                        removePhoto = true
                    }
                }
                PhotosPicker(selection: $photoItem, matching: .images) {
                    Text("Choisir une photo")
                        .font(.body.weight(.bold))
                        .foregroundStyle(MemoriaTheme.ink(scheme))
                        .padding(.horizontal, 16)
                        .frame(minHeight: 48)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(MemoriaTheme.lineStrong(scheme), lineWidth: 1)
                        )
                }
                SafeImageButton(title: "Importer une image") { files in
                    guard let data = files.first else { return }
                    applyImportedPhoto(data)
                }
            }
            if !formError.isEmpty { FormErrorText(message: formError) }
            MemoriaButton(title: personID == nil ? "Enregistrer" : "Enregistrer les modifications", fills: true) {
                save()
            }
        }
        .interactiveDismissDisabled(isDirty)
        .onAppear(perform: load)
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task {
                await takePhoto(item)
                photoItem = nil
            }
        }
        .alert("Abandonner les modifications ?", isPresented: $confirmLeave) {
            Button("Abandonner", role: .destructive) { dismiss() }
            Button("Continuer", role: .cancel) {}
        } message: {
            Text("Ce qui n'est pas enregistré sera perdu.")
        }
    }

    private var preview: UIImage? {
        if let newJPEG, let image = UIImage(data: newJPEG) { return image }
        if removePhoto { return nil }
        return PersonAvatar.image(existingPhoto)
    }

    private var isDirty: Bool {
        let snapshot = [name, relation, birth ?? "", death ?? "", removePhoto ? "remove" : "", newJPEG == nil ? "" : "new"].joined(separator: "|")
        return snapshot != original
    }

    private func load() {
        guard !didLoad else { return }
        didLoad = true
        if let personID, let person = Library.person(personID, journal) {
            name = person.name
            relation = person.relation
            birth = person.birthDate
            death = person.deathDate
            existingPhoto = person.photoFilename
        }
        original = [name, relation, birth ?? "", death ?? "", "", ""].joined(separator: "|")
    }

    private func attemptLeave() {
        if isDirty { confirmLeave = true } else { dismiss() }
    }

    private func takePhoto(_ item: PhotosPickerItem) async {
        do {
            let data = try await PhotoIntake.data(from: item)
            applyImportedPhoto(data)
        } catch {
            app.showToast((error as? LocalizedError)?.errorDescription ?? "Cette photo n'a pas pu être lue. Essaie un JPEG ou un PNG.")
        }
    }

    private func applyImportedPhoto(_ data: Data) {
        do {
            newJPEG = try MediaStore.compress(data)
            removePhoto = false
        } catch {
            app.showToast((error as? LocalizedError)?.errorDescription ?? "Cette photo n'a pas pu être lue. Essaie un JPEG ou un PNG.")
        }
    }

    private func save() {
        do {
            let record = try Library.saveLovedOne(
                LovedOneDraft(
                    name: name,
                    relation: relation,
                    birthDate: birth,
                    deathDate: death,
                    newJPEG: newJPEG,
                    removePhoto: removePhoto && newJPEG == nil
                ),
                existingID: personID,
                journal: journal
            )
            app.showToast(personID == nil ? "Proche ajouté." : "Modifications enregistrées.")
            onSaved(record.uuid)
        } catch {
            formError = (error as? LocalizedError)?.errorDescription ?? "L'enregistrement n'a pas abouti."
        }
    }
}

struct MemoryFormView: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    @Environment(Journal.self) private var journal
    @Environment(AppModel.self) private var app
    let personID: UUID
    let memoryID: UUID?
    let onSaved: () -> Void

    @State private var text = ""
    @State private var day: String?
    @State private var keep: [String] = []
    @State private var newJPEGs: [Data] = []
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var formError = ""
    @State private var confirmLeave = false
    @State private var didLoad = false
    @State private var original = ""
    @State private var missing = false

    var body: some View {
        MemoriaScreen(
            eyebrow: "Souvenir",
            title: memoryID == nil ? "Nouveau souvenir" : "Modifier le souvenir",
            onBack: attemptLeave
        ) {
            if missing {
                Card {
                    Text("Ce souvenir n'est plus disponible.")
                    MemoriaButton(title: "Fermer", kind: .secondary) { dismiss() }
                }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Quelques mots").font(.body.weight(.bold))
                    MemoriaEditor(text: $text, axisMin: 160)
                    Text("Une photo seule suffit aussi.")
                        .font(.subheadline)
                        .foregroundStyle(MemoriaTheme.muted(scheme))
                }
                OptionalDateField(title: "Date du souvenir (facultatif)", iso: $day, maximum: nil)
                VStack(alignment: .leading, spacing: 8) {
                    Text("Photos (facultatif)").font(.body.weight(.bold))
                    Text("Jusqu'à 4 photos, conservées sur cet appareil.")
                        .font(.subheadline)
                        .foregroundStyle(MemoriaTheme.muted(scheme))
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                        ForEach(keep, id: \.self) { filename in
                            if let image = PersonAvatar.image(filename) {
                                photoTile(image) { keep.removeAll { $0 == filename } }
                            }
                        }
                        ForEach(Array(newJPEGs.enumerated()), id: \.offset) { index, data in
                            if let image = UIImage(data: data) {
                                photoTile(image) { newJPEGs.remove(at: index) }
                            }
                        }
                    }
                    if keep.count + newJPEGs.count < 4 {
                        PhotosPicker(
                            selection: $photoItems,
                            maxSelectionCount: 4 - keep.count - newJPEGs.count,
                            matching: .images
                        ) {
                            Text("Ajouter des photos")
                                .font(.body.weight(.bold))
                                .foregroundStyle(MemoriaTheme.ink(scheme))
                                .padding(.horizontal, 16)
                                .frame(minHeight: 48)
                                .background(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .stroke(MemoriaTheme.lineStrong(scheme), lineWidth: 1)
                                )
                        }
                    }
                    SafeImageButton(title: "Importer des images", allowMultiple: true) { files in
                        let room = 4 - keep.count - newJPEGs.count
                        if room <= 0 {
                            app.showToast("Quatre photos au maximum par souvenir.")
                            return
                        }
                        for data in files.prefix(room) {
                            if let jpeg = try? MediaStore.compress(data) {
                                newJPEGs.append(jpeg)
                            } else {
                                app.showToast("Cette photo n'a pas pu être lue. Essaie un JPEG ou un PNG.")
                            }
                        }
                    }
                }
                if !formError.isEmpty { FormErrorText(message: formError) }
                MemoriaButton(title: memoryID == nil ? "Enregistrer le souvenir" : "Enregistrer les modifications", fills: true) {
                    save()
                }
            }
        }
        .interactiveDismissDisabled(isDirty)
        .onAppear(perform: load)
        .onChange(of: photoItems) { _, items in
            guard !items.isEmpty else { return }
            Task {
                await takePhotos(items)
                photoItems = []
            }
        }
        .alert("Abandonner les modifications ?", isPresented: $confirmLeave) {
            Button("Abandonner", role: .destructive) { dismiss() }
            Button("Continuer", role: .cancel) {}
        } message: {
            Text("Ce souvenir n'est pas encore enregistré.")
        }
    }

    private var isDirty: Bool {
        let snapshot = [text, day ?? "", keep.joined(separator: ","), newJPEGs.isEmpty ? "" : "new"].joined(separator: "|")
        return snapshot != original
    }

    private func photoTile(_ image: UIImage, remove: @escaping () -> Void) -> some View {
        ZStack(alignment: .bottomTrailing) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(height: 140)
                .frame(maxWidth: .infinity)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .accessibilityLabel("Photo sélectionnée")
            MemoriaButton(title: "Retirer", kind: .danger, action: remove)
                .padding(8)
        }
    }

    private func load() {
        guard !didLoad else { return }
        didLoad = true
        guard Library.person(personID, journal) != nil else {
            missing = true
            return
        }
        if let memoryID {
            let memory = Library.memories(of: personID, journal).first { $0.uuid == memoryID }
            guard let memory else {
                missing = true
                return
            }
            text = memory.text
            day = memory.memoryDate
            keep = memory.photoFilenames
        }
        original = [text, day ?? "", keep.joined(separator: ","), ""].joined(separator: "|")
    }

    private func attemptLeave() {
        if isDirty { confirmLeave = true } else { dismiss() }
    }

    private func takePhotos(_ items: [PhotosPickerItem]) async {
        let room = 4 - keep.count - newJPEGs.count
        if room <= 0 {
            app.showToast("Quatre photos au maximum par souvenir.")
            return
        }
        if items.count > room {
            app.showToast("Quatre photos au maximum par souvenir.")
        }
        for item in items.prefix(room) {
            do {
                let data = try await PhotoIntake.data(from: item)
                newJPEGs.append(try MediaStore.compress(data))
            } catch {
                app.showToast((error as? LocalizedError)?.errorDescription ?? "Cette photo n'a pas pu être lue. Essaie un JPEG ou un PNG.")
            }
        }
    }

    private func save() {
        do {
            _ = try Library.saveMemory(
                MemoryDraft(text: text, memoryDate: day, keep: keep, newJPEGs: newJPEGs),
                existingID: memoryID,
                lovedOneID: personID,
                journal: journal
            )
            app.showToast(memoryID == nil ? "Souvenir enregistré." : "Souvenir modifié.")
            onSaved()
        } catch {
            formError = (error as? LocalizedError)?.errorDescription ?? "L'enregistrement n'a pas abouti."
        }
    }
}
