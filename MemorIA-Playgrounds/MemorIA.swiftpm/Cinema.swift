import SwiftUI

struct CinemaFilm: Identifiable, Equatable, Sendable {
    var id: String
    var title: String
    var summary: String
    var youtubeID: String
    var category: String
    var language: String
    var position: Int
    var isPublished: Bool
    var addedBy: String?

    var categoryLabel: String { CinemaCategory.label(category) }

    var thumbnail: URL? {
        URL(string: "https://i.ytimg.com/vi/\(youtubeID)/hqdefault.jpg")
    }
}

enum CinemaCategory: String, CaseIterable, Identifiable {
    case jesus = "jesus"
    case god = "dieu"
    case bible = "bible"
    case testimony = "temoignage"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .jesus: "Jésus-Christ"
        case .god: "Dieu"
        case .bible: "Bible"
        case .testimony: "Témoignages"
        }
    }

    static func label(_ raw: String) -> String {
        CinemaCategory(rawValue: raw)?.title ?? raw
    }
}

extension RemoteClient {
    func loadCinemaFilms(admin: Bool) async throws -> [CinemaFilm] {
        let select = "id,title,description,youtube_id,category,language,position,is_published,added_by,created_at,updated_at"
        var extra = [
            URLQueryItem(name: "order", value: "position.asc"),
            URLQueryItem(name: "limit", value: "200")
        ]
        if !admin {
            extra.append(URLQueryItem(name: "is_published", value: "eq.true"))
        }
        let rows = try await rowsTrying(table: "cinema_films", selects: [select], extra: extra, anon: true)
        return rows.compactMap(CinemaFilm.init(row:)).sorted { $0.position < $1.position }
    }

    func saveCinemaFilm(
        id: String?,
        title: String,
        summary: String,
        youtubeID: String,
        category: String,
        isPublished: Bool,
        position: Int
    ) async throws {
        guard let session else { throw RemoteFailure.rejected("Reconnecte-toi.") }
        var payload: [String: Any] = [
            "title": title,
            "description": summary,
            "youtube_id": youtubeID,
            "category": category,
            "language": "fr",
            "position": position,
            "is_published": isPublished,
            "added_by": session.userID
        ]
        if let id {
            payload.removeValue(forKey: "added_by")
            _ = try await rest(
                method: "PATCH",
                table: "cinema_films",
                query: [URLQueryItem(name: "id", value: "eq.\(id)")],
                body: payload,
                prefer: "return=minimal"
            )
        } else {
            _ = try await rest(
                method: "POST",
                table: "cinema_films",
                body: payload,
                prefer: "return=minimal"
            )
        }
    }

    func setCinemaPublished(_ id: String, published: Bool) async throws {
        _ = try await rest(
            method: "PATCH",
            table: "cinema_films",
            query: [URLQueryItem(name: "id", value: "eq.\(id)")],
            body: ["is_published": published],
            prefer: "return=minimal"
        )
    }

    func setCinemaPosition(_ id: String, position: Int) async throws {
        _ = try await rest(
            method: "PATCH",
            table: "cinema_films",
            query: [URLQueryItem(name: "id", value: "eq.\(id)")],
            body: ["position": position],
            prefer: "return=minimal"
        )
    }

    func deleteCinemaFilm(_ id: String) async throws {
        _ = try await rest(
            method: "DELETE",
            table: "cinema_films",
            query: [URLQueryItem(name: "id", value: "eq.\(id)")],
            prefer: "return=minimal"
        )
    }
}

extension CinemaFilm {
    init?(row: [String: Any]) {
        guard let id = row["id"] as? String,
              let title = row["title"] as? String,
              let youtubeID = row["youtube_id"] as? String else { return nil }
        self.id = id
        self.title = title
        self.summary = row["description"] as? String ?? ""
        self.youtubeID = youtubeID
        self.category = row["category"] as? String ?? "jesus"
        self.language = row["language"] as? String ?? "fr"
        if let number = row["position"] as? Int {
            self.position = number
        } else if let number = row["position"] as? Double {
            self.position = Int(number)
        } else {
            self.position = 0
        }
        self.isPublished = RemoteJSON.flag(row["is_published"])
        self.addedBy = row["added_by"] as? String
    }
}

