import AVFoundation
import SwiftUI

@MainActor
@Observable
final class HallMusic {
    static let shared = HallMusic()

    var userWants = true
    var cinema = false
    var live = false
    var souvenir = false
    var messe = false
    var foreground = true

    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var fadeToken = 0
    @ObservationIgnored private var lookedUpRemote = false

    private var shouldPlay: Bool {
        userWants && foreground && !cinema && !live && !souvenir && !messe
    }

    func refresh() {
        fadeToken += 1
        let token = fadeToken
        if shouldPlay {
            begin(token)
        } else {
            fadeOut(token)
        }
    }

    private func begin(_ token: Int) {
        guard token == fadeToken else { return }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.ambient, mode: .default)
        try? session.setActive(true)
        if player == nil {
            player = makePlayer()
        }
        guard let player else { return }
        if !player.isPlaying {
            player.volume = 0
            player.numberOfLoops = -1
            player.play()
        }
        player.setVolume(0.25, fadeDuration: 1.6)
    }

    private func fadeOut(_ token: Int) {
        guard let player, player.isPlaying else { return }
        player.setVolume(0, fadeDuration: 0.7)
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 750_000_000)
            guard token == self.fadeToken, !self.shouldPlay else { return }
            player.pause()
        }
    }

    private func makePlayer() -> AVAudioPlayer? {
        if let local = Bundle.main.url(forResource: "handel-hallelujah", withExtension: "m4a"),
           let player = try? AVAudioPlayer(contentsOf: local) {
            player.prepareToPlay()
            return player
        }
        guard !lookedUpRemote,
              let remote = URL(string: "https://manobofficiel.github.io/MEMOR-IA/assets/audio/handel-hallelujah.m4a") else {
            return nil
        }
        lookedUpRemote = true
        let token = fadeToken
        Task { @MainActor in
            await self.fetchRemote(remote, token: token)
        }
        return nil
    }

    private func fetchRemote(_ url: URL, token: Int) async {
        let destination = FileManager.default.temporaryDirectory.appendingPathComponent("handel-hallelujah.m4a")
        do {
            let (downloaded, response) = try await URLSession.shared.download(from: url)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else { return }
            if FileManager.default.fileExists(atPath: destination.path) {
                try? FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.moveItem(at: downloaded, to: destination)
            guard token == fadeToken, shouldPlay else { return }
            player = try AVAudioPlayer(contentsOf: destination)
            player?.prepareToPlay()
            begin(token)
        } catch {
            return
        }
    }
}

struct MusicToggle: View {
    @AppStorage("memoriaMusicEnabled") private var enabled = true
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button {
            enabled.toggle()
            HallMusic.shared.userWants = enabled
            HallMusic.shared.refresh()
        } label: {
            Image(systemName: enabled ? "music.note" : "music.note")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(enabled ? MemoriaTheme.accentInk(scheme) : MemoriaTheme.ink(scheme))
                .frame(width: 44, height: 44)
                .background(enabled ? MemoriaTheme.accent(scheme) : MemoriaTheme.card(scheme), in: Circle())
                .overlay(Circle().stroke(MemoriaTheme.line(scheme), lineWidth: enabled ? 0 : 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(enabled ? "Musique de fond, activée" : "Musique de fond, coupée")
        .onAppear {
            HallMusic.shared.userWants = enabled
            HallMusic.shared.refresh()
        }
        .onChange(of: enabled) { _, value in
            HallMusic.shared.userWants = value
            HallMusic.shared.refresh()
        }
    }
}
