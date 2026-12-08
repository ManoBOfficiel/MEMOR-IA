import Foundation

struct LovedOne: Codable, Identifiable, Hashable {
    var uuid: UUID
    var name: String
    var relation: String
    var birthDate: String?
    var deathDate: String?
    var photoFilename: String?
    var createdAt: Date
    var updatedAt: Date
    var deletedAt: Date?
    var syncState: String

    var id: UUID { uuid }

    init(
        id: UUID = UUID(),
        name: String = "",
        relation: String = "",
        birthDate: String? = nil,
        deathDate: String? = nil,
        photoFilename: String? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        deletedAt: Date? = nil,
        syncState: String = "pending"
    ) {
        self.uuid = id
        self.name = name
        self.relation = relation
        self.birthDate = birthDate
        self.deathDate = deathDate
        self.photoFilename = photoFilename
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
        self.syncState = syncState
    }
}

struct MemoryEntry: Codable, Identifiable, Hashable {
    var uuid: UUID
    var lovedOneID: UUID
    var text: String
    var memoryDate: String?
    var photoFilenames: [String]
    var createdAt: Date
    var updatedAt: Date
    var deletedAt: Date?
    var syncState: String

    var id: UUID { uuid }

    init(
        id: UUID = UUID(),
        lovedOneID: UUID,
        text: String = "",
        memoryDate: String? = nil,
        photoFilenames: [String] = [],
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        deletedAt: Date? = nil,
        syncState: String = "pending"
    ) {
        self.uuid = id
        self.lovedOneID = lovedOneID
        self.text = text
        self.memoryDate = memoryDate
        self.photoFilenames = photoFilenames
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
        self.syncState = syncState
    }
}

struct GuestbookEntry: Codable, Identifiable, Hashable {
    var uuid: UUID
    var lovedOneID: UUID
    var authorName: String
    var message: String
    var createdAt: Date
    var updatedAt: Date
    var deletedAt: Date?
    var syncState: String

    var id: UUID { uuid }

    init(
        id: UUID = UUID(),
        lovedOneID: UUID,
        authorName: String = "Anonyme",
        message: String = "",
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        deletedAt: Date? = nil,
        syncState: String = "pending"
    ) {
        self.uuid = id
        self.lovedOneID = lovedOneID
        self.authorName = authorName
        self.message = message
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
        self.syncState = syncState
    }
}

struct ChatTurn: Codable, Identifiable, Hashable {
    var uuid: UUID
    var role: String
    var content: String
    var crisis: Bool
    var createdAt: Date

    var id: UUID { uuid }

    init(
        id: UUID = UUID(),
        role: String,
        content: String,
        crisis: Bool = false,
        createdAt: Date = Date()
    ) {
        self.uuid = id
        self.role = role
        self.content = content
        self.crisis = crisis
        self.createdAt = createdAt
    }
}

struct Testimony: Codable, Identifiable, Hashable {
    var uuid: UUID
    var category: String
    var title: String
    var text: String
    var occurredOn: String?
    var lovedOneID: UUID?
    var audioFilename: String?
    var photoFilename: String?
    var createdAt: Date
    var updatedAt: Date

    var id: UUID { uuid }

    init(
        id: UUID = UUID(),
        category: String,
        title: String = "",
        text: String = "",
        occurredOn: String? = nil,
        lovedOneID: UUID? = nil,
        audioFilename: String? = nil,
        photoFilename: String? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.uuid = id
        self.category = category
        self.title = title
        self.text = text
        self.occurredOn = occurredOn
        self.lovedOneID = lovedOneID
        self.audioFilename = audioFilename
        self.photoFilename = photoFilename
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

enum TestimonyCategory: String, CaseIterable, Identifiable {
    case evp = "EVP et TCI"
    case astral = "Voyages astraux"
    case faith = "Témoignages de foi"
    case signs = "Signes reçus"

    var id: String { rawValue }

    static func matches(_ value: String) -> TestimonyCategory? {
        allCases.first { $0.rawValue == value }
    }
}

enum LibraryError: LocalizedError {
    case name
    case relation
    case dates
    case memory
    case photos
    case message
    case format
    case size
    case audioSize
    case audioFormat
    case title
    case category
    case testimony
    case missing
    case saveFailed

    var errorDescription: String? {
        switch self {
        case .name: "Indique un prénom ou un nom."
        case .relation: "Indique ton lien avec cette personne."
        case .dates: "La date de décès est antérieure à la date de naissance."
        case .memory: "Ajoute quelques mots ou une photo."
        case .photos: "Quatre photos au maximum par souvenir."
        case .message: "Écris quelques mots pour le livre d'or."
        case .format: "Cette photo n'a pas pu être lue. Essaie un JPEG ou un PNG."
        case .size: "Cette photo est trop lourde (20 Mo maximum)."
        case .audioSize: "Ce fichier audio est trop lourd (25 Mo maximum)."
        case .audioFormat: "Ce fichier audio n'a pas pu être lu."
        case .title: "Indique un titre."
        case .category: "Choisis une catégorie."
        case .testimony: "Écris le témoignage."
        case .missing: "Ce contenu n'est plus disponible."
        case .saveFailed: "L'enregistrement n'a pas abouti."
        }
    }
}