struct CinemaView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.colorScheme) private var scheme
    @State private var filter: String?
    @State private var watching: CinemaFilm?
    @State private var editor: CinemaFilm?
    @State private var creating = false

    var body: some View {
        MemoriaScreen(eyebrow: "Dieu et Jésus-Christ", title: "Cinéma") {
            if !app.cinemaReady {
                Card {
                    Text("Bientôt disponible")
                        .font(.system(size: 22, weight: .semibold, design: .serif))
                    Text("Les films sur Dieu et Jésus-Christ arriveront ici.")
                        .foregroundStyle(MemoriaTheme.muted(scheme))
                }
            } else {
                Text("Des films pour regarder, au calme, ce qui parle de Dieu et de Jésus-Christ.")
                    .foregroundStyle(MemoriaTheme.muted(scheme))
                filters
                if app.isAdmin {
                    MemoriaButton(title: "Ajouter un film", fills: true) { creating = true }
                }
                if visible.isEmpty {
                    Card(centered: true) {
                        EmptyMark()
                        Text("Aucun film dans cette catégorie")
                            .font(.system(size: 22, weight: .semibold, design: .serif))
                    }
                } else {
                    ForEach(visible) { film in
                        filmCard(film)
                    }
                }
            }
        }
        .fullScreenCover(item: $watching) { film in
            CinemaMode(film: film)
        }
        .sheet(isPresented: $creating) {
            CinemaEditor(film: nil) { creating = false }
        }
        .sheet(item: $editor) { film in
            CinemaEditor(film: film) { editor = nil }
        }
    }

    private var filters: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                filterChip(title: "Tous", value: nil)
                ForEach(CinemaCategory.allCases) { item in
                    filterChip(title: item.title, value: item.rawValue)
                }
            }
        }
    }

    private func filterChip(title: String, value: String?) -> some View {
        Button {
            filter = value
        } label: {
            Text(title)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(filter == value ? MemoriaTheme.accentInk(scheme) : MemoriaTheme.ink(scheme))
                .padding(.horizontal, 12)
                .frame(minHeight: 40)
                .background(filter == value ? MemoriaTheme.accent(scheme) : MemoriaTheme.card(scheme), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private var visible: [CinemaFilm] {
        app.films.filter { film in
            (app.isAdmin || film.isPublished) && (filter == nil || film.category == filter)
        }
    }

    private func filmCard(_ film: CinemaFilm) -> some View {
        Card {
            Button {
                watching = film
            } label: {
                VStack(alignment: .leading, spacing: 8) {
                    if let thumbnail = film.thumbnail {
                        AsyncImage(url: thumbnail) { phase in
                            switch phase {
                            case .success(let image):
                                image.resizable().scaledToFill()
                            default:
                                Rectangle().fill(MemoriaTheme.soft(scheme))
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 180)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    Text(film.categoryLabel)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(MemoriaTheme.accentText(scheme))
                    Text(film.title)
                        .font(.body.weight(.bold))
                        .foregroundStyle(MemoriaTheme.ink(scheme))
                    if !film.summary.isEmpty {
                        Text(film.summary)
                            .font(.subheadline)
                            .foregroundStyle(MemoriaTheme.muted(scheme))
                            .lineLimit(3)
                    }
                    if !film.isPublished {
                        Text("Masqué")
                            .font(.caption.weight(.bold))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            MemoriaButton(title: "Mode cinéma", fills: true) { watching = film }
            if app.isAdmin {
                WrapLayout(spacing: 8) {
                    MemoriaButton(title: "Monter", kind: .secondary) { Task { await app.moveFilm(film, up: true) } }
                    MemoriaButton(title: "Descendre", kind: .secondary) { Task { await app.moveFilm(film, up: false) } }
                    MemoriaButton(title: film.isPublished ? "Masquer" : "Publier", kind: .secondary) {
                        Task { await app.setFilmPublished(film, published: !film.isPublished) }
                    }
                    MemoriaButton(title: "Modifier", kind: .secondary) { editor = film }
                    MemoriaButton(title: "Supprimer", kind: .danger) { Task { await app.deleteFilm(film) } }
                }
            }
        }
    }
}

struct CinemaMode: View {
    let film: CinemaFilm
    @Environment(\.dismiss) private var dismiss
    @State private var chrome = true

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            YouTubePlayer(videoID: film.youtubeID)
                .aspectRatio(16 / 9, contentMode: .fit)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 12)
            if chrome {
                VStack {
                    HStack {
                        Button("Quitter") { dismiss() }
                            .font(.body.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 44)
                            .background(.white.opacity(0.16), in: Capsule())
                        Spacer()
                        Text(film.title)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                    }
                    Spacer()
                }
                .padding(16)
                .transition(.opacity)
            }
        }
        .preferredColorScheme(.dark)
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .contentShape(Rectangle())
        .onTapGesture {
            chrome.toggle()
            scheduleDim()
        }
        .onAppear {
            scheduleDim()
            HallMusic.shared.cinema = true
            HallMusic.shared.refresh()
        }
        .onDisappear {
            HallMusic.shared.cinema = false
            HallMusic.shared.refresh()
        }
        .accessibilityAddTraits(.isModal)
    }

    private func scheduleDim() {
        guard chrome else { return }
        Task {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            if !Task.isCancelled { chrome = false }
        }
    }
}

struct CinemaEditor: View {
    var film: CinemaFilm?
    var onClose: () -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.colorScheme) private var scheme
    @State private var title = ""
    @State private var summary = ""
    @State private var link = ""
    @State private var category = CinemaCategory.jesus.rawValue
    @State private var published = true
    @State private var error = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    TextField("Titre", text: $title).inputChrome()
                    TextField("Adresse YouTube", text: $link)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .inputChrome()
                    MemoriaEditor(text: $summary, axisMin: 90)
                    Picker("Catégorie", selection: $category) {
                        ForEach(CinemaCategory.allCases) { item in
                            Text(item.title).tag(item.rawValue)
                        }
                    }
                    Toggle("Publié", isOn: $published)
                    if !error.isEmpty { FormErrorText(message: error) }
                    MemoriaButton(title: film == nil ? "Ajouter" : "Enregistrer", fills: true) {
                        Task { await save() }
                    }
                }
                .padding(18)
            }
            .background(MemoriaTheme.background(scheme))
            .navigationTitle(film == nil ? "Nouveau film" : "Modifier le film")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer", action: onClose)
                }
            }
        }
        .onAppear {
            if let film {
                title = film.title
                summary = film.summary
                link = film.youtubeID
                category = film.category
                published = film.isPublished
            }
        }
    }

    private func save() async {
        if let message = await app.saveFilm(
            id: film?.id,
            title: title,
            summary: summary,
            link: link,
            category: category,
            published: published,
            position: film?.position
        ) {
            error = message
        } else {
            onClose()
        }
    }
}
