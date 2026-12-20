import AVFoundation
import UIKit

private struct Receipt: Decodable {
    let title: String
    let channel: String
    let separate: Bool
}

// Each job has a unique working directory, never a title supplied by the site.
enum Media {
    static func download(_ job: Download, progress: @escaping (String, Double) -> Bool) async throws -> Movie {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(job.id.uuidString)
        try? FileManager.default.removeItem(at: directory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let parameters: [String: Any] = ["videoID": job.videoID, "directory": directory.path,
                                        "quality": job.quality, "longQuality": job.longQuality]
        let request = String(decoding: try JSONSerialization.data(withJSONObject: parameters), as: UTF8.self)
        let response: String = await withCheckedContinuation { continuation in
            let thread = Thread {
                autoreleasepool {
                    let result = PDDownload(request) { title, fraction in progress(title, fraction) }
                    continuation.resume(returning: result)
                }
            }
            thread.stackSize = 8 * 1024 * 1024
            thread.qualityOfService = .utility
            thread.start()
        }
        try Task.checkCancellation()
        let data = Data(response.utf8)
        if let reason = try? JSONDecoder().decode([String: String].self, from: data)["error"] {
            throw AppError(reason)
        }
        let receipt = try JSONDecoder().decode(Receipt.self, from: data)
        var url = directory.appendingPathComponent("video.mp4")
        _ = progress(receipt.title, 1)
        if receipt.separate {
            let output = directory.appendingPathComponent("combined.mp4")
            try await merge(url, directory.appendingPathComponent("audio.m4a"), output)
            url = output
        }
        try Task.checkCancellation()
        return try await store(url, id: job.id, title: receipt.title, channel: receipt.channel,
                               source: job.videoID, folder: job.folder)
    }

    private static func merge(_ video: URL, _ audio: URL, _ output: URL) async throws {
        let asset = AVMutableComposition()
        for (url, type) in [(video, AVMediaType.video), (audio, .audio)] {
            let source = AVURLAsset(url: url)
            guard let track = try await source.loadTracks(withMediaType: type).first,
                  let dest = asset.addMutableTrack(withMediaType: type, preferredTrackID: kCMPersistentTrackID_Invalid)
            else { throw AppError("Missing \(type.rawValue) track. Try another quality.") }
            let range = try await track.load(.timeRange)
            try dest.insertTimeRange(range, of: track, at: .zero)
            if type == .video { dest.preferredTransform = try await track.load(.preferredTransform) }
        }
        guard let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough)
        else { throw AppError("Couldn’t combine audio and video.") }
        if #available(iOS 18.0, *) {
            try await export.export(to: output, as: .mp4)
        } else {
            export.outputURL = output
            export.outputFileType = .mp4
            await export.export()
            try Task.checkCancellation()
            if export.status != .completed { throw export.error ?? AppError("Unable to save this video.") }
        }
    }

    static func importFile(_ url: URL, folder: UUID?) async throws -> Movie {
        let scope = url.startAccessingSecurityScopedResource()
        defer { if scope { url.stopAccessingSecurityScopedResource() } }
        let id = UUID()
        let ext = url.pathExtension.lowercased()
        guard ["mp4", "m4v", "mov"].contains(ext) else { throw AppError("Choose MP4, M4V or MOV files.") }
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(id.uuidString + "." + ext)
        defer { try? FileManager.default.removeItem(at: temp) }
        try FileManager.default.copyItem(at: url, to: temp)
        return try await store(temp, id: id, title: url.deletingPathExtension().lastPathComponent,
                               channel: "Files", source: nil, folder: folder)
    }

    private static func store(_ url: URL, id: UUID, title: String, channel: String,
                              source: String?, folder: UUID?) async throws -> Movie {
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration).seconds
        guard duration.isFinite, duration > 0, try await asset.load(.isPlayable),
              let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw AppError("This file doesn’t contain playable video.")
        }
        if source != nil, try await asset.loadTracks(withMediaType: .audio).isEmpty {
            throw AppError("The downloaded file is missing audio.")
        }
        let size = try await track.load(.naturalSize)
        let bytes = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        let movie = Movie(id: id, title: title, channel: channel, videoID: source,
                          file: id.uuidString + "." + url.pathExtension, duration: duration,
                          height: Int(size.height), bytes: Int64(bytes), folder: folder)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 600, height: 420)
        let image = try? await generator.image(at: CMTime(seconds: min(8, duration / 5), preferredTimescale: 600))
        try Task.checkCancellation()
        try FileManager.default.moveItem(at: url, to: movie.url)
        if let image {
            try? UIImage(cgImage: image.image).jpegData(compressionQuality: 0.82)?.write(to: movie.poster)
        }
        if source != nil {
            var local = movie.url
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? local.setResourceValues(values)
        }
        return movie
    }
}
