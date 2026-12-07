import Foundation
import SwiftData

struct LovedOneDraft {
    var name: String
    var relation: String
    var birthDate: String?
    var deathDate: String?
    var newJPEG: Data?
    var removePhoto: Bool
}

struct MemoryDraft {
    var text: String
    var memoryDate: String?
    var keep: [String]
    var newJPEGs: [Data]
}

struct GuestDraft {
    var author: String
    var message: String
}

struct TestimonyDraft {
    var category: String
    var title: String
    var text: String
    var occurredOn: String?
    var lovedOneID: UUID?
    var keepAudio: String?
    var newAudio: Data?
    var audioExt: String
    var removeAudio: Bool
    var newJPEG: Data?
    var removePhoto: Bool
}

@MainActor
enum Library {
    static func lovedOnes(_ context: ModelContext) -> [LovedOne] {
        fetched(LovedOne.self, context)
            .filter { $0.deletedAt == nil }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    static func memories(of personID: UUID, _ context: ModelContext) -> [MemoryEntry] {
        fetched(MemoryEntry.self, context)
            .filter { $0.deletedAt == nil && $0.lovedOneID == personID }
            .sorted { sortKey($0) > sortKey($1) }
    }

    static func allMemories(_ context: ModelContext) -> [MemoryEntry] {
        fetched(MemoryEntry.self, context).filter { $0.deletedAt == nil }
    }

    static func notes(of personID: UUID, _ context: ModelContext) -> [GuestbookEntry] {
        fetched(GuestbookEntry.self, context)
            .filter { $0.deletedAt == nil && $0.lovedOneID == personID }
            .sorted { $0.createdAt > $1.createdAt }
    }

    static func allNotes(_ context: ModelContext) -> [GuestbookEntry] {
        fetched(GuestbookEntry.self, context)
            .filter { $0.deletedAt == nil }
            .sorted { $0.createdAt > $1.createdAt }
    }

    static func testimonies(_ context: ModelContext) -> [Testimony] {
        fetched(Testimony.self, context).sorted { $0.updatedAt > $1.updatedAt }
    }

    static func chat(_ context: ModelContext) -> [ChatTurn] {
        fetched(ChatTurn.self, context).sorted { $0.createdAt < $1.createdAt }
    }

    static func person(_ id: UUID, _ context: ModelContext) -> LovedOne? {
        lovedOnes(context).first { $0.uuid == id }
    }

    @discardableResult
    static func saveLovedOne(_ draft: LovedOneDraft, existingID: UUID?, context: ModelContext) throws -> LovedOne {
        let name = French.cleanLine(draft.name, max: 80)
        let relation = French.cleanLine(draft.relation, max: 40)
        if name.isEmpty { throw LibraryError.name }
        if relation.isEmpty { throw LibraryError.relation }
        let birth = blankToNil(draft.birthDate)
        let death = blankToNil(draft.deathDate)
        if !Safety.datesAreOrdered(birth, death) { throw LibraryError.dates }
        let existing = existingID.flatMap { person($0, context) }
        if existingID != nil && existing == nil { throw LibraryError.missing }
        let isNew = existing == nil
        let record = existing ?? LovedOne()
        let previousPhoto = record.photoFilename
        var createdFile: String?
        if let jpeg = draft.newJPEG {
            createdFile = try MediaStore.write(jpeg, ext: "jpg")
        }
        record.name = name
        record.relation = relation
        record.birthDate = birth
        record.deathDate = death
        record.updatedAt = Date()
        record.deletedAt = nil
        record.syncState = "pending"
        if let createdFile {
            record.photoFilename = createdFile
        } else if draft.removePhoto {
            record.photoFilename = nil
        }
        if isNew {
            record.createdAt = record.updatedAt
            context.insert(record)
        }
        do {
            try context.save()
        } catch {
            if let createdFile { MediaStore.remove(createdFile) }
            record.photoFilename = previousPhoto
            if isNew { context.delete(record) }
            throw LibraryError.saveFailed
        }
        if let createdFile, let previousPhoto, previousPhoto != createdFile {
            MediaStore.remove(previousPhoto)
        }
        if draft.removePhoto && createdFile == nil {
            MediaStore.remove(previousPhoto)
        }
        return record
    }

    static func deleteLovedOne(_ id: UUID, context: ModelContext) throws {
        guard let record = fetched(LovedOne.self, context).first(where: { $0.uuid == id && $0.deletedAt == nil }) else { return }
        let now = Date()
        record.deletedAt = now
        record.updatedAt = now
        record.syncState = "pending"
        let photo = record.photoFilename
        record.photoFilename = nil
        let memories = fetched(MemoryEntry.self, context).filter { $0.lovedOneID == id && $0.deletedAt == nil }
        let notes = fetched(GuestbookEntry.self, context).filter { $0.lovedOneID == id && $0.deletedAt == nil }
        let photos = memories.flatMap(\.photoFilenames)
        for memory in memories {
            memory.deletedAt = now
            memory.updatedAt = now
            memory.syncState = "pending"
            memory.photoFilenames = []
        }
        for note in notes {
            note.deletedAt = now
            note.updatedAt = now
            note.syncState = "pending"
        }
        do {
            try context.save()
        } catch {
            throw LibraryError.saveFailed
        }
        MediaStore.remove(photo)
        for filename in photos { MediaStore.remove(filename) }
    }

    @discardableResult
    static func saveMemory(_ draft: MemoryDraft, existingID: UUID?, lovedOneID: UUID, context: ModelContext) throws -> MemoryEntry {
        let text = French.cleanText(draft.text, max: 4000)
        let keep = draft.keep.filter { !$0.isEmpty }
        if text.isEmpty && keep.isEmpty && draft.newJPEGs.isEmpty { throw LibraryError.memory }
        if keep.count + draft.newJPEGs.count > 4 { throw LibraryError.photos }
        guard person(lovedOneID, context) != nil else { throw LibraryError.missing }
        let existing = existingID.flatMap { id in
            fetched(MemoryEntry.self, context).first { $0.uuid == id && $0.deletedAt == nil && $0.lovedOneID == lovedOneID }
        }
        if existingID != nil && existing == nil { throw LibraryError.missing }
        var created: [String] = []
        for jpeg in draft.newJPEGs {
            created.append(try MediaStore.write(jpeg, ext: "jpg"))
        }
        let isNew = existing == nil
        let record = existing ?? MemoryEntry(lovedOneID: lovedOneID)
        let previous = record.photoFilenames
        record.text = text
        record.memoryDate = blankToNil(draft.memoryDate)
        record.photoFilenames = keep + created
        record.updatedAt = Date()
        record.deletedAt = nil
        record.syncState = "pending"
        if isNew {
            record.createdAt = record.updatedAt
            context.insert(record)
        }
        if let loved = person(lovedOneID, context) {
            loved.updatedAt = record.updatedAt
            loved.syncState = "pending"
        }
        do {
            try context.save()
        } catch {
            for filename in created { MediaStore.remove(filename) }
            record.photoFilenames = previous
            if isNew { context.delete(record) }
            throw LibraryError.saveFailed
        }
        let retained = Set(record.photoFilenames)
        for filename in previous where !retained.contains(filename) {
            MediaStore.remove(filename)
        }
        return record
    }

    static func deleteMemory(_ id: UUID, context: ModelContext) throws {
        guard let memory = fetched(MemoryEntry.self, context).first(where: { $0.uuid == id && $0.deletedAt == nil }) else { return }
        let now = Date()
        let photos = memory.photoFilenames
        memory.deletedAt = now
        memory.updatedAt = now
        memory.syncState = "pending"
        memory.photoFilenames = []
        do {
            try context.save()
        } catch {
            throw LibraryError.saveFailed
        }
        for filename in photos { MediaStore.remove(filename) }
    }

    @discardableResult
    static func saveGuest(_ draft: GuestDraft, existingID: UUID?, lovedOneID: UUID, context: ModelContext) throws -> GuestbookEntry {
        let message = French.cleanText(draft.message, max: 1000)
        let author = French.cleanLine(draft.author, max: 40)
        if message.isEmpty { throw LibraryError.message }
        guard person(lovedOneID, context) != nil else { throw LibraryError.missing }
        let existing = existingID.flatMap { id in
            fetched(GuestbookEntry.self, context).first { $0.uuid == id && $0.deletedAt == nil && $0.lovedOneID == lovedOneID }
        }
        if existingID != nil && existing == nil { throw LibraryError.missing }
        let isNew = existing == nil
        let record = existing ?? GuestbookEntry(lovedOneID: lovedOneID)
        record.authorName = author.isEmpty ? "Anonyme" : author
        record.message = message
        record.updatedAt = Date()
        record.deletedAt = nil
        record.syncState = "pending"
        if isNew {
            record.createdAt = record.updatedAt
            context.insert(record)
        }
        if let loved = person(lovedOneID, context) {
            loved.updatedAt = record.updatedAt
            loved.syncState = "pending"
        }
        do {
            try context.save()
        } catch {
            if isNew { context.delete(record) }
            throw LibraryError.saveFailed
        }
        return record
    }

    static func deleteGuest(_ id: UUID, context: ModelContext) throws {
        guard let note = fetched(GuestbookEntry.self, context).first(where: { $0.uuid == id && $0.deletedAt == nil }) else { return }
        let now = Date()
        note.deletedAt = now
        note.updatedAt = now
        note.syncState = "pending"
        do {
            try context.save()
        } catch {
            throw LibraryError.saveFailed
        }
    }

    @discardableResult
    static func addChat(role: String, content: String, crisis: Bool, context: ModelContext) throws -> ChatTurn {
        let row = ChatTurn(role: role, content: French.cleanText(content, max: 4000), crisis: crisis)
        context.insert(row)
        let rows = fetched(ChatTurn.self, context).sorted { $0.createdAt < $1.createdAt }
        let overflow = rows.count - 200
        if overflow > 0 {
            for extra in rows.prefix(overflow) where extra.uuid != row.uuid {
                context.delete(extra)
            }
        }
        try context.save()
        return row
    }

    static func clearChat(_ context: ModelContext) throws {
        for row in fetched(ChatTurn.self, context) {
            context.delete(row)
        }
        try context.save()
    }

    @discardableResult
    static func saveTestimony(_ draft: TestimonyDraft, existingID: UUID?, context: ModelContext) throws -> Testimony {
        guard TestimonyCategory.matches(draft.category) != nil else { throw LibraryError.category }
        let title = French.cleanLine(draft.title, max: 120)
        let text = French.cleanText(draft.text, max: 4000)
        if title.isEmpty { throw LibraryError.title }
        if text.isEmpty { throw LibraryError.testimony }
        let existing = existingID.flatMap { id in testimonies(context).first { $0.uuid == id } }
        if existingID != nil && existing == nil { throw LibraryError.missing }
        if let lovedID = draft.lovedOneID, person(lovedID, context) == nil {
            throw LibraryError.missing
        }
        var createdAudio: String?
        if let audio = draft.newAudio {
            createdAudio = try MediaStore.write(audio, ext: draft.audioExt.isEmpty ? "m4a" : draft.audioExt)
        }
        var createdPhoto: String?
        if let jpeg = draft.newJPEG {
            createdPhoto = try MediaStore.write(jpeg, ext: "jpg")
        }
        let isNew = existing == nil
        let record = existing ?? Testimony(category: draft.category)
        let previousAudio = record.audioFilename
        let previousPhoto = record.photoFilename
        record.category = draft.category
        record.title = title
        record.text = text
        record.occurredOn = blankToNil(draft.occurredOn)
        record.lovedOneID = draft.lovedOneID
        record.updatedAt = Date()
        if let createdAudio {
            record.audioFilename = createdAudio
        } else if draft.removeAudio {
            record.audioFilename = nil
        } else {
            record.audioFilename = draft.keepAudio
        }
        if let createdPhoto {
            record.photoFilename = createdPhoto
        } else if draft.removePhoto {
            record.photoFilename = nil
        }
        if isNew {
            record.createdAt = record.updatedAt
            context.insert(record)
        }
        do {
            try context.save()
        } catch {
            MediaStore.remove(createdAudio)
            MediaStore.remove(createdPhoto)
            record.audioFilename = previousAudio
            record.photoFilename = previousPhoto
            if isNew { context.delete(record) }
            throw LibraryError.saveFailed
        }
        if record.audioFilename != previousAudio { MediaStore.remove(previousAudio) }
        if record.photoFilename != previousPhoto { MediaStore.remove(previousPhoto) }
        return record
    }

    static func deleteTestimony(_ id: UUID, context: ModelContext) throws {
        guard let record = testimonies(context).first(where: { $0.uuid == id }) else { return }
        let audio = record.audioFilename
        let photo = record.photoFilename
        context.delete(record)
        do {
            try context.save()
        } catch {
            throw LibraryError.saveFailed
        }
        MediaStore.remove(audio)
        MediaStore.remove(photo)
    }

    private static func fetched<T: PersistentModel>(_ type: T.Type, _ context: ModelContext) -> [T] {
        (try? context.fetch(FetchDescriptor<T>())) ?? []
    }

    private static func sortKey(_ memory: MemoryEntry) -> String {
        if let day = memory.memoryDate, !day.isEmpty { return day }
        return APIDate.string(memory.createdAt)
    }

    private static func blankToNil(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
