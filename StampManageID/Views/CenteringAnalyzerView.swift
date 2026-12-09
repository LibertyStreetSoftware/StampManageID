import PhotosUI
import SwiftUI
import UIKit

struct CollectorToolsView: View {
    let onBulkIdentify: ([UIImage]) -> Void

    var body: some View {
        List {
            NavigationLink {
                CenteringAnalyzerView()
            } label: {
                Label("Centering Analyzer", systemImage: "viewfinder")
            }
            NavigationLink {
                StampSeparatorView(onBulkIdentify: onBulkIdentify)
            } label: {
                Label("Stamp Separator", systemImage: "square.grid.2x2")
            }
        }
        .navigationTitle("Collector Tools")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct CenteringAnalyzerSheet: View {
    @Environment(\.dismiss) private var dismiss
    let sourceImage: UIImage?

    var body: some View {
        NavigationStack {
            CenteringAnalyzerView(sourceImage: sourceImage)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
        }
    }
}

struct CenteringAnalyzerView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @AppStorage("saveCameraCapturesToPhotoLibrary") private var saveCameraCapturesToPhotoLibrary = false
    @State private var request: ImageRequest?
    @State private var photoItem: PhotosPickerItem?
    @State private var cameraImage: UIImage?
    @State private var showsCamera = false
    @State private var analysis: StampCenteringAnalyzer.Analysis?
    @State private var problem: LocalizedStringKey?
    @State private var stampBounds: CGRect?
    @State private var designBounds: CGRect?
    @State private var edit: BoundaryEdit?
    @State private var zoom: CGFloat = 1

    init(sourceImage: UIImage? = nil) {
        _request = State(initialValue: sourceImage.map { ImageRequest(source: .image($0)) })
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if analysis == nil {
                    Text("Use a photo or scan of one stamp. For best results, shoot straight from above on a matte dark background, with space around all four edges.")
                        .foregroundStyle(.secondary)
                }
                photoControls

                if request != nil {
                    ProgressView("Analyzing stamp…")
                        .frame(maxWidth: .infinity, minHeight: 150)
                } else if let analysis {
                    imagePanel(analysis)
                    if let measurement = measurement(in: analysis) {
                        resultsPanel(measurement)
                    }
                } else if let problem {
                    Label(problem, systemImage: "exclamationmark.circle")
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 12)
                }
            }
            .frame(maxWidth: 760)
            .padding(16)
            .frame(maxWidth: .infinity)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Centering Analyzer")
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(isPresented: $showsCamera) {
            ImagePicker(
                source: .camera,
                image: $cameraImage,
                saveCameraCapturesToPhotoLibrary: saveCameraCapturesToPhotoLibrary,
                captureMode: .centering
            )
            .ignoresSafeArea()
        }
        .onChange(of: cameraImage) { _, image in
            guard let image else { return }
            select(.image(image))
            cameraImage = nil
        }
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            select(.photo(item))
            photoItem = nil
        }
        .task(id: request?.id) {
            guard let request else { return }
            await run(request)
        }
    }

    private var photoControls: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { photoButtons }
            VStack(alignment: .leading, spacing: 8) { photoButtons }
        }
        .buttonStyle(.bordered)
    }

    @ViewBuilder
    private var photoButtons: some View {
        Button {
            showsCamera = true
        } label: {
            Label("Camera", systemImage: "camera")
        }
        .disabled(!UIImagePickerController.isSourceTypeAvailable(.camera))

        PhotosPicker(selection: $photoItem, matching: .images) {
            Label("Photos", systemImage: "photo.on.rectangle")
        }

        Button {
            select(.sample)
        } label: {
            Label("Try Sample", systemImage: "photo")
        }
    }

    private func imagePanel(_ analysis: StampCenteringAnalyzer.Analysis) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            CenteringImageCanvas(
                image: analysis.image,
                imageSize: analysis.imageSize,
                stampBounds: displayedStampBounds,
                designBounds: displayedDesignBounds,
                editing: edit?.boundary,
                zoom: $zoom,
                moveCorner: { corner, point in
                    move(corner, to: point, in: analysis)
                }
            )
            .frame(height: horizontalSizeClass == .regular ? 465 : 330)
            .clipShape(RoundedRectangle(cornerRadius: 12))

            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 12) { imageLabels }
                VStack(alignment: .leading, spacing: 8) { imageLabels }
            }
            if let edit {
                Text(edit.boundary.instructions)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                HStack {
                    Button("Cancel", role: .cancel) { self.edit = nil }
                        .buttonStyle(.bordered)
                    Button("Use Boundary") { finish(edit, in: analysis) }
                        .buttonStyle(.borderedProminent)
                        .disabled(!canUse(edit, in: analysis))
                }
            } else {
                if let guidance = guidance(for: analysis) {
                    Text(guidance)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if canAdjust(analysis) {
                    adjustmentControls(analysis)
                }
            }
        }
    }

    @ViewBuilder
    private var imageLabels: some View {
        HStack(alignment: .center, spacing: 12) {
            if displayedStampBounds != nil {
                Label {
                    Text("Stamp outline")
                } icon: {
                    CenteringLegendLine(boundary: .stamp)
                }
            }
            if displayedDesignBounds != nil {
                Label {
                    Text("Design boundary")
                } icon: {
                    CenteringLegendLine(boundary: .design)
                }
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)

        HStack(spacing: 5) {
            Button {
                zoom = max(1, zoom / 1.5)
            } label: {
                Image(systemName: "minus.magnifyingglass")
                    .frame(minWidth: 44, minHeight: 44)
            }
            .disabled(zoom <= 1)
            .accessibilityLabel("Zoom Out")

            Text(Double(zoom).formatted(.number.precision(.fractionLength(0...1))) + "×")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)

            Button {
                zoom = min(6, zoom * 1.5)
            } label: {
                Image(systemName: "plus.magnifyingglass")
                    .frame(minWidth: 44, minHeight: 44)
            }
            .disabled(zoom >= 6)
            .accessibilityLabel("Zoom In")
        }
        .buttonStyle(.borderless)
    }

    private func adjustmentControls(_ analysis: StampCenteringAnalyzer.Analysis) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { adjustmentButtons(analysis) }
            VStack(alignment: .leading, spacing: 8) { adjustmentButtons(analysis) }
        }
        .buttonStyle(.bordered)
    }

    @ViewBuilder
    private func adjustmentButtons(_ analysis: StampCenteringAnalyzer.Analysis) -> some View {
        Button("Adjust Stamp Outline") {
            beginEditing(.stamp, in: analysis)
        }
        if stampBounds != nil {
            Button("Adjust Design") {
                beginEditing(.design, in: analysis)
            }
        }
        if analysis.stampBounds != nil,
           stampBounds != analysis.stampBounds || designBounds != analysis.designBounds {
            Button("Restore Automatic Boundaries") {
                restoreAutomaticBoundaries(analysis)
            }
        }
    }

    private func resultsPanel(_ measurement: StampCenteringAnalyzer.Measurement) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Centering Measurement")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)

            LabeledContent {
                Text("\(measurement.leftPercent) / \(measurement.rightPercent)")
                    .monospacedDigit()
            } label: {
                Text("Left / Right")
            }
            LabeledContent {
                Text("\(measurement.topPercent) / \(measurement.bottomPercent)")
                    .monospacedDigit()
            } label: {
                Text("Top / Bottom")
            }
            Text("50 / 50 means equal opposite margins.")
                .font(.footnote)
                .foregroundStyle(.secondary)

            Divider()
            marginRow("Left Margin", value: measurement.left)
            marginRow("Right Margin", value: measurement.right)
            marginRow("Top Margin", value: measurement.top)
            marginRow("Bottom Margin", value: measurement.bottom)

            if let grade = measurement.grade {
                Divider()
                LabeledContent {
                    Text(grade.title)
                        .fontWeight(.semibold)
                } label: {
                    Text("Estimated Centering Grade")
                }
            } else {
                Text("A grade estimate requires clearly detected stamp edges.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    private func marginRow(_ label: LocalizedStringKey, value: CGFloat) -> some View {
        LabeledContent {
            Text("\(Int(value.rounded())) px")
                .monospacedDigit()
        } label: {
            Text(label)
        }
    }

    private var displayedStampBounds: CGRect? {
        edit?.boundary == .stamp ? edit?.bounds : stampBounds
    }

    private var displayedDesignBounds: CGRect? {
        edit?.boundary == .design ? edit?.bounds : designBounds
    }

    private func measurement(in analysis: StampCenteringAnalyzer.Analysis) -> StampCenteringAnalyzer.Measurement? {
        guard edit?.boundary != .stamp || stampBounds != nil || edit?.hasMoved == true,
              edit?.boundary != .design || designBounds != nil || edit?.hasMoved == true,
              let stamp = displayedStampBounds, let design = displayedDesignBounds
        else { return nil }
        return analysis.measure(stampBounds: stamp, designBounds: design)
    }

    private func guidance(for analysis: StampCenteringAnalyzer.Analysis) -> LocalizedStringKey? {
        switch analysis.issue {
        case .clippedStamp:
            return "A stamp edge appears cut off. Use a new photo with all four edges visible."
        case .perspective:
            return "The stamp appears tilted in the photo. Retake it straight from above."
        case .multipleStamps:
            return "More than one stamp was detected. Use a photo of a single stamp."
        case .unclearStampOutline, .unclearDesign, nil:
            if stampBounds == nil {
                return "Mark the four outer edges if they are all visible, or try a clearer photo."
            }
            if designBounds == nil {
                return "Adjust the design boundary if the printed edges are distinct."
            }
            return nil
        }
    }

    private func canAdjust(_ analysis: StampCenteringAnalyzer.Analysis) -> Bool {
        switch analysis.issue {
        case .clippedStamp, .perspective, .multipleStamps: return false
        case .unclearStampOutline, .unclearDesign, nil: return true
        }
    }

    private func boundaryLimits(_ boundary: CenteringBoundary, in analysis: StampCenteringAnalyzer.Analysis) -> CGRect {
        let imageBounds = CGRect(origin: .zero, size: analysis.imageSize)
        return boundary == .stamp ? imageBounds : stampBounds ?? imageBounds
    }

    private func beginEditing(_ boundary: CenteringBoundary, in analysis: StampCenteringAnalyzer.Analysis) {
        let existing = boundary == .stamp ? stampBounds : designBounds
        let limits = boundaryLimits(boundary, in: analysis)
        let inset: CGFloat = boundary == .stamp ? 0.10 : 0.17
        edit = BoundaryEdit(
            boundary: boundary,
            bounds: existing ?? limits.insetBy(dx: limits.width * inset, dy: limits.height * inset)
        )
    }

    private func move(_ corner: CenteringCorner, to point: CGPoint, in analysis: StampCenteringAnalyzer.Analysis) {
        guard var edit else { return }
        let limits = boundaryLimits(edit.boundary, in: analysis)
        let adjusted = corner.moving(in: edit.bounds, to: point, limitedTo: limits)
        guard adjusted != edit.bounds else { return }
        edit.bounds = adjusted
        edit.hasMoved = true
        self.edit = edit
    }

    private func canUse(_ edit: BoundaryEdit, in analysis: StampCenteringAnalyzer.Analysis) -> Bool {
        if edit.boundary == .stamp {
            return edit.hasMoved || stampBounds != nil
        }
        guard edit.hasMoved || designBounds != nil, let stampBounds else { return false }
        return analysis.measure(stampBounds: stampBounds, designBounds: edit.bounds) != nil
    }

    private func finish(_ edit: BoundaryEdit, in analysis: StampCenteringAnalyzer.Analysis) {
        switch edit.boundary {
        case .stamp:
            stampBounds = edit.bounds
            if let designBounds, analysis.measure(stampBounds: edit.bounds, designBounds: designBounds) == nil {
                self.designBounds = nil
            }
        case .design:
            designBounds = edit.bounds
        }
        self.edit = nil
    }

    private func restoreAutomaticBoundaries(_ analysis: StampCenteringAnalyzer.Analysis) {
        stampBounds = analysis.stampBounds
        designBounds = analysis.designBounds
        edit = nil
    }

    private func select(_ source: ImageSource) {
        request = ImageRequest(source: source)
        analysis = nil
        problem = nil
        stampBounds = nil
        designBounds = nil
        edit = nil
        zoom = 1
    }

    private func run(_ request: ImageRequest) async {
        do {
            try Task.checkCancellation()
            let measurementTask = Task.detached(priority: .userInitiated) { [source = request.source] in
                let image: UIImage
                switch source {
                case .image(let original):
                    image = original
                case .photo(let item):
                    guard let data = try await item.loadTransferable(type: Data.self),
                          let decoded = UIImage(data: data)
                    else {
                        throw CocoaError(.fileReadCorruptFile)
                    }
                    image = decoded
                case .sample:
                    image = StampCenteringAnalyzer.sampleImage()
                }
                try Task.checkCancellation()
                return try StampCenteringAnalyzer.analyze(image)
            }
            let result = try await withTaskCancellationHandler {
                try await measurementTask.value
            } onCancel: {
                measurementTask.cancel()
            }
            guard !Task.isCancelled, self.request?.id == request.id else { return }
            analysis = result
            restoreAutomaticBoundaries(result)
            self.request = nil
        } catch {
            guard !Task.isCancelled, self.request?.id == request.id else { return }
            problem = "This image could not be analyzed. Try another photo or scan."
            self.request = nil
        }
    }

    private struct BoundaryEdit {
        let boundary: CenteringBoundary
        var bounds: CGRect
        var hasMoved = false
    }

    private struct ImageRequest: Identifiable {
        let id = UUID()
        let source: ImageSource
    }

    private enum ImageSource: Sendable {
        case image(UIImage)
        case photo(PhotosPickerItem)
        case sample
    }
}

