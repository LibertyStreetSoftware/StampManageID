import CoreGraphics
import UIKit

enum StampImageEditor {
    static func flip(_ image: UIImage) -> UIImage {
        image.normalizedForStampEditing().flippedHorizontally()
    }

    static func rotate90(_ image: UIImage) -> UIImage {
        rotateRight(image)
    }

    static func rotateLeft(_ image: UIImage) -> UIImage {
        image.normalizedForStampEditing().rotated(radians: -.pi / 2)
    }

    static func rotateRight(_ image: UIImage) -> UIImage {
        image.normalizedForStampEditing().rotated(radians: .pi / 2)
    }

    static func straighten(_ image: UIImage) -> UIImage {
        let normalizedImage = image.normalizedForStampEditing()
        guard let angle = straighteningAngle(for: normalizedImage), abs(angle) > 0.6 else {
            return normalizedImage
        }
        return normalizedImage.rotated(radians: angle * .pi / 180)
    }

    static func crop(_ image: UIImage) -> UIImage {
        let normalizedImage = image.normalizedForStampEditing()
        guard let cropRect = foregroundCropRect(for: normalizedImage) else {
            return normalizedImage
        }
        return normalizedImage.cropped(to: cropRect) ?? normalizedImage
    }

    static func straightenAndCrop(_ image: UIImage) -> UIImage {
        crop(straighten(image))
    }

    private static func straighteningAngle(for image: UIImage) -> CGFloat? {
        let analysisImage = image.resizedForStampEditing(maxDimension: 900)
        guard let imageData = RGBAStampImageData(image: analysisImage) else { return nil }
        let mask = stampMask(from: imageData)
        guard let component = largestComponent(in: mask, width: imageData.width, height: imageData.height) else { return nil }

        let points = sampledPoints(from: mask, component: component, width: imageData.width, height: imageData.height)
        guard points.count >= 20 else { return nil }

        let center = CGPoint(
            x: points.reduce(0) { $0 + $1.x } / CGFloat(points.count),
            y: points.reduce(0) { $0 + $1.y } / CGFloat(points.count)
        )

        var bestAngle: CGFloat = 0
        var bestArea = CGFloat.greatestFiniteMagnitude
        var angle: CGFloat = -45
        while angle <= 45 {
            let area = rotatedBoundingArea(points: points, center: center, degrees: angle)
            if area < bestArea {
                bestArea = area
                bestAngle = angle
            }
            angle += 0.5
        }

        return bestAngle
    }

    private static func foregroundCropRect(for image: UIImage) -> CGRect? {
        let analysisImage = image.resizedForStampEditing(maxDimension: 900)
        guard let imageData = RGBAStampImageData(image: analysisImage) else { return nil }
        let mask = stampMask(from: imageData)
        guard let component = largestComponent(in: mask, width: imageData.width, height: imageData.height) else { return nil }

        let imageArea = CGFloat(imageData.width * imageData.height)
        guard (component.rect.width * component.rect.height) / imageArea >= 0.08 else { return nil }

        let padding = max(8, min(component.rect.width, component.rect.height) * 0.05)
        let paddedRect = component.rect.insetBy(dx: -padding, dy: -padding).clamped(to: CGSize(width: imageData.width, height: imageData.height))
        let scaleX = image.size.width / CGFloat(imageData.width)
        let scaleY = image.size.height / CGFloat(imageData.height)
        return CGRect(
            x: paddedRect.minX * scaleX,
            y: paddedRect.minY * scaleY,
            width: paddedRect.width * scaleX,
            height: paddedRect.height * scaleY
        ).integral.clamped(to: image.size)
    }

    private static func stampMask(from imageData: RGBAStampImageData) -> [Bool] {
        let backgroundColor = imageData.averageBorderColor()
        let globalLuminance = imageData.averageLuminance()
        let threshold = max(32, backgroundColor.noiseFloor + 16)
        var mask = Array(repeating: false, count: imageData.width * imageData.height)

        for index in mask.indices {
            let color = imageData.color(at: index)
            let distance = color.distance(to: backgroundColor)
            let luminanceDelta = abs(color.luminance - backgroundColor.luminance)
            let cplusplusBlackWhiteSignal = color.luminance > globalLuminance
            mask[index] = distance > threshold || luminanceDelta > 30 || cplusplusBlackWhiteSignal
        }

        return dilated(mask, width: imageData.width, height: imageData.height, radius: 1)
    }

