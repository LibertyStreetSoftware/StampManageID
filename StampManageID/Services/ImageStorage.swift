import Foundation
import ImageIO
import UIKit

enum ImageStorage {
    static func save(_ image: UIImage?, named name: String) throws -> String {
        guard let image else { return "" }
        let directory = try imagesDirectory()
        let filename = "\(name).jpg"
        let url = directory.appendingPathComponent(filename)
        let data = try storedJPEGData(for: image)
        try data.write(to: url, options: .atomic)
        return "\(imageDirectoryName)/\(filename)"
    }

    static func saveExistingImageFile(at sourceURL: URL?, named name: String) throws -> String {
        guard let sourceURL else { return "" }
        let directory = try imagesDirectory()
        let filename = "\(name).jpg"
        let destinationURL = directory.appendingPathComponent(filename)

        if FileManager.default.fileExists(atPath: destinationURL.path) {
            try FileManager.default.removeItem(at: destinationURL)
        }

        try FileManager.default.copyItem(at: sourceURL, to: destinationURL)
        return "\(imageDirectoryName)/\(filename)"
    }

    static func replaceImage(path: String, with image: UIImage) throws {
        guard !path.isEmpty else { return }
        let destinationURL = imageURL(for: path)
        let data = try storedJPEGData(for: image)
        try data.write(to: destinationURL, options: .atomic)
    }

    static func storedJPEGData(for image: UIImage) throws -> Data {
        try jpegData(for: image, maxDimension: storedImageMaxDimension, compressionQuality: 0.82)
    }

    static func saveTemporaryJPEG(_ image: UIImage, maxDimension: CGFloat = segmentImageMaxDimension) throws -> URL {
        try saveTemporaryJPEG(jpegData(for: image, maxDimension: maxDimension, compressionQuality: 0.8))
    }

    static func saveTemporaryJPEG(_ data: Data) throws -> URL {
        let directory = try temporarySegmentDirectory()
        let filename = "segment-\(UUID().uuidString).jpg"
        let url = directory.appendingPathComponent(filename)
        try data.write(to: url, options: .atomic)
        return url
    }

    static func jpegData(for image: UIImage, maxDimension: CGFloat, compressionQuality: CGFloat) throws -> Data {
        let preparedImage = image.normalizedForStorage().resizedForStorage(maxDimension: maxDimension)
        guard let data = preparedImage.jpegData(compressionQuality: compressionQuality) else {
            throw CocoaError(.fileWriteUnknown)
        }
        return data
    }

    static func jpegData(from imageURL: URL, maxDimension: CGFloat, compressionQuality: CGFloat) throws -> Data {
        guard let source = CGImageSourceCreateWithURL(imageURL as CFURL, nil) else {
            throw CocoaError(.fileReadCorruptFile)
        }

        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: Int(maxDimension)
        ]

        guard let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw CocoaError(.fileReadCorruptFile)
        }

        let image = UIImage(cgImage: thumbnail, scale: 1, orientation: .up)
        guard let data = image.jpegData(compressionQuality: compressionQuality) else {
            throw CocoaError(.fileWriteUnknown)
        }
        return data
    }

    static func previewImage(from imageURL: URL, maxDimension: CGFloat) -> UIImage? {
        guard let source = CGImageSourceCreateWithURL(imageURL as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: Int(maxDimension)
        ]
        guard let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: thumbnail, scale: UIScreen.main.scale, orientation: .up)
    }

    static func load(path: String) -> UIImage? {
        guard !path.isEmpty else { return nil }

        if let image = previewImage(from: imageURL(for: path), maxDimension: 900) {
            return image
        }

        if path.hasPrefix("/"), let image = previewImage(from: URL(fileURLWithPath: path), maxDimension: 900) {
            return image
        }

        return nil
    }

    static func loadOriginal(path: String) -> UIImage? {
        guard !path.isEmpty else { return nil }

        if let image = UIImage(contentsOfFile: imageURL(for: path).path) {
            return image
        }

        if path.hasPrefix("/"), let image = UIImage(contentsOfFile: path) {
            return image
        }

        return nil
    }

    static func delete(path: String) {
        guard !path.isEmpty else { return }
        try? FileManager.default.removeItem(at: imageURL(for: path))
        if path.hasPrefix("/") {
            try? FileManager.default.removeItem(atPath: path)
        }
    }

    static func deleteTemporaryFile(at url: URL?) {
        guard let url, url.deletingLastPathComponent().lastPathComponent == temporarySegmentDirectoryName else { return }
        try? FileManager.default.removeItem(at: url)
    }

    static func clearTemporarySegmentFiles(olderThan interval: TimeInterval = 24 * 60 * 60) {
        let directory = temporarySegmentDirectoryURL()
        guard let contents = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return }

        let cutoffDate = Date().addingTimeInterval(-interval)
        for url in contents {
            let modificationDate = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            if modificationDate < cutoffDate {
                try? FileManager.default.removeItem(at: url)
            }
        }
    }

    static func url(for path: String) -> URL? {
        guard !path.isEmpty else { return nil }
        return imageURL(for: path)
    }

    private static let imageDirectoryName = "StampImages"
    private static let temporarySegmentDirectoryName = "StampManageSegments"
    private static let storedImageMaxDimension: CGFloat = 1800
    private static let segmentImageMaxDimension: CGFloat = 1600

    private static func imageURL(for path: String) -> URL {
        let url = URL(fileURLWithPath: path)
        if url.pathExtension == "jpg", url.deletingLastPathComponent().lastPathComponent == imageDirectoryName {
            return imagesDirectoryURL().appendingPathComponent(url.lastPathComponent)
        }
        return imagesDirectoryURL().appendingPathComponent(path)
    }

    private static func imagesDirectory() throws -> URL {
        let directory = imagesDirectoryURL()
        if !FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        return directory
    }

    private static func temporarySegmentDirectory() throws -> URL {
        let directory = temporarySegmentDirectoryURL()
        if !FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        return directory
    }

    private static func imagesDirectoryURL() -> URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(imageDirectoryName, isDirectory: true)
    }

    private static func temporarySegmentDirectoryURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent(temporarySegmentDirectoryName, isDirectory: true)
    }
}

private extension UIImage {
    func normalizedForStorage() -> UIImage {
        guard imageOrientation != .up else { return self }
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = scale
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: size))
        }
    }

    func resizedForStorage(maxDimension: CGFloat) -> UIImage {
        let longestSide = max(size.width, size.height)
        guard longestSide > maxDimension else { return self }

        let scaleRatio = maxDimension / longestSide
        let targetSize = CGSize(width: size.width * scaleRatio, height: size.height * scaleRatio)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1

        return UIGraphicsImageRenderer(size: targetSize, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: targetSize))
        }
    }
}