private struct CenteringImageCanvas: View {
    let image: UIImage
    let imageSize: CGSize
    let stampBounds: CGRect?
    let designBounds: CGRect?
    let editing: CenteringBoundary?
    @Binding var zoom: CGFloat
    let moveCorner: (CenteringCorner, CGPoint) -> Void

    @GestureState private var magnification: CGFloat = 1
    @Namespace private var canvasSpace

    var body: some View {
        GeometryReader { proxy in
            let effectiveZoom = min(6, max(1, zoom * magnification))
            let horizontalScale = max(1, proxy.size.width - 48) / imageSize.width
            let verticalScale = max(1, proxy.size.height - 48) / imageSize.height
            let scale = min(horizontalScale, verticalScale) * effectiveZoom
            ScrollView([.horizontal, .vertical]) {
                imageOverlay(scale: scale)
                    .padding(24)
                    .frame(minWidth: proxy.size.width, minHeight: proxy.size.height)
            }
            .defaultScrollAnchor(.center)
            .scrollDisabled(effectiveZoom <= 1)
            .simultaneousGesture(
                MagnifyGesture()
                    .updating($magnification) { value, state, _ in
                        state = value.magnification
                    }
                    .onEnded { value in
                        zoom = min(6, max(1, zoom * value.magnification))
                    }
            )
        }
        .background(Color.stampInk)
    }

