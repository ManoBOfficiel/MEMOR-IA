import Foundation
import Observation

struct JournalSnapshot: Codable {
    var lovedOnes: [LovedOne]
    var memories: [MemoryEntry]
    var notes: [GuestbookEntry]
    var chat: [ChatTurn]
    var testimonies: [Testimony]
}

/// Souvenirs dans un fichier JSON du dossier Documents.
/// Pas de SwiftData : Playgrounds sur Mac ferme l'app si le conteneur échoue au lancement.
@MainActor
@Observable
final class Journal {
    var lovedOnes: [LovedOne] = []
    var memories: [MemoryEntry] = []
    var notes: [GuestbookEntry] = []
    var chat: [ChatTurn] = []
    var testimonies: [Testimony] = []
    var degraded = false

    func load() -> String? {
        let url = Self.storeURL
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        do {
            let data = try Data(contentsOf: url)
            let snapshot = try JSONDecoder().decode(JournalSnapshot.self, from: data)
            lovedOnes = snapshot.lovedOnes
            memories = snapshot.memories
            notes = snapshot.notes
            chat = snapshot.chat
            testimonies = snapshot.testimonies
            return nil
        } catch {
            return "Les souvenirs enregistrés n'ont pas pu être lus (\(error.localizedDescription))."
        }
    }

    func discardUnreadableFile() {
        let url = Self.storeURL
        let backup = url.deletingLastPathComponent().appendingPathComponent("memoria-illisible.json")
        if FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.removeItem(at: backup)
            try? FileManager.default.moveItem(at: url, to: backup)
        }
        lovedOnes = []
        memories = []
        notes = []
        chat = []
        testimonies = []
        degraded = true
    }

    func persist() throws {
        let snapshot = JournalSnapshot(
            lovedOnes: lovedOnes,
            memories: memories,
            notes: notes,
            chat: chat,
            testimonies: testimonies
        )
        let data = try JSONEncoder().encode(snapshot)
        let url = Self.storeURL
        let folder = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }

    nonisolated static var documentsDirectory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
    }

    nonisolated static var storeURL: URL {
        documentsDirectory.appendingPathComponent("memoria.json")
    }
}
