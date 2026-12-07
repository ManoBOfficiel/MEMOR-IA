import SwiftUI

@main
struct MemorIAApp: App {
    @State private var appModel = AppModel()
    @State private var journal = Journal()
    @State private var launchError: String?
    @State private var didLoadJournal = false

    var body: some Scene {
        WindowGroup {
            Group {
                if let launchError {
                    LaunchErrorView(message: launchError) {
                        journal.discardUnreadableFile()
                        self.launchError = nil
                    }
                } else {
                    RootView(storeDegraded: journal.degraded)
                        .environment(appModel)
                        .environment(journal)
                        .environment(\.locale, Locale(identifier: "fr_FR"))
                }
            }
            .onAppear {
                guard !didLoadJournal else { return }
                didLoadJournal = true
                if let message = journal.load() {
                    launchError = message
                }
            }
            .onOpenURL { url in
                Task { await appModel.handle(url: url) }
            }
        }
    }
}

struct LaunchErrorView: View {
    let message: String
    let continueAnyway: () -> Void

    var body: some View {
        ZStack {
            Color(red: 232 / 255, green: 210 / 255, blue: 184 / 255).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 16) {
                Text("Memor'ia n'a pas pu ouvrir les souvenirs")
                    .font(.system(size: 28, weight: .semibold, design: .serif))
                Text(message)
                Text("Tu peux continuer avec un carnet vide. L'ancien fichier est mis de côté dans l'app, il n'est pas détruit.")
                Button("Continuer quand même", action: continueAnyway)
                    .buttonStyle(.borderedProminent)
            }
            .padding(24)
            .frame(maxWidth: 560, alignment: .leading)
        }
    }
}
