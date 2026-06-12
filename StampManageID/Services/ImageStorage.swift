import Foundation
import UIKit

enum ImageStorage {
    static func save(_ image: UIImage?, named name: String) throws -> String {
        guard let image else { return "" }
        let directory = try imagesDirectory()
        let url = directory.appendingPathComponent(name).appendingPathExtension("jpg")
        guard let data = image.jpegData(compressionQuality: 0.9) else { return "" }
        try data.write(to: url, options: .atomic)
        return url.path
    }

    static func load(path: String) -> UIImage? {
        guard !path.isEmpty else { return nil }
        return UIImage(contentsOfFile: path)
    }

    private static func imagesDirectory() throws -> URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let directory = documents.appendingPathComponent("StampImages", isDirectory: true)
        if !FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        return directory
    }
}