    private static func sampledPoints(from mask: [Bool], component: StampImageComponent, width: Int, height: Int) -> [CGPoint] {
        let sampleStep = max(1, min(width, height) / 240)
        var points: [CGPoint] = []
        let minX = max(0, Int(component.rect.minX))
        let maxX = min(width - 1, Int(component.rect.maxX))
        let minY = max(0, Int(component.rect.minY))
        let maxY = min(height - 1, Int(component.rect.maxY))

        for y in stride(from: minY, through: maxY, by: sampleStep) {
            for x in stride(from: minX, through: maxX, by: sampleStep) {
                guard mask[y * width + x] else { continue }
                if isMaskBoundary(mask: mask, x: x, y: y, width: width, height: height) {
                    points.append(CGPoint(x: x, y: y))
                }
            }
        }

        return points
    }

    private static func isMaskBoundary(mask: [Bool], x: Int, y: Int, width: Int, height: Int) -> Bool {
        let neighbors = [
            (x - 1, y),
            (x + 1, y),
            (x, y - 1),
            (x, y + 1)
        ]
        for (neighborX, neighborY) in neighbors {
            guard neighborX >= 0, neighborX < width, neighborY >= 0, neighborY < height else { return true }
            if !mask[neighborY * width + neighborX] {
                return true
            }
        }
        return false
    }

    private static func rotatedBoundingArea(points: [CGPoint], center: CGPoint, degrees: CGFloat) -> CGFloat {
        let radians = degrees * .pi / 180
        let cosine = cos(radians)
        let sine = sin(radians)
        var minX = CGFloat.greatestFiniteMagnitude
        var minY = CGFloat.greatestFiniteMagnitude
        var maxX = -CGFloat.greatestFiniteMagnitude
        var maxY = -CGFloat.greatestFiniteMagnitude

        for point in points {
            let x = point.x - center.x
            let y = point.y - center.y
            let rotatedX = center.x + (cosine * x) - (sine * y)
            let rotatedY = center.y + (sine * x) + (cosine * y)
            minX = min(minX, rotatedX)
            minY = min(minY, rotatedY)
            maxX = max(maxX, rotatedX)
            maxY = max(maxY, rotatedY)
        }

        return max(1, maxX - minX) * max(1, maxY - minY)
    }

    private static func dilated(_ mask: [Bool], width: Int, height: Int, radius: Int) -> [Bool] {
        var output = mask
        for y in 0..<height {
            for x in 0..<width where mask[y * width + x] {
                let minY = max(0, y - radius)
                let maxY = min(height - 1, y + radius)
                let minX = max(0, x - radius)
                let maxX = min(width - 1, x + radius)
                for neighborY in minY...maxY {
                    for neighborX in minX...maxX {
                        output[neighborY * width + neighborX] = true
                    }
                }
            }
        }
        return output
    }

    private static func largestComponent(in mask: [Bool], width: Int, height: Int) -> StampImageComponent? {
        var visited = Array(repeating: false, count: mask.count)
        var bestComponent: StampImageComponent?
        let minimumPixels = max(120, (width * height) / 350)

        for index in mask.indices where mask[index] && !visited[index] {
            var stack = [index]
            visited[index] = true
            var count = 0
            var minX = width
            var minY = height
            var maxX = 0
            var maxY = 0

            while let current = stack.popLast() {
                count += 1
                let x = current % width
                let y = current / width
                minX = min(minX, x)
                minY = min(minY, y)
                maxX = max(maxX, x)
                maxY = max(maxY, y)

                let neighbors = [current - 1, current + 1, current - width, current + width]
                for neighbor in neighbors where neighbor >= 0 && neighbor < mask.count && !visited[neighbor] && mask[neighbor] {
                    let neighborX = neighbor % width
                    if abs(neighborX - x) <= 1 {
                        visited[neighbor] = true
                        stack.append(neighbor)
                    }
                }
            }

            guard count >= minimumPixels else { continue }
            let rect = CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
            let component = StampImageComponent(rect: rect, pixelCount: count)
            if bestComponent == nil || component.pixelCount > bestComponent!.pixelCount {
                bestComponent = component
            }
        }

        return bestComponent
    }
}

private struct StampImageComponent {
    let rect: CGRect
    let pixelCount: Int
}

private struct StampPixelColor {
    let red: CGFloat
    let green: CGFloat
    let blue: CGFloat