    private func imageOverlay(scale: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            Image(uiImage: image)
                .resizable()
                .frame(width: imageSize.width * scale, height: imageSize.height * scale)
                .accessibilityLabel("Stamp front")

            if let stampBounds {
                overlay(.stamp, at: stampBounds, scale: scale)
            }
            if let designBounds {
                overlay(.design, at: designBounds, scale: scale)
            }
            if let editing, let bounds = editing == .stamp ? stampBounds : designBounds {
                ForEach(CenteringCorner.allCases) { corner in
                    let point = corner.point(in: bounds)
                    CenteringHandle(
                        corner: corner,
                        boundary: editing,
                        coordinateSpace: canvasSpace,
                        point: point,
                        scale: scale,
                        nudge: max(1, min(imageSize.width, imageSize.height) * 0.01),
                        onMove: { moveCorner(corner, $0) }
                    )
                    .position(x: point.x * scale, y: point.y * scale)
                }
            }
        }
        .frame(width: imageSize.width * scale, height: imageSize.height * scale, alignment: .topLeading)
        .coordinateSpace(name: canvasSpace)
    }

    private func overlay(_ boundary: CenteringBoundary, at bounds: CGRect, scale: CGFloat) -> some View {
        let rect = bounds.applying(CGAffineTransform(scaleX: scale, y: scale))
        return Path(rect)
            .stroke(.black.opacity(0.8), lineWidth: 4)
            .overlay {
                Path(rect).stroke(boundary.color, style: boundary.stroke)
            }
            .accessibilityHidden(true)
            .allowsHitTesting(false)
    }
}

