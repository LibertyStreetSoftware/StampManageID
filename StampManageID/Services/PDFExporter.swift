import Foundation
import UIKit

enum PDFExporter {
    static func export(identification: StampIdentification, obverse: UIImage?, reverse: UIImage?) throws -> URL {
        let pageBounds = CGRect(x: 0, y: 0, width: 612, height: 792)
        let renderer = UIGraphicsPDFRenderer(bounds: pageBounds)
        let output = FileManager.default.temporaryDirectory
            .appendingPathComponent("StampManage-ID-\(UUID().uuidString)")
            .appendingPathExtension("pdf")

        try renderer.writePDF(to: output) { context in
            context.beginPage()
            let titleAttributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.boldSystemFont(ofSize: 28),
                .foregroundColor: UIColor.black
            ]
            let bodyAttributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 11),
                .foregroundColor: UIColor.darkGray
            ]
            let labelAttributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.boldSystemFont(ofSize: 11),
                .foregroundColor: UIColor.black
            ]

            "StampManage ID".draw(at: CGPoint(x: 36, y: 34), withAttributes: titleAttributes)
            identification.displayTitle.draw(at: CGPoint(x: 36, y: 70), withAttributes: bodyAttributes)

            var y: CGFloat = 104
            if let obverse {
                obverse.draw(in: CGRect(x: 36, y: y, width: 180, height: 180))
            }
            if let reverse {
                reverse.draw(in: CGRect(x: 240, y: y, width: 180, height: 180))
            }
            y += 210

            for field in identification.fieldRows {
                if y > 744 {
                    context.beginPage()
                    y = 36
                }
                field.label.draw(in: CGRect(x: 36, y: y, width: 150, height: 18), withAttributes: labelAttributes)
                field.value.draw(in: CGRect(x: 190, y: y, width: 380, height: 32), withAttributes: bodyAttributes)
                y += max(20, field.value.height(constrainedTo: 380, attributes: bodyAttributes) + 8)
            }
        }

        return output
    }
}

private extension String {
    func height(constrainedTo width: CGFloat, attributes: [NSAttributedString.Key: Any]) -> CGFloat {
        self.boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: attributes,
            context: nil
        ).height
    }
}
