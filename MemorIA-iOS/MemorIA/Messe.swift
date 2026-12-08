import AVFoundation
import SwiftUI

enum MesseChantSource {
    static let address = "https://manobofficiel.github.io/MEMOR-IA/assets/audio/messe-chant.m4a"
    static let picture = "https://manobofficiel.github.io/MEMOR-IA/assets/img/messe-salle.jpg"
}

@MainActor
@Observable
final class MesseChant {
    var playing = false
    var unavailable = false
    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var watch: Task<Void, Never>?
    @ObservationIgnored private var loading = false

    func toggle() async {
        if playing {
            stop()
            return
        }
        unavailable = false
        HallMusic.shared.messe = true
        HallMusic.shared.refresh()
        if player == nil {
            await prepare()
        }
        guard let player else {
            unavailable = true
            releaseMusic()
            return
        }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default)
        try? session.setActive(true)
        player.currentTime = 0
        player.play()
        playing = true
        watch?.cancel()
        watch = Task { @MainActor in
            while !Task.isCancelled && self.playing {
                try? await Task.sleep(nanoseconds: 400_000_000)
                if self.player?.isPlaying != true {
                    self.stop()
                    break
                }
            }
        }
    }

    func stop() {
        watch?.cancel()
        watch = nil
        player?.stop()
        playing = false
        releaseMusic()
    }

    private func releaseMusic() {
        HallMusic.shared.messe = false
        HallMusic.shared.refresh()
    }

    private func prepare() async {
        if loading { return }
        loading = true
        defer { loading = false }
        guard let remote = URL(string: MesseChantSource.address) else { return }
        let destination = FileManager.default.temporaryDirectory.appendingPathComponent("messe-chant.m4a")
        do {
            if !FileManager.default.fileExists(atPath: destination.path) {
                let (downloaded, response) = try await URLSession.shared.download(from: remote)
                guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else { return }
                try? FileManager.default.removeItem(at: destination)
                try FileManager.default.moveItem(at: downloaded, to: destination)
            }
            player = try AVAudioPlayer(contentsOf: destination)
            player?.prepareToPlay()
        } catch {
            player = nil
        }
    }
}

struct MesseView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var chant = MesseChant()
    @State private var zoomed = false

    var body: some View {
        ZStack {
            Color(red: 0.07, green: 0.05, blue: 0.04).ignoresSafeArea()
            MesseHallImage()
                .scaleEffect(reduceMotion ? 1 : (zoomed ? 1.08 : 1))
                .animation(reduceMotion ? nil : .easeInOut(duration: 18).repeatForever(autoreverses: true), value: zoomed)
                .ignoresSafeArea()
            glow
                .ignoresSafeArea()
                .allowsHitTesting(false)
            VStack {
                Text("Messe")
                    .font(.system(size: 34, weight: .semibold, design: .serif))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.45), radius: 8, y: 2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 20)
                    .padding(.trailing, 130)
                Spacer()
                if chant.unavailable {
                    Text("Le chant n'est pas encore disponible.")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.bottom, 8)
                }
                Button {
                    Task { await chant.toggle() }
                } label: {
                    Label(chant.playing ? "Pause" : "Écouter le chant", systemImage: chant.playing ? "pause.fill" : "play.fill")
                        .font(.body.weight(.bold))
                        .foregroundStyle(Color(red: 0.16, green: 0.1, blue: 0.06))
                        .padding(.horizontal, 18)
                        .frame(minHeight: 48)
                        .background(Color(red: 0.93, green: 0.84, blue: 0.62), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(chant.playing ? "Mettre le chant en pause" : "Écouter le chant grégorien")
                .padding(.bottom, 12)
            }
            .padding(.top, 18)
        }
        .onAppear {
            if !reduceMotion { zoomed = true }
        }
        .onDisappear { chant.stop() }
    }

    private var glow: some View {
        RadialGradient(
            colors: [
                Color(red: 1, green: 0.86, blue: 0.55).opacity(reduceMotion ? 0.22 : (zoomed ? 0.38 : 0.16)),
                Color.clear
            ],
            center: .center,
            startRadius: 20,
            endRadius: 280
        )
        .animation(reduceMotion ? nil : .easeInOut(duration: 18).repeatForever(autoreverses: true), value: zoomed)
    }
}

struct MesseHallImage: View {
    var body: some View {
        if let local = UIImage(named: "MesseSalle") {
            Image(uiImage: local)
                .resizable()
                .scaledToFill()
        } else {
            AsyncImage(url: URL(string: MesseChantSource.picture)) { phase in
                switch phase {
                case .success(let image):
                    image.resizable().scaledToFill()
                default:
                    Color(red: 0.07, green: 0.05, blue: 0.04)
                }
            }
        }
    }
}