private struct CenteringLegendLine: View {
    let boundary: CenteringBoundary

    var body: some View {
        Path { path in
            path.move(to: CGPoint(x: 1, y: 3))
            path.addLine(to: CGPoint(x: 17, y: 3))
        }
        .stroke(borderColor, style: boundary.stroke)
        .frame(width: 18, height: 6)
        .accessibilityHidden(true)
    }

    private var borderColor: Color {
        boundary == .stamp ? .stampBlue : .orange
    }
}

private struct CenteringHandle: View {
    let corner: CenteringCorner
    let boundary: CenteringBoundary
    let coordinateSpace: Namespace.ID
    let point: CGPoint
    let scale: CGFloat
    let nudge: CGFloat
    let onMove: (CGPoint) -> Void

    @State private var dragStart: CGPoint?

    var body: some View {
        Circle()
            .fill(boundary.color)
            .frame(width: 17, height: 17)
            .overlay { Circle().stroke(.black, lineWidth: 2) }
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
            .highPriorityGesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named(coordinateSpace))
                    .onChanged { value in
                        let start = dragStart ?? point
                        dragStart = start
                        onMove(CGPoint(
                            x: start.x + value.translation.width / scale,
                            y: start.y + value.translation.height / scale
                        ))
                    }
                    .onEnded { _ in dragStart = nil }
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(corner.title)
            .accessibilityAction(named: Text("Move Left")) { nudgeBy(x: -nudge, y: 0) }
            .accessibilityAction(named: Text("Move Right")) { nudgeBy(x: nudge, y: 0) }
            .accessibilityAction(named: Text("Move Up")) { nudgeBy(x: 0, y: -nudge) }
            .accessibilityAction(named: Text("Move Down")) { nudgeBy(x: 0, y: nudge) }
    }

    private func nudgeBy(x: CGFloat, y: CGFloat) {
        onMove(CGPoint(x: point.x + x, y: point.y + y))
    }
}