    var luminance: CGFloat {
        (0.2126 * red) + (0.7152 * green) + (0.0722 * blue)
    }

    var saturation: CGFloat {
        let maximum = max(red, green, blue)
        let minimum = min(red, green, blue)
        guard maximum > 0 else { return 0 }
        return (maximum - minimum) / maximum
    }

    var noiseFloor: CGFloat {
        max(18, saturation * 80)
    }

    func distance(to other: StampPixelColor) -> CGFloat {
        let redDelta = red - other.red
        let greenDelta = green - other.green
        let blueDelta = blue - other.blue
        return sqrt((redDelta * redDelta) + (greenDelta * greenDelta) + (blueDelta * blueDelta))
    }
}

private struct RGBAStampImageData {
    let width: Int
    let height: Int
    private let bytes: [UInt8]

    init?(image: UIImage) {
        guard let cgImage = image.cgImage else { return nil }
        width = cgImage.width
        height = cgImage.height
        let bytesPerPixel = 4
        let bytesPerRow = width * bytesPerPixel
        var data = Array(repeating: UInt8(0), count: height * bytesPerRow)
        guard let context = CGContext(
            data: &data,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        bytes = data
    }

    func color(at index: Int) -> StampPixelColor {
        let offset = index * 4
        return StampPixelColor(
            red: CGFloat(bytes[offset]),
            green: CGFloat(bytes[offset + 1]),
            blue: CGFloat(bytes[offset + 2])
        )
    }

    func averageLuminance() -> CGFloat {
        guard width > 0, height > 0 else { return 128 }
        var sum: CGFloat = 0
        for index in 0..<(width * height) {
            sum += color(at: index).luminance
        }
        return sum / CGFloat(width * height)
    }

    func averageBorderColor() -> StampPixelColor {
        let inset = max(4, min(width, height) / 18)
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var count: CGFloat = 0

        for y in 0..<height {
            for x in 0..<width where x < inset || x >= width - inset || y < inset || y >= height - inset {
                let color = color(at: y * width + x)
                red += color.red
                green += color.green
                blue += color.blue
                count += 1
            }
        }

        guard count > 0 else { return StampPixelColor(red: 0, green: 0, blue: 0) }
        return StampPixelColor(red: red / count, green: green / count, blue: blue / count)
    }
}

private extension CGRect {
    func clamped(to size: CGSize) -> CGRect {
        let clampedX = max(0, min(origin.x, size.width))
        let clampedY = max(0, min(origin.y, size.height))
        let maxWidth = max(0, size.width - clampedX)
        let maxHeight = max(0, size.height - clampedY)
        return CGRect(
            x: clampedX,
            y: clampedY,
            width: max(1, min(width, maxWidth)),
            height: max(1, min(height, maxHeight))
        )
    }
}

private extension UIImage {
    func normalizedForStampEditing() -> UIImage {
        guard imageOrientation != .up else { return self }
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = scale
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: size))
        }
    }

    func resizedForStampEditing(maxDimension: CGFloat) -> UIImage {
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

    func rotated(radians: CGFloat) -> UIImage {
        let rotatedBounds = CGRect(origin: .zero, size: size)
            .applying(CGAffineTransform(rotationAngle: radians))
            .integral
        let outputSize = CGSize(width: abs(rotatedBounds.width), height: abs(rotatedBounds.height))
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1

        return UIGraphicsImageRenderer(size: outputSize, format: format).image { context in
            let cgContext = context.cgContext
            cgContext.translateBy(x: outputSize.width / 2, y: outputSize.height / 2)
            cgContext.rotate(by: radians)
            draw(in: CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height))
        }
    }

    func flippedHorizontally() -> UIImage {
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let cgContext = context.cgContext
            cgContext.translateBy(x: size.width, y: 0)
            cgContext.scaleBy(x: -1, y: 1)
            draw(in: CGRect(origin: .zero, size: size))
        }
    }

    func cropped(to rect: CGRect) -> UIImage? {
        guard let cgImage else { return nil }
        let scaleAdjustedRect = CGRect(
            x: rect.origin.x * scale,
            y: rect.origin.y * scale,
            width: rect.size.width * scale,
            height: rect.size.height * scale
        ).integral
        guard let croppedCGImage = cgImage.cropping(to: scaleAdjustedRect) else { return nil }
        return UIImage(cgImage: croppedCGImage, scale: scale, orientation: .up)
    }
}
