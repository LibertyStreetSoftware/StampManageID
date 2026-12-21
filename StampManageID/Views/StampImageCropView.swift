import SwiftUI
import UIKit

private struct CropSelection {
    let unitRect: CGRect

    init(_ rect: CGRect, in frame: CGRect) {
        unitRect = CGRect(
            x: (rect.minX - frame.minX) / frame.width,
            y: (rect.minY - frame.minY) / frame.height,
            width: rect.width / frame.width,
            height: rect.height / frame.height
        )
    }

    func projected(in frame: CGRect) -> CGRect {
        CGRect(x: frame.minX + unitRect.minX * frame.width,
               y: frame.minY + unitRect.minY * frame.height,
               width: unitRect.width * frame.width,
               height: unitRect.height * frame.height).intersection(frame)
    }
}

struct StampImageCropView: View {
    let image: UIImage
    var automaticallyStraighten = false
    let onCancel: () -> Void
    let onDone: (UIImage) throws -> Void

    @State private var automaticPreview: UIImage?
    @State private var useOriginal = false
    @State private var saveError: String?
    @State private var selection: CropSelection?
    @State private var rotationAngle: Double = 0

    private var workingImage: UIImage {
        useOriginal ? image : (automaticPreview ?? image)
    }

    var body: some View {
        Group {
            if automaticallyStraighten && automaticPreview == nil {
                ZStack {
                    Color.black.ignoresSafeArea()
                    VStack(spacing: 24) {
                        ProgressView("Straighten and Crop")
                            .tint(.white)
                            .foregroundStyle(.white)
                        cropHeaderButton(title: "Cancel", tint: .white, action: onCancel)
                    }
                }
                .task {
                    let preview = await StampImageEditor.straightenAndCrop(image)
                    guard !Task.isCancelled else { return }
                    automaticPreview = preview
                }
            } else {
                editor
            }
        }
        .alert("Could Not Complete Action", isPresented: Binding(
            get: { saveError != nil },
            set: { if !$0 { saveError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(saveError ?? "")
        }
    }

    private var editor: some View {
        GeometryReader { proxy in
            let safeArea = proxy.safeAreaInsets
            let panels = proxy.stampPhotoPanels
            let controlArea = panels?.controls ?? CGRect(origin: .zero, size: proxy.size)
            let imageArea = panels?.photo.insetBy(dx: 20, dy: 20) ?? CGRect(
                x: 16,
                y: safeArea.top + 70,
                width: max(proxy.size.width - 32, 1),
                height: max(proxy.size.height - safeArea.top - safeArea.bottom - 210, 1)
            )
            let displayFrame = fittedImageFrame(in: imageArea)
            let scale = displayFrame.width / rotatedSize.width

            ZStack {
                Color.black.ignoresSafeArea()

                // Rotate the preview live. Only render full-size pixels on Done.
                Image(uiImage: workingImage)
                    .resizable()
                    .frame(width: pixelSize.width * scale, height: pixelSize.height * scale)
                    .rotationEffect(.degrees(rotationAngle))
                    .position(x: displayFrame.midX, y: displayFrame.midY)

                if displayFrame.width > 1, displayFrame.height > 1 {
                    CropOverlay(
                        cropRect: Binding(
                            get: { selection?.projected(in: displayFrame) ?? displayFrame },
                            set: { selection = CropSelection($0, in: displayFrame) }
                        ),
                        imageFrame: displayFrame,
                        aspectRatio: nil
                    )
                }

                VStack {
                    header
                        .padding(.top, safeArea.top + 14)
                        .padding(.horizontal, 20)
                    Spacer()
                    controls
                        .padding(.horizontal, 20)
                        .padding(.bottom, safeArea.bottom + 18)
                }
                .frame(width: controlArea.width, height: controlArea.height)
                .position(x: controlArea.midX, y: controlArea.midY)
            }
        }
    }

    private var header: some View {
        ZStack {
            Text("Crop")
                .font(.headline)
                .foregroundStyle(.white)

            HStack {
                cropHeaderButton(title: "Cancel", tint: .white, action: onCancel)

                Spacer(minLength: 12)

                cropHeaderButton(title: "Done", tint: .yellow) {
                    guard let croppedImage = croppedImage() else { return }
                    do {
                        try onDone(croppedImage)
                    } catch {
                        saveError = error.localizedDescription
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var controls: some View {
        VStack(spacing: 12) {
            Text(rotationAngleText)
                .font(.headline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(.white)

            RotationScale(value: $rotationAngle, range: -45...45)
                .frame(height: 64)

            if let automaticPreview, rotationAngle == 0, selection == nil {
                if automaticPreview === image {
                    Text("No automatic changes. Adjust manually if needed.")
                        .font(.subheadline)
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .frame(minHeight: 44)
                } else {
                    cropControl(title: useOriginal ? "Auto Crop" : "Use Original") {
                        useOriginal.toggle()
                    }
                }
            } else {
                cropControl(title: "RESET") {
                    withAnimation(.snappy(duration: 0.2)) {
                        rotationAngle = 0
                        selection = nil
                    }
                }
            }
        }
    }

    private func cropControl(title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.yellow)
                .padding(.horizontal, 18)
                .padding(.vertical, 8)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay {
                    Capsule().stroke(Color.white.opacity(0.18), lineWidth: 1)
                }
        }
        .buttonStyle(.plain)
    }

    private func cropHeaderButton(title: LocalizedStringKey, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.headline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.82)
                .foregroundStyle(tint)
                .frame(width: 104, height: 44)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay {
                    Capsule()
                        .stroke(
                            LinearGradient(
                                colors: [Color.white.opacity(0.42), Color.white.opacity(0.14)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1
                        )
                }
                .shadow(color: Color.black.opacity(0.35), radius: 12, y: 5)
        }
        .buttonStyle(.plain)
    }

    private var rotationAngleText: String {
        String(format: "%.1f°", locale: .current, rotationAngle)
    }

    private var pixelSize: CGSize {
        CGSize(width: workingImage.size.width * workingImage.scale, height: workingImage.size.height * workingImage.scale)
    }

    private var rotatedSize: CGSize {
        // Keep the entire rotated sheet of paper available, including corners
        // that fall outside the unrotated photo's width or height.
        let bounds = CGRect(origin: .zero, size: pixelSize)
            .applying(CGAffineTransform(rotationAngle: rotationAngle * .pi / 180))
        return CGSize(width: ceil(bounds.width), height: ceil(bounds.height))
    }

    private func fittedImageFrame(in rect: CGRect) -> CGRect {
        let scale = min(rect.width / rotatedSize.width, rect.height / rotatedSize.height)
        let drawSize = CGSize(width: rotatedSize.width * scale, height: rotatedSize.height * scale)
        return CGRect(
            x: rect.midX - drawSize.width / 2,
            y: rect.midY - drawSize.height / 2,
            width: drawSize.width,
            height: drawSize.height
        )
    }

    private func croppedImage() -> UIImage? {
        if rotationAngle == 0 && selection == nil { return workingImage }
        let canvas = CGRect(origin: .zero, size: rotatedSize)
        let crop = (selection?.projected(in: canvas) ?? canvas).integral.intersection(canvas)
        guard !crop.isEmpty else { return nil }
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: crop.size, format: format).image { renderer in
            let context = renderer.cgContext
            context.setFillColor(UIColor.black.cgColor)
            context.fill(CGRect(origin: .zero, size: crop.size))
            context.translateBy(x: canvas.midX - crop.minX, y: canvas.midY - crop.minY)
            context.rotate(by: rotationAngle * .pi / 180)
            context.interpolationQuality = .high
            workingImage.draw(in: CGRect(x: -pixelSize.width / 2, y: -pixelSize.height / 2,
                                         width: pixelSize.width, height: pixelSize.height))
        }
    }
}

private struct RotationScale: View {
    @Binding var value: Double
    let range: ClosedRange<Double>

    private let tickCount = 41

    var body: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width, 1)
            let progress = (value - range.lowerBound) / (range.upperBound - range.lowerBound)
            let indicatorX = min(max(progress, 0), 1) * width

            ZStack(alignment: .leading) {
                HStack(alignment: .bottom, spacing: 0) {
                    ForEach(0..<tickCount, id: \.self) { index in
                        Rectangle()
                            .fill(Color.white.opacity(index == tickCount / 2 ? 0.95 : 0.52))
                            .frame(width: index == tickCount / 2 ? 2 : 1, height: index == tickCount / 2 ? 42 : 22)
                            .frame(maxWidth: .infinity)
                    }
                }
                .frame(height: 44)
                .position(x: width / 2, y: 36)

                Rectangle()
                    .fill(Color.white)
                    .frame(width: 2, height: 46)
                    .position(x: indicatorX, y: 31)

                Circle()
                    .fill(Color.white)
                    .frame(width: 11, height: 11)
                    .position(x: indicatorX, y: 13)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        let x = min(max(drag.location.x, 0), width)
                        let nextProgress = x / width
                        let nextValue = range.lowerBound + nextProgress * (range.upperBound - range.lowerBound)
                        value = min(max(nextValue, range.lowerBound), range.upperBound)
                    }
            )
        }
        .frame(maxWidth: .infinity)
    }
}

private enum StampCropAspectMode: String, CaseIterable, Identifiable {
    case original
    case freeform
    case square
    case portrait916
    case portrait810

    var id: String { rawValue }

    var title: String {
        switch self {
        case .original: String(localized: "ORIGINAL")
        case .freeform: String(localized: "FREEFORM")
        case .square: String(localized: "SQUARE")
        case .portrait916: "9:16"
        case .portrait810: "8:10"
        }
    }

    var minimumWidth: CGFloat {
        switch self {
        case .original, .freeform, .square: 82
        case .portrait916, .portrait810: 54
        }
    }

    var iconSize: CGSize {
        switch self {
        case .original: CGSize(width: 26, height: 18)
        case .freeform: CGSize(width: 28, height: 20)
        case .square: CGSize(width: 20, height: 20)
        case .portrait916: CGSize(width: 16, height: 26)
        case .portrait810: CGSize(width: 18, height: 24)
        }
    }

    func aspectRatio(for imageSize: CGSize) -> CGFloat? {
        switch self {
        case .original:
            guard imageSize.height > 0 else { return nil }
            return imageSize.width / imageSize.height
        case .freeform:
            return nil
        case .square:
            return 1
        case .portrait916:
            return 9 / 16
        case .portrait810:
            return 8 / 10
        }
    }
}

private struct CropOverlay: View {
    @Binding var cropRect: CGRect
    let imageFrame: CGRect
    let aspectRatio: CGFloat?

    @State private var dragStartRect: CGRect?

    private let minimumSize: CGFloat = 48
    private let handleSize: CGFloat = 34

    var body: some View {
        ZStack(alignment: .topLeading) {
            outsideMask
                .allowsHitTesting(false)

            Rectangle()
                .stroke(Color.white, lineWidth: 3)
                .frame(width: cropRect.width, height: cropRect.height)
                .position(x: cropRect.midX, y: cropRect.midY)
                .gesture(moveGesture)

            ForEach(CropHandle.allCases) { handle in
                CropHandleView(handle: handle)
                    .frame(width: handleSize, height: handleSize)
                    .position(handle.position(in: cropRect))
                    .gesture(resizeGesture(for: handle))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: imageFrame) { dragStartRect = nil }
    }

    private var outsideMask: some View {
        Path { path in
            path.addRect(imageFrame)
            path.addRect(cropRect)
        }
        .fill(Color.black.opacity(0.45), style: FillStyle(eoFill: true))
    }

    private var moveGesture: some Gesture {
        DragGesture()
            .onChanged { value in
                let startRect = dragStartRect ?? cropRect
                dragStartRect = startRect
                let proposed = startRect.offsetBy(dx: value.translation.width, dy: value.translation.height)
                cropRect = proposed.clampedInside(imageFrame)
            }
            .onEnded { _ in
                dragStartRect = nil
            }
    }

    private func resizeGesture(for handle: CropHandle) -> some Gesture {
        DragGesture()
            .onChanged { value in
                let startRect = dragStartRect ?? cropRect
                dragStartRect = startRect
                let proposed = handle.resized(startRect, by: value.translation)
                cropRect = constrainedRect(proposed, activeHandle: handle, from: startRect)
            }
            .onEnded { _ in
                dragStartRect = nil
            }
    }

    private func constrainedRect(_ rect: CGRect, activeHandle: CropHandle, from startRect: CGRect) -> CGRect {
        var rect = rect.standardized
        rect = rect.clampedEdges(to: imageFrame)

        if let aspectRatio {
            rect = rect.resized(toAspectRatio: aspectRatio, fixedBy: activeHandle.fixedPoint(in: startRect))
            rect = rect.clampedEdges(to: imageFrame)
        }

        if rect.width < minimumSize {
            rect.size.width = minimumSize
        }
        if rect.height < minimumSize {
            rect.size.height = minimumSize
        }

        return rect.clampedEdges(to: imageFrame)
    }
}

private enum CropHandle: CaseIterable, Identifiable {
    case topLeft
    case top
    case topRight
    case right
    case bottomRight
    case bottom
    case bottomLeft
    case left

    var id: String { String(describing: self) }

    func position(in rect: CGRect) -> CGPoint {
        switch self {
        case .topLeft: CGPoint(x: rect.minX, y: rect.minY)
        case .top: CGPoint(x: rect.midX, y: rect.minY)
        case .topRight: CGPoint(x: rect.maxX, y: rect.minY)
        case .right: CGPoint(x: rect.maxX, y: rect.midY)
        case .bottomRight: CGPoint(x: rect.maxX, y: rect.maxY)
        case .bottom: CGPoint(x: rect.midX, y: rect.maxY)
        case .bottomLeft: CGPoint(x: rect.minX, y: rect.maxY)
        case .left: CGPoint(x: rect.minX, y: rect.midY)
        }
    }

    func resized(_ rect: CGRect, by translation: CGSize) -> CGRect {
        var rect = rect
        switch self {
        case .topLeft:
            rect.origin.x += translation.width
            rect.origin.y += translation.height
            rect.size.width -= translation.width
            rect.size.height -= translation.height
        case .top:
            rect.origin.y += translation.height
            rect.size.height -= translation.height
        case .topRight:
            rect.origin.y += translation.height
            rect.size.width += translation.width
            rect.size.height -= translation.height
        case .right:
            rect.size.width += translation.width
        case .bottomRight:
            rect.size.width += translation.width
            rect.size.height += translation.height
        case .bottom:
            rect.size.height += translation.height
        case .bottomLeft:
            rect.origin.x += translation.width
            rect.size.width -= translation.width
            rect.size.height += translation.height
        case .left:
            rect.origin.x += translation.width
            rect.size.width -= translation.width
        }
        return rect
    }

    func fixedPoint(in rect: CGRect) -> CGPoint {
        switch self {
        case .topLeft: CGPoint(x: rect.maxX, y: rect.maxY)
        case .top: CGPoint(x: rect.midX, y: rect.maxY)
        case .topRight: CGPoint(x: rect.minX, y: rect.maxY)
        case .right: CGPoint(x: rect.minX, y: rect.midY)
        case .bottomRight: CGPoint(x: rect.minX, y: rect.minY)
        case .bottom: CGPoint(x: rect.midX, y: rect.minY)
        case .bottomLeft: CGPoint(x: rect.maxX, y: rect.minY)
        case .left: CGPoint(x: rect.maxX, y: rect.midY)
        }
    }
}

private struct CropHandleView: View {
    let handle: CropHandle

    var body: some View {
        ZStack {
            Circle()
                .fill(Color.white.opacity(0.001))
            handleShape
        }
    }

    @ViewBuilder
    private var handleShape: some View {
        switch handle {
        case .topLeft:
            CropCornerShape(corner: .topLeft)
                .stroke(Color.white, lineWidth: 4)
                .frame(width: 22, height: 22)
        case .topRight:
            CropCornerShape(corner: .topRight)
                .stroke(Color.white, lineWidth: 4)
                .frame(width: 22, height: 22)
        case .bottomRight:
            CropCornerShape(corner: .bottomRight)
                .stroke(Color.white, lineWidth: 4)
                .frame(width: 22, height: 22)
        case .bottomLeft:
            CropCornerShape(corner: .bottomLeft)
                .stroke(Color.white, lineWidth: 4)
                .frame(width: 22, height: 22)
        case .top, .bottom:
            CropEdgeShape(isHorizontal: true)
                .stroke(Color.white, lineWidth: 4)
                .frame(width: 22, height: 22)
        case .left, .right:
            CropEdgeShape(isHorizontal: false)
                .stroke(Color.white, lineWidth: 4)
                .frame(width: 22, height: 22)
        }
    }
}

private struct CropCornerShape: Shape {
    enum Corner {
        case topLeft
        case topRight
        case bottomRight
        case bottomLeft
    }

    let corner: Corner

    func path(in rect: CGRect) -> Path {
        var path = Path()
        switch corner {
        case .topLeft:
            path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        case .topRight:
            path.move(to: CGPoint(x: rect.minX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        case .bottomRight:
            path.move(to: CGPoint(x: rect.maxX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        case .bottomLeft:
            path.move(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
        }
        return path
    }
}

private struct CropEdgeShape: Shape {
    let isHorizontal: Bool

    func path(in rect: CGRect) -> Path {
        var path = Path()
        if isHorizontal {
            path.move(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        } else {
            path.move(to: CGPoint(x: rect.midX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        }
        return path
    }
}

private extension CGRect {
    func clampedInside(_ bounds: CGRect) -> CGRect {
        var rect = self
        if rect.minX < bounds.minX { rect.origin.x = bounds.minX }
        if rect.minY < bounds.minY { rect.origin.y = bounds.minY }
        if rect.maxX > bounds.maxX { rect.origin.x = bounds.maxX - rect.width }
        if rect.maxY > bounds.maxY { rect.origin.y = bounds.maxY - rect.height }
        return rect
    }

    func clampedEdges(to bounds: CGRect) -> CGRect {
        let minX = max(bounds.minX, min(self.minX, bounds.maxX))
        let minY = max(bounds.minY, min(self.minY, bounds.maxY))
        let maxX = max(minX + 1, min(self.maxX, bounds.maxX))
        let maxY = max(minY + 1, min(self.maxY, bounds.maxY))
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    func adjusted(toAspectRatio aspectRatio: CGFloat, inside bounds: CGRect) -> CGRect {
        guard aspectRatio > 0 else { return self.clampedEdges(to: bounds) }
        var size = self.size
        if size.width / max(size.height, 1) > aspectRatio {
            size.width = size.height * aspectRatio
        } else {
            size.height = size.width / aspectRatio
        }
        size.width = min(size.width, bounds.width)
        size.height = min(size.height, bounds.height)
        return CGRect(
            x: midX - size.width / 2,
            y: midY - size.height / 2,
            width: size.width,
            height: size.height
        ).clampedInside(bounds)
    }

    func resized(toAspectRatio aspectRatio: CGFloat, fixedBy fixedPoint: CGPoint) -> CGRect {
        guard aspectRatio > 0 else { return self }
        let movingPoint = CGPoint(
            x: abs(minX - fixedPoint.x) > abs(maxX - fixedPoint.x) ? minX : maxX,
            y: abs(minY - fixedPoint.y) > abs(maxY - fixedPoint.y) ? minY : maxY
        )
        var width = abs(movingPoint.x - fixedPoint.x)
        var height = abs(movingPoint.y - fixedPoint.y)

        if width / max(height, 1) > aspectRatio {
            width = height * aspectRatio
        } else {
            height = width / aspectRatio
        }

        let x = movingPoint.x < fixedPoint.x ? fixedPoint.x - width : fixedPoint.x
        let y = movingPoint.y < fixedPoint.y ? fixedPoint.y - height : fixedPoint.y
        return CGRect(x: x, y: y, width: width, height: height)
    }
}
