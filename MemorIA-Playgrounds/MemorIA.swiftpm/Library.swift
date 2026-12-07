import Foundation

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
    static func lovedOnes(_ journal: Journal) -> [LovedOne] {
        journal.lovedOnes
            .filter { $0.deletedAt == nil }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    static func memories(of personID: UUID, _ journal: Journal) -> [MemoryEntry] {
        journal.memories
            .filter { $0.deletedAt == nil && $0.lovedOneID == personID }
            .sorted { sortKey($0) > sortKey($1) }
    }

    static func notes(of personID: UUID, _ journal: Journal) -> [GuestbookEntry] {
        journal.notes
            .filter { $0.deletedAt == nil && $0.lovedOneID == personID }
            .sorted { $0.createdAt > $1.createdAt }
    }

    static func testimonies(_ journal: Journal) -> [Testimony] {
        journal.testimonies.sorted { $0.updatedAt > $1.updatedAt }
    }

    static func chat(_ journal: Journal) -> [ChatTurn] {
        journal.chat.sorted { $0.createdAt < $1.createdAt }
    }

    static func person(_ id: UUID, _ journal: Journal) -> LovedOne? {
        lovedOnes(journal).first { $0.uuid == id }
    }

    @discardableResult
    static func saveLovedOne(_ draft: LovedOneDraft, existingID: UUID?, journal: Journal) throws -> LovedOne {
        let name = French.cleanLine(draft.name, max: 80)
        let relation = French.cleanLine(draft.relation, max: 40)
        if name.isEmpty { throw LibraryError.name }
        if relation.isEmpty { throw LibraryError.relation }
        let birth = blankToNil(draft.birthDate)
        let death = blankToNil(draft.deathDate)
        if !Safety.datesAreOrdered(birth, death) { throw LibraryError.dates }
        let existing = existingID.flatMap { person($0, journal) }
        if existingID != nil && existing == nil { throw LibraryError.missing }
        var record = existing ?? LovedOne()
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
        if existing == nil {
            record.createdAt = record.updatedAt
        }
        do {
            try journal.putLoved(record)
        } catch {
            if let createdFile { MediaStore.remove(createdFile) }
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

    static func deleteLovedOne(_ id: UUID, journal: Journal) throws {
        guard var record = journal.lovedOnes.first(where: { $0.uuid == id && $0.deletedAt == nil }) else { return }
        let now = Date()
        record.deletedAt = now
        record.updatedAt = now
        record.syncState = "pending"
        let photo = record.photoFilename
        record.photoFilename = nil
        var memories = journal.memories
        var notes = journal.notes
        let photos = memories.filter { $0.lovedOneID == id && $0.deletedAt == nil }.flatMap(\.photoFilenames)
        for index in memories.indices where memories[index].lovedOneID == id && memories[index].deletedAt == nil {
            memories[index].deletedAt = now
            memories[index].updatedAt = now
            memories[index].syncState = "pending"
            memories[index].photoFilenames = []
        }
        for index in notes.indices where notes[index].lovedOneID == id && notes[index].deletedAt == nil {
            notes[index].deletedAt = now
            notes[index].updatedAt = now
            notes[index].syncState = "pending"
        }
        let previousLoved = journal.lovedOnes
        let previousMemories = journal.memories
        let previousNotes = journal.notes
        journal.memories = memories
        journal.notes = notes
        if let index = journal.lovedOnes.firstIndex(where: { $0.uuid == record.uuid }) {
            journal.lovedOnes[index] = record
        }
        do {
            try journal.persist()
        } catch {
            journal.lovedOnes = previousLoved
            journal.memories = previousMemories
            journal.notes = previousNotes
            throw LibraryError.saveFailed
        }
        MediaStore.remove(photo)
        for filename in photos { MediaStore.remove(filename) }
    }

    @discardableResult
    static func saveMemory(_ draft: MemoryDraft, existingID: UUID?, lovedOneID: UUID, journal: Journal) throws -> MemoryEntry {
        let text = French.cleanText(draft.text, max: 4000)
        let keep = draft.keep.filter { !$0.isEmpty }
        if text.isEmpty && keep.isEmpty && draft.newJPEGs.isEmpty { throw LibraryError.memory }
        if keep.count + draft.newJPEGs.count > 4 { throw LibraryError.photos }
        guard person(lovedOneID, journal) != nil else { throw LibraryError.missing }
        let existing = existingID.flatMap { id in
            journal.memories.first { $0.uuid == id && $0.deletedAt == nil && $0.lovedOneID == lovedOneID }
        }
        if existingID != nil && existing == nil { throw LibraryError.missing }
        var created: [String] = []
        for jpeg in draft.newJPEGs {
            created.append(try MediaStore.write(jpeg, ext: "jpg"))
        }
        var record = existing ?? MemoryEntry(lovedOneID: lovedOneID)
        let previous = record.photoFilenames
        record.text = text
        record.memoryDate = blankToNil(draft.memoryDate)
        record.photoFilenames = keep + created
        record.updatedAt = Date()
        record.deletedAt = nil
        record.syncState = "pending"
        if existing == nil {
            record.createdAt = record.updatedAt
        }
        if var loved = person(lovedOneID, journal) {
            loved.updatedAt = record.updatedAt
            loved.syncState = "pending"
            replaceLoved(loved, in: journal)
        }
        do {
            try journal.putMemory(record)
        } catch {
            for filename in created { MediaStore.remove(filename) }
            throw LibraryError.saveFailed
        }
        let retained = Set(record.photoFilenames)
        for filename in previous where !retained.contains(filename) {
            MediaStore.remove(filename)
        }
        return record
    }

    static func deleteMemory(_ id: UUID, journal: Journal) throws {
        guard var memory = journal.memories.first(where: { $0.uuid == id && $0.deletedAt == nil }) else { return }
        let now = Date()
        let photos = memory.photoFilenames
        memory.deletedAt = now
        memory.updatedAt = now
        memory.syncState = "pending"
        memory.photoFilenames = []
        do {
            try journal.putMemory(memory)
        } catch {
            throw LibraryError.saveFailed
        }
        for filename in photos { MediaStore.remove(filename) }
    }

    @discardableResult
    static func saveGuest(_ draft: GuestDraft, existingID: UUID?, lovedOneID: UUID, journal: Journal) throws -> GuestbookEntry {
        let message = French.cleanText(draft.message, max: 1000)
        let author = French.cleanLine(draft.author, max: 40)
        if message.isEmpty { throw LibraryError.message }
        guard person(lovedOneID, journal) != nil else { throw LibraryError.missing }
        let existing = existingID.flatMap { id in
            journal.notes.first { $0.uuid == id && $0.deletedAt == nil && $0.lovedOneID == lovedOneID }
        }
        if existingID != nil && existing == nil { throw LibraryError.missing }
        var record = existing ?? GuestbookEntry(lovedOneID: lovedOneID)
        record.authorName = author.isEmpty ? "Anonyme" : author
        record.message = message
        record.updatedAt = Date()
        record.deletedAt = nil
        record.syncState = "pending"
        if existing == nil {
            record.createdAt = record.updatedAt
        }
        if var loved = person(lovedOneID, journal) {
            loved.updatedAt = record.updatedAt
            loved.syncState = "pending"
            replaceLoved(loved, in: journal)
        }
        do {
            try journal.putNote(record)
        } catch {
            throw LibraryError.saveFailed
        }
        return record
    }

    static func deleteGuest(_ id: UUID, journal: Journal) throws {
        guard var note = journal.notes.first(where: { $0.uuid == id && $0.deletedAt == nil }) else { return }
        let now = Date()
        note.deletedAt = now
        note.updatedAt = now
        note.syncState = "pending"
        do {
            try journal.putNote(note)
        } catch {
            throw LibraryError.saveFailed
        }
    }

    @discardableResult
    static func addChat(role: String, content: String, crisis: Bool, journal: Journal) throws -> ChatTurn {
        let row = ChatTurn(role: role, content: French.cleanText(content, max: 4000), crisis: crisis)
        journal.chat.append(row)
        do {
            try journal.persist()
        } catch {
            journal.chat.removeAll { $0.uuid == row.uuid }
            throw LibraryError.saveFailed
        }
        return row
    }

    static func clearChat(_ journal: Journal) throws {
        let previous = journal.chat
        journal.chat = []
        do {
            try journal.persist()
        } catch {
            journal.chat = previous
            throw LibraryError.saveFailed
        }
    }

    @discardableResult
    static func saveTestimony(_ draft: TestimonyDraft, existingID: UUID?, journal: Journal) throws -> Testimony {
        guard TestimonyCategory.matches(draft.category) != nil else { throw LibraryError.category }
        let title = French.cleanLine(draft.title, max: 120)
        let text = French.cleanText(draft.text, max: 4000)
        if title.isEmpty { throw LibraryError.title }
        if text.isEmpty { throw LibraryError.testimony }
        let existing = existingID.flatMap { id in testimonies(journal).first { $0.uuid == id } }
        if existingID != nil && existing == nil { throw LibraryError.missing }
        if let lovedID = draft.lovedOneID, person(lovedID, journal) == nil {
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
        var record = existing ?? Testimony(category: draft.category)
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
        if existing == nil {
            record.createdAt = record.updatedAt
        }
        do {
            try journal.putTestimony(record)
        } catch {
            MediaStore.remove(createdAudio)
            MediaStore.remove(createdPhoto)
            throw LibraryError.saveFailed
        }
        if record.audioFilename != previousAudio { MediaStore.remove(previousAudio) }
        if record.photoFilename != previousPhoto { MediaStore.remove(previousPhoto) }
        return record
    }

    static func deleteTestimony(_ id: UUID, journal: Journal) throws {
        guard let record = journal.testimonies.first(where: { $0.uuid == id }) else { return }
        let audio = record.audioFilename
        let photo = record.photoFilename
        let previous = journal.testimonies
        journal.testimonies.removeAll { $0.uuid == id }
        do {
            try journal.persist()
        } catch {
            journal.testimonies = previous
            throw LibraryError.saveFailed
        }
        MediaStore.remove(audio)
        MediaStore.remove(photo)
    }

    private static func replaceLoved(_ item: LovedOne, in journal: Journal) {
        if let index = journal.lovedOnes.firstIndex(where: { $0.uuid == item.uuid }) {
            journal.lovedOnes[index] = item
        }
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

extension Journal {
    func putLoved(_ item: LovedOne) throws {
        let previous = lovedOnes
        if let index = lovedOnes.firstIndex(where: { $0.uuid == item.uuid }) {
            lovedOnes[index] = item
        } else {
            lovedOnes.append(item)
        }
        do {
            try persist()
        } catch {
            lovedOnes = previous
            throw error
        }
    }

    func putMemory(_ item: MemoryEntry) throws {
        let previous = memories
        if let index = memories.firstIndex(where: { $0.uuid == item.uuid }) {
            memories[index] = item
        } else {
            memories.append(item)
        }
        do {
            try persist()
        } catch {
            memories = previous
            throw error
        }
    }

    func putNote(_ item: GuestbookEntry) throws {
        let previous = notes
        if let index = notes.firstIndex(where: { $0.uuid == item.uuid }) {
            notes[index] = item
        } else {
            notes.append(item)
        }
        do {
            try persist()
        } catch {
            notes = previous
            throw error
        }
    }

    func putTestimony(_ item: Testimony) throws {
        let previous = testimonies
        if let index = testimonies.firstIndex(where: { $0.uuid == item.uuid }) {
            testimonies[index] = item
        } else {
            testimonies.append(item)
        }
        do {
            try persist()
        } catch {
            testimonies = previous
            throw error
        }
    }
}
