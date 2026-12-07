import SwiftData
import SwiftUI

@main
struct MemorIAApp: App {
    @State private var appModel = AppModel()
    private let store = MemoriaStore()

    var body: some Scene {
        WindowGroup {
            RootView(storeDegraded: store.degraded)
                .modelContainer(store.container)
                .environment(appModel)
                .environment(\.locale, Locale(identifier: "fr_FR"))
                .onOpenURL { url in
                    Task { await appModel.handle(url: url) }
                }
        }
    }
}

enum MemoriaContainer {
    static func make(inMemory: Bool) throws -> ModelContainer {
        let schema = Schema([
            LovedOne.self,
            MemoryEntry.self,
            GuestbookEntry.self,
            ChatTurn.self,
            Testimony.self
        ])
        let configuration = ModelConfiguration(
            "Memoria",
            schema: schema,
            isStoredInMemoryOnly: inMemory,
            cloudKitDatabase: .none
        )
        return try ModelContainer(schema: schema, configurations: [configuration])
    }
}

final class MemoriaStore {
    let container: ModelContainer
    let degraded: Bool

    init() {
        if let container = try? MemoriaContainer.make(inMemory: false) {
            self.container = container
            degraded = false
            return
        }
        if let container = try? MemoriaContainer.make(inMemory: true) {
            self.container = container
            degraded = true
            return
        }
        fatalError("Le stockage local n'a pas pu s'ouvrir.")
    }
}