private enum CenteringBoundary {
    case stamp, design

    var color: Color { self == .stamp ? .cyan : .yellow }
    var stroke: StrokeStyle { StrokeStyle(lineWidth: 2, dash: self == .stamp ? [] : [5, 3]) }
    var instructions: LocalizedStringKey {
        switch self {
        case .stamp: "Move the handles so the outline meets the four outer edges of the stamp."
        case .design: "Move the handles to the edges of the printed design."
        }
    }
}

private enum CenteringCorner: CaseIterable, Identifiable {
    case topLeft, bottomRight

    var id: Self { self }
    var title: LocalizedStringKey {
        switch self {
        case .topLeft: "Top Left Corner"
        case .bottomRight: "Bottom Right Corner"
        }
    }

    func point(in rect: CGRect) -> CGPoint {
        switch self {
        case .topLeft: CGPoint(x: rect.minX, y: rect.minY)
        case .bottomRight: CGPoint(x: rect.maxX, y: rect.maxY)
        }
    }

    func moving(in rect: CGRect, to point: CGPoint, limitedTo limits: CGRect) -> CGRect {
        let minWidth = min(2, limits.width / 2)
        let minHeight = min(2, limits.height / 2)
        switch self {
        case .topLeft:
            let x = max(limits.minX, min(rect.maxX - minWidth, point.x))
            let y = max(limits.minY, min(rect.maxY - minHeight, point.y))
            return CGRect(x: x, y: y, width: rect.maxX - x, height: rect.maxY - y)
        case .bottomRight:
            let x = min(limits.maxX, max(rect.minX + minWidth, point.x))
            let y = min(limits.maxY, max(rect.minY + minHeight, point.y))
            return CGRect(x: rect.minX, y: rect.minY, width: x - rect.minX, height: y - rect.minY)
        }
    }
}

private extension StampCenteringAnalyzer.Grade {
    var title: LocalizedStringKey {
        switch self {
        case .average: "Average (Avg)"
        case .fine: "Fine (F)"
        case .fineToVeryFine: "Fine to Very Fine (F–VF)"
        case .veryFine: "Very Fine (VF)"
        case .extremelyFine: "Extremely Fine (XF)"
        case .superb: "Superb"
        }
    }
}
