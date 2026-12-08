import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

private let testimonyFraming = "Ces textes racontent des expériences et des croyances personnelles. Memor'ia ne promet pas un contact avec les personnes disparues. Cet espace n'accueille pas de publicité pour des médiums ni pour des services payants."

struct TestimonyLink: Hashable {
    let id: UUID
}

struct TestimonySheet: Identifiable {
    let id = UUID()
    let testimonyID: UUID?
}

struct TestimonyFlow: View {
    @State private var path = NavigationPath()
    @State private var sheet: TestimonySheet?

    var body: some View {
        NavigationStack(path: $path) {
            TestimonyListView(
                onAdd: { sheet = TestimonySheet(testimonyID: nil) },
                onOpen: { path.append(TestimonyLink(id: $0)) }
            )
            .navigationDestination(for: TestimonyLink.self) { link in
                TestimonyDetailView(testimonyID: link.id, onEdit: { sheet = TestimonySheet(testimonyID: link.id) })
            }
            .toolbar(.hidden, for: .navigationBar)
        }
        .fullScreenCover(item: $sheet) { sheet in
            TestimonyFormView(testimonyID: sheet.testimonyID) {
                self.sheet = nil
            }
        }
    }
}

struct TestimonyListView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.colorScheme) private var scheme
    @Environment(Journal.self) private var journal
    private var testimonies: [Testimony] { journal.testimonies.sorted { $0.updatedAt > $1.updatedAt } }
    let onAdd: () -> Void
    let onOpen: (UUID) -> Void

    var body: some View {
        MemoriaScreen(eyebrow: "Récits", title: "Témoignages") {
            Card {
                Text(testimonyFraming)
            }
            HStack {
                Text("Quatre chemins, sans promesse.")
                    .font(.subheadline)
                    .foregroundStyle(MemoriaTheme.muted(scheme))
                Spacer()
                MemoriaButton(title: "Ajouter", action: onAdd)
            }
            if testimonies.isEmpty {
                Card(centered: true) {
                    EmptyMark()
                    Text("Aucun témoignage")
                        .font(.system(size: 22, weight: .semibold, design: .serif))
                    Text("Tu peux écrire ce que tu as vécu ou ce que tu crois avoir reçu : un signe, une voix, une prière, un voyage.")
                        .multilineTextAlignment(.center)
                        .foregroundStyle(MemoriaTheme.muted(scheme))
                }
            } else {
                ForEach(testimonies) { item in
                    Button { onOpen(item.uuid) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.category)
                                .font(.caption.weight(.bold))
                                .foregroundStyle(MemoriaTheme.accentText(scheme))
                            Text(item.title)
                                .font(.body.weight(.bold))
                                .foregroundStyle(MemoriaTheme.ink(scheme))
                            HStack(spacing: 8) {
                                if let day = item.occurredOn, !French.formatDay(day).isEmpty {
                                    Text(French.formatDay(day))
                                }
                                if item.audioFilename != nil {
                                    Label("Audio", systemImage: "waveform")
                                }
                            }
                            .font(.subheadline)
                            .foregroundStyle(MemoriaTheme.muted(scheme))
                            Text(item.text)
                                .lineLimit(3)
                                .foregroundStyle(MemoriaTheme.ink(scheme))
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
            sharedSection
        }
    }

    private var visibleShared: [SharedTestimony] {
        app.sharedTestimonies.filter { item in
            if app.hiddenAuthorIDs.contains(item.authorID), item.authorID != app.session?.userID, !app.isModerator {
                return false
            }
            let masked = item.status == "hidden" || item.status == "removed"
            if masked, item.authorID != app.session?.userID, !app.isModerator {
                return false
            }
            return true
        }
    }

    @ViewBuilder
    private var sharedSection: some View {
        Text("Témoignages partagés")
            .font(.system(size: 22, weight: .semibold, design: .serif))
        Text("Les récits publiés ici restent, sans date de fin. Chacun peut signaler ou bloquer. Seul un modérateur retire ce qui pose problème.")
            .font(.subheadline)
            .foregroundStyle(MemoriaTheme.muted(scheme))
        if app.configStatus != .ok || !app.sharedReady {
            ClosedNote(kind: "share", status: app.configStatus == .ok ? .empty : app.configStatus)
        } else if app.session == nil {
            LoginPrompt(fromChat: false) { app.open(.account) }
        } else if !app.termsOK {
            Text("Accepte les règles dans l'onglet Forum pour lire et publier les témoignages partagés.")
                .foregroundStyle(MemoriaTheme.muted(scheme))
        } else if visibleShared.isEmpty {
            Card {
                Text("Aucun témoignage partagé pour le moment.")
            }
        } else {
            ForEach(visibleShared) { item in
                Card {
                    Text(item.category)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(MemoriaTheme.accentText(scheme))
                    Text(item.title).font(.body.weight(.bold))
                    HStack(spacing: 6) {
                        MemberName(name: item.authorName, verified: item.authorVerified, font: .subheadline)
                        Text("· \(French.formatStamp(item.createdAt))")
                    }
                        .font(.subheadline)
                        .foregroundStyle(MemoriaTheme.muted(scheme))
                    if item.status == "hidden" || item.status == "removed" {
                        Text(item.status == "hidden" ? "Masqué" : "Retiré")
                            .font(.caption.weight(.bold))
                    }
                    Text(item.body)
                    SharedItemActions(
                        authorID: item.authorID,
                        kind: SharedTable.testimony,
                        itemID: item.id,
                        status: item.status
                    )
                }
            }
        }
    }
}

struct TestimonyDetailView: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    @Environment(Journal.self) private var journal
    @Environment(AppModel.self) private var app
    let testimonyID: UUID
    let onEdit: () -> Void
    private var testimonies: [Testimony] { journal.testimonies }
    private var lovedOnes: [LovedOne] { journal.lovedOnes }
    @State private var player = VoicePlayer()
    @State private var confirmDelete = false
    @State private var viewer: UIImage?

    private var item: Testimony? { testimonies.first { $0.uuid == testimonyID } }

    var body: some View {
        MemoriaScreen(eyebrow: item?.category ?? "Témoignage", title: item?.title ?? "Témoignage", onBack: {
            player.stop()
            dismiss()
        }) {
            if let item {
                Card {
                    Text(testimonyFraming)
                        .font(.subheadline)
                        .foregroundStyle(MemoriaTheme.muted(scheme))
                    if let day = item.occurredOn, !French.formatDay(day).isEmpty {
                        Text(French.formatDay(day))
                            .foregroundStyle(MemoriaTheme.muted(scheme))
                    }
                    if let lovedID = item.lovedOneID {
                        Text(lovedOnes.first { $0.uuid == lovedID && $0.deletedAt == nil }?.name ?? "Ce proche n'est plus sur cet appareil.")
                    }
                    Text(item.text)
                    if let image = PersonAvatar.image(item.photoFilename) {
                        Button { viewer = image } label: {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFill()
                                .frame(maxWidth: .infinity)
                                .frame(height: 240)
                                .clipped()
                                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Agrandir la photo")
                    }
                    if let filename = item.audioFilename, let url = MediaStore.fileURL(filename) {
                        MemoriaButton(
                            title: player.playingID == item.uuid ? "Pause" : "Écouter",
                            kind: .secondary
                        ) {
                            if let error = player.toggle(id: item.uuid, url: url) {
                                app.showToast(error)
                            }
                        }
                    }
                    if app.configStatus != .ok || !app.sharedReady {
                        Text("Le partage avec les autres membres arrive bientôt. Ce récit reste sur cet appareil.")
                            .font(.subheadline)
                            .foregroundStyle(MemoriaTheme.muted(scheme))
                    } else if app.session == nil {
                        MemoriaButton(title: "Se connecter pour partager", kind: .secondary) { app.open(.account) }
                    } else {
                        MemoriaButton(title: "Partager ce récit", kind: .secondary) {
                            Task { await share(item) }
                        }
                        Text("Le texte partagé reste sans date de fin. La photo et l'audio restent sur cet appareil.")
                            .font(.subheadline)
                            .foregroundStyle(MemoriaTheme.muted(scheme))
                    }
                    WrapLayout(spacing: 8) {
                        MemoriaButton(title: "Modifier", kind: .secondary) {
                            player.stop()
                            onEdit()
                        }
                        MemoriaButton(title: "Supprimer", kind: .danger) { confirmDelete = true }
                    }
                }
            } else {
                Card {
                    Text("Ce témoignage n'est plus sur cet appareil.")
                    MemoriaButton(title: "Retour", kind: .secondary) { dismiss() }
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .onDisappear { player.stop() }
        .alert("Supprimer ce témoignage ?", isPresented: $confirmDelete) {
            Button("Supprimer", role: .destructive) { delete() }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Le texte, la photo et l'audio seront retirés de cet appareil.")
        }
        .fullScreenCover(isPresented: Binding(get: { viewer != nil }, set: { if !$0 { viewer = nil } })) {
            if let viewer {
                PhotoViewer(image: viewer) { self.viewer = nil }
            }
        }
    }

    private func share(_ item: Testimony) async {
        if let error = await app.publishSharedTestimony(
            title: item.title,
            text: item.text,
            category: item.category,
            occurredOn: item.occurredOn
        ) {
            app.showToast(error)
        }
    }

    private func delete() {
        do {
            player.stop()
            try Library.deleteTestimony(testimonyID, journal: journal)
            app.showToast("Témoignage supprimé.")
            dismiss()
        } catch {
            app.showToast((error as? LocalizedError)?.errorDescription ?? "L'enregistrement n'a pas abouti.")
        }
    }
}

struct TestimonyFormView: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    @Environment(Journal.self) private var journal
    @Environment(AppModel.self) private var app
    private var lovedOnes: [LovedOne] { journal.lovedOnes.filter { $0.deletedAt == nil }.sorted { $0.updatedAt > $1.updatedAt } }
    let testimonyID: UUID?
    let onSaved: () -> Void

    @State private var category = TestimonyCategory.evp.rawValue
    @State private var title = ""
    @State private var text = ""
    @State private var day: String?
    @State private var lovedSelection = ""
    @State private var existingAudio: String?
    @State private var newAudio: Data?
    @State private var audioExt = "m4a"
    @State private var removeAudio = false
    @State private var previewURL: URL?
    @State private var existingPhoto: String?
    @State private var newJPEG: Data?
    @State private var removePhoto = false
    @State private var photoItem: PhotosPickerItem?
    @State private var importing = false
    @State private var formError = ""
    @State private var confirmLeave = false
    @State private var didLoad = false
    @State private var original = ""
    @State private var recorder = VoiceCapture()
    @State private var player = VoicePlayer()

    private var people: [LovedOne] { lovedOnes.filter { $0.deletedAt == nil } }

    var body: some View {
        MemoriaScreen(
            eyebrow: "Témoignages",
            title: testimonyID == nil ? "Nouveau témoignage" : "Modifier le témoignage",
            onBack: attemptLeave
        ) {
            Text(testimonyFraming)
                .font(.subheadline)
                .foregroundStyle(MemoriaTheme.muted(scheme))
            Text("Catégorie").font(.body.weight(.bold))
            WrapLayout(spacing: 8) {
                ForEach(TestimonyCategory.allCases) { item in
                    Button(item.rawValue) { category = item.rawValue }
                        .font(.body)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 44)
                        .foregroundStyle(category == item.rawValue ? MemoriaTheme.accentInk(scheme) : MemoriaTheme.ink(scheme))
                        .background(category == item.rawValue ? MemoriaTheme.accent(scheme) : Color.clear, in: Capsule())
                        .overlay(Capsule().stroke(category == item.rawValue ? Color.clear : MemoriaTheme.lineStrong(scheme), lineWidth: 1))
                        .buttonStyle(.plain)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Titre").font(.body.weight(.bold))
                TextField("Titre", text: $title)
                    .textInputAutocapitalization(.sentences)
                    .inputChrome()
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Ton récit").font(.body.weight(.bold))
                MemoriaEditor(text: $text, axisMin: 160)
            }
            OptionalDateField(title: "Date (facultatif)", iso: $day, maximum: Date())
            VStack(alignment: .leading, spacing: 8) {
                Text("Lien avec un proche (facultatif)").font(.body.weight(.bold))
                Picker("Proche", selection: $lovedSelection) {
                    Text("Aucun").tag("")
                    ForEach(people) { person in
                        Text(person.name).tag(person.uuid.uuidString)
                    }
                }
                .pickerStyle(.menu)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Audio (facultatif)").font(.body.weight(.bold))
                Text("Un enregistrement au micro, ou un fichier déjà sur l'appareil. Il reste ici.")
                    .font(.subheadline)
                    .foregroundStyle(MemoriaTheme.muted(scheme))
                if recorder.isRecording {
                    Text("Enregistrement \(recorder.clock)")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(MemoriaTheme.danger(scheme))
                    MemoriaButton(title: "Arrêter", kind: .danger) { finishRecording() }
                } else {
                    MemoriaButton(title: "Enregistrer", kind: .secondary) {
                        Task {
                            if let error = await recorder.begin() {
                                app.showToast(error)
                            }
                        }
                    }
                    MemoriaButton(title: "Importer un fichier", kind: .secondary) { importing = true }
                }
                if hasAudio {
                    MemoriaButton(title: player.playingID == previewID ? "Pause" : "Écouter", kind: .ghost) {
                        playDraft()
                    }
                    MemoriaButton(title: "Retirer l'audio", kind: .ghost) {
                        player.stop()
                        newAudio = nil
                        removeAudio = true
                        clearPreview()
                    }
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Photo (facultatif)").font(.body.weight(.bold))
                if let preview {
                    Image(uiImage: preview)
                        .resizable()
                        .scaledToFill()
                        .frame(maxWidth: .infinity)
                        .frame(height: 200)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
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
                    do {
                        newJPEG = try MediaStore.compress(data)
                        removePhoto = false
                    } catch {
                        app.showToast((error as? LocalizedError)?.errorDescription ?? "Cette photo n'a pas pu être lue. Essaie un JPEG ou un PNG.")
                    }
                }
            }
            if !formError.isEmpty { FormErrorText(message: formError) }
            MemoriaButton(title: testimonyID == nil ? "Enregistrer" : "Enregistrer les modifications", fills: true) {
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
        .fileImporter(isPresented: $importing, allowedContentTypes: [.audio, .mpeg4Audio, .mp3]) { result in
            switch result {
            case .success(let url):
                do {
                    let loaded = try MediaStore.loadAudio(from: url)
                    storeAudio(loaded.data, ext: loaded.ext)
                } catch {
                    app.showToast((error as? LocalizedError)?.errorDescription ?? "Ce fichier audio n'a pas pu être lu.")
                }
            case .failure(_):
                app.showToast("Ce fichier audio n'a pas pu être lu.")
            }
        }
        .alert("Abandonner les modifications ?", isPresented: $confirmLeave) {
            Button("Abandonner", role: .destructive) { close() }
            Button("Continuer", role: .cancel) {}
        } message: {
            Text("Ce qui n'est pas enregistré sera perdu.")
        }
    }

    private var previewID: UUID { testimonyID ?? Self.draftPlayerID }
    private static let draftPlayerID = UUID(uuidString: "00000000-0000-0000-0000-000000000001") ?? UUID()

    private var hasAudio: Bool {
        if newAudio != nil { return true }
        if removeAudio { return false }
        return existingAudio != nil
    }

    private var preview: UIImage? {
        if let newJPEG, let image = UIImage(data: newJPEG) { return image }
        if removePhoto { return nil }
        return PersonAvatar.image(existingPhoto)
    }

    private var isDirty: Bool {
        let snapshot = [category, title, text, day ?? "", lovedSelection, removeAudio ? "ra" : "", newAudio == nil ? "" : "na", removePhoto ? "rp" : "", newJPEG == nil ? "" : "np"].joined(separator: "|")
        return snapshot != original
    }

    private func load() {
        guard !didLoad else { return }
        didLoad = true
        if let testimonyID, let item = Library.testimonies(journal).first(where: { $0.uuid == testimonyID }) {
            category = item.category
            title = item.title
            text = item.text
            day = item.occurredOn
            lovedSelection = item.lovedOneID?.uuidString ?? ""
            existingAudio = item.audioFilename
            existingPhoto = item.photoFilename
        }
        original = [category, title, text, day ?? "", lovedSelection, "", "", "", ""].joined(separator: "|")
    }

    private func attemptLeave() {
        if recorder.isRecording { _ = recorder.stop() }
        if isDirty {
            confirmLeave = true
        } else {
            close()
        }
    }

    private func finishRecording() {
        guard let data = recorder.stop() else {
            app.showToast("L'enregistrement n'a pas pu être gardé.")
            return
        }
        storeAudio(data, ext: "m4a")
    }

    private func storeAudio(_ data: Data, ext: String) {
        if data.count > MediaStore.maxAudioBytes {
            app.showToast(LibraryError.audioSize.errorDescription ?? "Ce fichier audio est trop lourd (25 Mo maximum).")
            return
        }
        newAudio = data
        audioExt = ext
        removeAudio = false
        clearPreview()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("memoria-preview-\(UUID().uuidString).\(ext)")
        try? data.write(to: url)
        previewURL = url
    }

    private func playDraft() {
        if let previewURL {
            if let error = player.toggle(id: previewID, url: previewURL) {
                app.showToast(error)
            }
            return
        }
        if let existingAudio, let url = MediaStore.fileURL(existingAudio), !removeAudio {
            if let error = player.toggle(id: previewID, url: url) {
                app.showToast(error)
            }
        }
    }

    private func clearPreview() {
        if let previewURL {
            try? FileManager.default.removeItem(at: previewURL)
        }
        previewURL = nil
    }

    private func takePhoto(_ item: PhotosPickerItem) async {
        do {
            let data = try await PhotoIntake.data(from: item)
            newJPEG = try MediaStore.compress(data)
            removePhoto = false
        } catch {
            app.showToast((error as? LocalizedError)?.errorDescription ?? "Cette photo n'a pas pu être lue. Essaie un JPEG ou un PNG.")
        }
    }

    private func close() {
        if recorder.isRecording { _ = recorder.stop() }
        player.stop()
        clearPreview()
        dismiss()
    }

    private func save() {
        if recorder.isRecording, let data = recorder.stop() {
            newAudio = data
            audioExt = "m4a"
            removeAudio = false
        }
        let lovedID = UUID(uuidString: lovedSelection).flatMap { id in
            people.contains { $0.uuid == id } ? id : nil
        }
        do {
            _ = try Library.saveTestimony(
                TestimonyDraft(
                    category: category,
                    title: title,
                    text: text,
                    occurredOn: day,
                    lovedOneID: lovedID,
                    keepAudio: existingAudio,
                    newAudio: newAudio,
                    audioExt: audioExt,
                    removeAudio: removeAudio && newAudio == nil,
                    newJPEG: newJPEG,
                    removePhoto: removePhoto && newJPEG == nil
                ),
                existingID: testimonyID,
                journal: journal
            )
            app.showToast(testimonyID == nil ? "Témoignage enregistré." : "Témoignage modifié.")
            player.stop()
            clearPreview()
            onSaved()
        } catch {
            formError = (error as? LocalizedError)?.errorDescription ?? "L'enregistrement n'a pas abouti."
        }
    }
}
