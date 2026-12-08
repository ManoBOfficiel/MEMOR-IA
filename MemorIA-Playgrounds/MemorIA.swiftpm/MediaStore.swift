import CoreTransferable
import Foundation
import PhotosUI
import UIKit
import UniformTypeIdentifiers

enum MediaStore {
    static let maxPhotoBytes = 20 * 1024 * 1024
    static let maxAudioBytes = 25 * 1024 * 1024
    static let maxSide: CGFloat = 1600

    static var folder: URL {
        let base = Journal.documentsDirectory
        let url = base.appendingPathComponent("MemoriaMedia", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func fileURL(_ filename: String?) -> URL? {
        guard let filename, !filename.isEmpty else { return nil }
        if filename.contains("/") || filename.contains("..") { return nil }
        return folder.appendingPathComponent(filename)
    }

    static func write(_ data: Data, ext: String) throws -> String {
        let safeExt = ext.lowercased().filter { $0.isLetter || $0.isNumber }
        let name = "\(UUID().uuidString).\(safeExt.isEmpty ? "bin" : safeExt)"
        let url = folder.appendingPathComponent(name)
        try data.write(to: url, options: .atomic)
        return name
    }

    static func readSecurityScoped(_ url: URL) -> Data? {
        let access = url.startAccessingSecurityScopedResource()
        defer {
            if access { url.stopAccessingSecurityScopedResource() }
        }
        return try? Data(contentsOf: url)
    }

    static func remove(_ filename: String?) {
        guard let url = fileURL(filename) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    static func compress(_ data: Data) throws -> Data {
        if data.count > maxPhotoBytes { throw LibraryError.size }
        guard let image = UIImage(data: data) else { throw LibraryError.format }
        let width0 = image.size.width
        let height0 = image.size.height
        if width0 < 1 || height0 < 1 { throw LibraryError.format }
        let scale = min(1, maxSide / max(width0, height0))
        let width = max(1, (width0 * scale).rounded())
        let height = max(1, (height0 * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format)
        let jpeg = renderer.jpegData(withCompressionQuality: 0.82) { _ in
            UIColor.white.setFill()
            UIRectFill(CGRect(x: 0, y: 0, width: width, height: height))
            image.draw(in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        if jpeg.isEmpty { throw LibraryError.format }
        return jpeg
    }

    static func loadAudio(from url: URL) throws -> (data: Data, ext: String) {
        let access = url.startAccessingSecurityScopedResource()
        defer {
            if access { url.stopAccessingSecurityScopedResource() }
        }
        let data = try Data(contentsOf: url)
        if data.isEmpty { throw LibraryError.audioFormat }
        if data.count > maxAudioBytes { throw LibraryError.audioSize }
        let ext = url.pathExtension.lowercased()
        let allowed = ["m4a", "mp3", "wav", "aac", "caf", "mp4"]
        if !allowed.contains(ext) { throw LibraryError.audioFormat }
        return (data, ext)
    }
}

struct PickedImage: Transferable {
    let data: Data

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(importedContentType: .image) { data in
            PickedImage(data: data)
        }
    }
}

enum PhotoIntake {
    static func data(from item: PhotosPickerItem) async throws -> Data {
        if let picked = try? await item.loadTransferable(type: PickedImage.self), !picked.data.isEmpty {
            return picked.data
        }
        if let raw = try? await item.loadTransferable(type: Data.self), !raw.isEmpty {
            return raw
        }
        throw LibraryError.format
    }
}
