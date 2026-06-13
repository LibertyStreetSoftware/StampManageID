import Foundation
import UIKit

enum ImageStorage {
    static func save(_ image: UIImage?, named name: String) throws -> String {
        guard let image else { return "" }
        let directory = try imagesDirectory()
        let filename = "\(name).jpg"
        let url = directory.appendingPathComponent(filename)
        guard let data = image.jpegData(compressionQuality: 0.9) else { return "" }
        try data.write(to: url, options: .atomic)
        return "\(imageDirectoryName)/\(filename)"
    }

    static func load(path: String) -> UIImage? {
        guard !path.isEmpty else { return nil }

        if let image = UIImage(contentsOfFile: imageURL(for: path).path) {
            return image
        }

        if path.hasPrefix("/") {
            return UIImage(contentsOfFile: path)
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

    static func url(for path: String) -> URL? {
        guard !path.isEmpty else { return nil }
        return imageURL(for: path)
    }

    private static let imageDirectoryName = "StampImages"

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

    private static func imagesDirectoryURL() -> URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(imageDirectoryName, isDirectory: true)
    }
}
