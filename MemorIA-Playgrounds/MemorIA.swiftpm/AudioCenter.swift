import AVFoundation
import Foundation
import Observation

@MainActor
@Observable
final class VoiceCapture {
    var isRecording = false
    var seconds = 0
    @ObservationIgnored private var recorder: AVAudioRecorder?
    @ObservationIgnored private var fileURL: URL?
    @ObservationIgnored private var loop: Task<Void, Never>?

    func begin() async -> String? {
        if isRecording { return nil }
        let granted = await Self.requestPermission()
        if !granted {
            return "Le micro n'est pas autorisé. Tu peux l'activer dans Réglages, ou importer un fichier audio."
        }
        do {
            let session = AVAudioSession.sharedInstance()
            do {
                try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
            } catch {
                try session.setCategory(.playAndRecord, mode: .default)
            }
            try session.setActive(true)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).m4a")
            let settings: [String: Any] = [
                AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                AVSampleRateKey: 44_100,
                AVNumberOfChannelsKey: 1,
                AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue
            ]
            let recorder = try AVAudioRecorder(url: url, settings: settings)
            recorder.prepareToRecord()
            guard recorder.record() else { return "L'enregistrement n'a pas pu commencer." }
            self.recorder = recorder
            fileURL = url
            seconds = 0
            isRecording = true
            HallMusic.shared.souvenir = true
            HallMusic.shared.refresh()
            loop = Task { @MainActor in
                while !Task.isCancelled && self.isRecording && self.seconds < 600 {
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    if Task.isCancelled || !self.isRecording { break }
                    self.seconds += 1
                    if self.seconds >= 600 {
                        _ = self.stop()
                    }
                }
            }
            return nil
        } catch {
            return "L'enregistrement n'a pas pu commencer."
        }
    }

    func stop() -> Data? {
        recorder?.stop()
        recorder = nil
        isRecording = false
        loop?.cancel()
        loop = nil
        defer {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            HallMusic.shared.souvenir = false
            HallMusic.shared.refresh()
        }
        guard let fileURL else { return nil }
        let data = try? Data(contentsOf: fileURL)
        try? FileManager.default.removeItem(at: fileURL)
        self.fileURL = nil
        if let data, data.count > MediaStore.maxAudioBytes { return nil }
        return data
    }

    var clock: String {
        String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    nonisolated private static func requestPermission() async -> Bool {
        await withCheckedContinuation { continuation in
            AVAudioApplication.requestRecordPermission { granted in
                continuation.resume(returning: granted)
            }
        }
    }
}

@MainActor
@Observable
final class VoicePlayer {
    var playingID: UUID?
    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var watch: Task<Void, Never>?

    func toggle(id: UUID, url: URL) -> String? {
        if playingID == id {
            stop()
            return nil
        }
        stop()
        HallMusic.shared.souvenir = true
        HallMusic.shared.refresh()
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try AVAudioSession.sharedInstance().setActive(true)
            let next = try AVAudioPlayer(contentsOf: url)
            next.prepareToPlay()
            guard next.play() else { return "Cette piste n'a pas pu être lue." }
            player = next
            playingID = id
            watch = Task { @MainActor in
                while !Task.isCancelled && self.playingID == id {
                    try? await Task.sleep(nanoseconds: 250_000_000)
                    if self.player?.isPlaying != true && self.playingID == id {
                        self.stop()
                        break
                    }
                }
            }
            return nil
        } catch {
            stop()
            return "Cette piste n'a pas pu être lue."
        }
    }

    func stop() {
        watch?.cancel()
        watch = nil
        player?.stop()
        player = nil
        playingID = nil
        HallMusic.shared.souvenir = false
        HallMusic.shared.refresh()
    }
}
