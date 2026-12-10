import PDFKit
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
                Label("Stamp Centering Tool", systemImage: "viewfinder")
            }
            NavigationLink {
                PerforationGaugeView()
            } label: {
                Label("Perforation Gauge", systemImage: "ruler")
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
    var stampTitle: String = ""
    var identification: StampIdentification? = nil
    var onSaveCentering: ((String) -> Void)? = nil

    var body: some View {
        NavigationStack {
            CenteringAnalyzerView(
                sourceImage: sourceImage,
                initialStampTitle: stampTitle,
                initialIdentification: identification,
                onSaveCentering: onSaveCentering.map { callback in
                    { value in
                        callback(value)
                        dismiss()
                    }
                }
            )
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

    private let onSaveCentering: ((String) -> Void)?

    @State private var request: ImageRequest?
    @State private var baseSourceImage: UIImage?
    @State private var rotationDegrees: Double = 0
    @State private var photoItem: PhotosPickerItem?
    @State private var cameraImage: UIImage?
    @State private var showsCamera = false
    @State private var analysis: StampCenteringAnalyzer.Analysis?
    @State private var problem: LocalizedStringKey?
    @State private var stampBounds: CGRect?
    @State private var designBounds: CGRect?
    @State private var edit: BoundaryEdit?
    @State private var activeNudgeEdge: EdgeDirection = .left
    @State private var zoom: CGFloat = 1
    @State private var annotationOptions = StampCenteringAnalyzer.AnnotationOptions()
    @State private var gradingProfile: StampCenteringAnalyzer.GradingProfile
    @State private var widthMMText: String
    @State private var isShowingMMCalibration: Bool
    @State private var stampTitle: String
    @State private var catalogNumber: String
    @State private var collectorNotes: String = ""
    @State private var isShowingAdjustDrawer = false
    @State private var isShowingStraightenTools = false
    @State private var isShowingConditionControls = false
    @State private var exportedPDF: CenteringReportPDF?
    @State private var sharedAnnotatedImage: SharedAnnotatedImage?
    @State private var alertMessage: String?

    // Two-Stamp Quick Compare state
    @State private var isShowingCompareCard = false
    @State private var comparisonCopy: ComparisonCopy?
    @State private var isLoadingComparison = false
    @State private var showsCompareCamera = false
    @State private var compareCameraImage: UIImage?
    @State private var comparePhotoItem: PhotosPickerItem?
    @State private var comparisonError: String?

    init(
        sourceImage: UIImage? = nil,
        initialStampTitle: String = "",
        initialIdentification: StampIdentification? = nil,
        onSaveCentering: ((String) -> Void)? = nil
    ) {
        _request = State(initialValue: sourceImage.map { ImageRequest(source: .image($0)) })
        _baseSourceImage = State(initialValue: sourceImage)

        let resolvedTitle = !initialStampTitle.isEmpty
            ? initialStampTitle
            : (initialIdentification?.displayTitle ?? "")
        _stampTitle = State(initialValue: resolvedTitle)

        let resolvedCatalog = Self.catalogString(from: initialIdentification)
        _catalogNumber = State(initialValue: resolvedCatalog)

        var profile = StampCenteringAnalyzer.GradingProfile()
        let parsedWidth = Self.parseWidthMM(from: initialIdentification?.stampSizeMM)
        if let parsedWidth {
            profile.knownWidthMM = parsedWidth
        }
        if let id = initialIdentification {
            profile.gumStatus = Self.inferredGumStatus(from: id)
            let perfLower = id.perforation.lowercased()
            if perfLower.contains("imperforate") || perfLower.contains("imperf") {
                profile.format = .imperforate
            }
        }
        _gradingProfile = State(initialValue: profile)
        _widthMMText = State(initialValue: parsedWidth.map { Self.formatMMInput($0) } ?? "")
        _isShowingMMCalibration = State(initialValue: parsedWidth != nil)
        self.onSaveCentering = onSaveCentering
    }

    private static func catalogString(from identification: StampIdentification?) -> String {
        guard let id = identification else { return "" }
        if let scott = id.scottNumber?.trimmingCharacters(in: .whitespacesAndNewlines), !scott.isEmpty {
            let base = scott.lowercased().contains("scott") ? scott : "Scott #\(scott)"
            return base.hasSuffix("?") || base.lowercased().contains("est") ? base : "Est. \(base) ?"
        }
        if let michel = id.michelNumber?.trimmingCharacters(in: .whitespacesAndNewlines), !michel.isEmpty {
            return michel.lowercased().contains("michel") ? michel : "Michel #\(michel)"
        }
        if let gibbons = id.gibbonsNumber?.trimmingCharacters(in: .whitespacesAndNewlines), !gibbons.isEmpty {
            return gibbons.lowercased().contains("sg") || gibbons.lowercased().contains("gibbons") ? gibbons : "SG #\(gibbons)"
        }
        return ""
    }

    private static func parseWidthMM(from sizeText: String?) -> Double? {
        guard let raw = sizeText?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        let pattern = #"\d+(?:[.,]\d+)?"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw)),
              let range = Range(match.range, in: raw) else {
            return nil
        }
        let numberText = raw[range].replacingOccurrences(of: ",", with: ".")
        guard let value = Double(numberText), value >= 5, value <= 200 else { return nil }
        return value
    }

    private static func formatMMInput(_ value: Double) -> String {
        value.truncatingRemainder(dividingBy: 1) == 0
            ? String(Int(value))
            : String(format: "%.1f", value)
    }

    private static func inferredGumStatus(from id: StampIdentification) -> StampCenteringAnalyzer.GumStatus {
        if id.isUsed { return .used }
        let gum = id.gumType.lowercased()
        let cond = id.condition.lowercased()
        if gum.contains("never hinged") || cond.contains("mnh") || cond.contains("never hinged") {
            return .mintNeverHinged
        }
        if gum.contains("lightly hinged") || cond.contains("mlh") || cond.contains("lightly hinged") {
            return .mintLightlyHinged
        }
        if gum.contains("hinged") || cond.contains("mh") {
            return .mintHinged
        }
        if gum.contains("regum") || cond.contains("regum") {
            return .mintRegummed
        }
        if gum.contains("no gum") || gum.contains("without gum") || cond.contains("ng") {
            return .mintNoGum
        }
        return .unspecified
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if request != nil {
                    photoControls
                    ProgressView("Analyzing stamp…")
                        .frame(maxWidth: .infinity, minHeight: 150)
                } else if let analysis {
                    photoControls
                    let currentMeasurement = measurement(in: analysis)

                    if let currentMeasurement {
                        gradeBannerCard(currentMeasurement)
                    }

                    if isShowingCompareCard,
                       let currentMeasurement,
                       let activeStamp = displayedStampBounds,
                       let activeDesign = displayedDesignBounds {
                        comparisonPanel(
                            copyAAnalysis: analysis,
                            copyAStamp: activeStamp,
                            copyADesign: activeDesign,
                            copyAMeasurement: currentMeasurement
                        )
                    }

                    imagePanel(analysis, measurement: currentMeasurement)

                    conditionAndFaultsCard

                    if let currentMeasurement,
                       let activeStamp = displayedStampBounds,
                       let activeDesign = displayedDesignBounds {
                        comprehensiveReportPanel(
                            currentMeasurement,
                            analysis: analysis,
                            stampBounds: activeStamp,
                            designBounds: activeDesign
                        )
                    }
                } else {
                    emptyCaptureCard

                    if let problem {
                        Label(problem, systemImage: "exclamationmark.circle")
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 6)
                    }
                }
            }
            .frame(maxWidth: 760)
            .padding(16)
            .frame(maxWidth: .infinity)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Stamp Centering Tool")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let analysis,
               let currentMeasurement = measurement(in: analysis),
               let activeStamp = displayedStampBounds,
               let activeDesign = displayedDesignBounds {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        withAnimation(.snappy(duration: 0.22)) {
                            isShowingCompareCard.toggle()
                        }
                    } label: {
                        Label("Compare", systemImage: "rectangle.split.2x1")
                    }

                    Button {
                        generatePDFReport(
                            analysis: analysis,
                            stampBounds: activeStamp,
                            designBounds: activeDesign,
                            measurement: currentMeasurement
                        )
                    } label: {
                        Label("PDF Certificate", systemImage: "doc.richtext")
                    }
                }
            }
        }
        .fullScreenCover(isPresented: $showsCamera) {
            ImagePicker(
                source: .camera,
                image: $cameraImage,
                saveCameraCapturesToPhotoLibrary: saveCameraCapturesToPhotoLibrary,
                captureMode: .centering
            )
            .ignoresSafeArea()
        }
        .fullScreenCover(isPresented: $showsCompareCamera) {
            ImagePicker(
                source: .camera,
                image: $compareCameraImage,
                saveCameraCapturesToPhotoLibrary: saveCameraCapturesToPhotoLibrary,
                captureMode: .centering
            )
            .ignoresSafeArea()
        }
        .sheet(item: $exportedPDF) { pdf in
            NavigationStack {
                CenteringPDFPreview(url: pdf.url, title: pdf.title)
            }
        }
        .sheet(item: $sharedAnnotatedImage) { item in
            CenteringActivitySheet(activityItems: [item.image])
        }
        .alert("Notice", isPresented: Binding(
            get: { alertMessage != nil },
            set: { if !$0 { alertMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(alertMessage ?? "")
        }
        .onChange(of: cameraImage) { _, image in
            guard let image else { return }
            select(.image(image), resetRotation: true)
            cameraImage = nil
        }
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            select(.photo(item), resetRotation: true)
            photoItem = nil
        }
        .onChange(of: compareCameraImage) { _, image in
            guard let image else { return }
            loadComparison(from: .image(image))
            compareCameraImage = nil
        }
        .onChange(of: comparePhotoItem) { _, item in
            guard let item else { return }
            loadComparison(from: .photo(item))
            comparePhotoItem = nil
        }
        .onChange(of: isShowingMMCalibration) { _, enabled in
            if !enabled {
                widthMMText = ""
                gradingProfile.knownWidthMM = nil
            }
        }
        .onChange(of: widthMMText) { _, newValue in
            let cleaned = newValue.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespacesAndNewlines)
            if let val = Double(cleaned), val >= 5, val <= 200 {
                gradingProfile.knownWidthMM = val
            } else {
                gradingProfile.knownWidthMM = nil
            }
        }
        .task(id: request?.id) {
            guard let request else { return }
            await run(request)
        }
    }

    private var emptyCaptureCard: some View {
        VStack(spacing: 18) {
            ZStack {
                Circle()
                    .fill(Color.stampTeal.opacity(0.16))
                    .frame(width: 76, height: 76)
                Image(systemName: "viewfinder")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(Color.stampTeal)
            }
            .padding(.top, 8)

            VStack(spacing: 6) {
                Text("Measure Stamp Centering")
                    .font(.title3.weight(.bold))
                    .multilineTextAlignment(.center)

                Text("Take a flat photo of any stamp to calculate its PSE centering grade, margin ratios, symmetry, and export a PDF certificate.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(spacing: 10) {
                Button {
                    showsCamera = true
                } label: {
                    Label("Take Photo of Stamp", systemImage: "camera.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.borderedProminent)
                .tint(.stampBlue)
                .disabled(!UIImagePickerController.isSourceTypeAvailable(.camera))

                HStack(spacing: 10) {
                    PhotosPicker(selection: $photoItem, matching: .images) {
                        Label("Photos", systemImage: "photo.on.rectangle")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                    }
                    .buttonStyle(.bordered)

                    Button {
                        pasteFromClipboard()
                    } label: {
                        Label("Paste", systemImage: "doc.on.clipboard")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                    }
                    .buttonStyle(.bordered)
                }

                Button {
                    select(.sample, resetRotation: true)
                } label: {
                    Label("Try Sample Stamp", systemImage: "sparkles")
                        .font(.subheadline.weight(.medium))
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.stampTeal)
                .padding(.top, 4)
            }

            Text("Tip: Works on dark or light backgrounds—use the on-screen level guide to hold the camera flat above the stamp.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.top, 2)
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var photoControls: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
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
                    pasteFromClipboard()
                } label: {
                    Label("Paste", systemImage: "doc.on.clipboard")
                }

                Button {
                    select(.sample, resetRotation: true)
                } label: {
                    Label("Try Sample", systemImage: "photo")
                }
            }
            .buttonStyle(.bordered)
        }
    }

    private func pasteFromClipboard() {
        if let pasted = UIPasteboard.general.image {
            select(.image(pasted), resetRotation: true)
        } else {
            alertMessage = String(localized: "No image was found on the clipboard. Copy a stamp image first, then tap Paste.")
        }
    }

    private func gradeBannerCard(_ measurement: StampCenteringAnalyzer.Measurement) -> some View {
        let finalScore = measurement.finalNumericScore
        let accent = gradeColor(forScore: finalScore)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("OVERALL GRADE")
                        .font(.caption2.weight(.bold))
                        .tracking(0.8)
                        .foregroundStyle(.secondary)

                    Text(measurement.overallGradeCode)
                        .font(.title2.bold().monospacedDigit())
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)

                    if let finalGrade = measurement.finalGrade {
                        if measurement.profile.totalFaultDeduction > 0, let rawGrade = measurement.grade {
                            Text("Centering \(rawGrade.shortCode) (\(measurement.exactCenteringScore)) • -\(measurement.profile.totalFaultDeduction) pts faults")
                                .font(.caption)
                                .foregroundStyle(.orange)
                        } else {
                            Text(finalGrade.fullName)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Spacer()

                VStack(spacing: 1) {
                    Text("\(finalScore)\(measurement.isJumboCandidate && measurement.profile.totalFaultDeduction == 0 ? "J" : "")")
                        .font(.title2.weight(.black).monospacedDigit())
                        .foregroundStyle(.white)
                    Text("/ 100")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.85))
                }
                .frame(width: 68, height: 58)
                .background(accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            pseScaleBar(
                finalScore: finalScore,
                rawCenteringScore: measurement.profile.totalFaultDeduction > 0 ? measurement.grade?.numericScore : nil,
                accent: accent
            )
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(accent.opacity(0.35), lineWidth: 1)
        }
    }

    private func pseScaleBar(finalScore: Int, rawCenteringScore: Int?, accent: Color) -> some View {
        let fraction = CGFloat(min(max(Double(finalScore - 50) / 50.0, 0), 1))
        return VStack(spacing: 6) {
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color(.systemGray5))
                        .frame(height: 8)
                    Capsule()
                        .fill(accent)
                        .frame(width: max(10, proxy.size.width * fraction), height: 8)

                    if let rawCenteringScore {
                        let rawFrac = CGFloat(min(max(Double(rawCenteringScore - 50) / 50.0, 0), 1))
                        Circle()
                            .stroke(Color.secondary, lineWidth: 2)
                            .frame(width: 12, height: 12)
                            .offset(x: min(max(0, proxy.size.width * rawFrac - 6), max(0, proxy.size.width - 12)))
                    }

                    Circle()
                        .fill(Color(.systemBackground))
                        .frame(width: 14, height: 14)
                        .overlay { Circle().stroke(accent, lineWidth: 3) }
                        .offset(x: min(max(0, proxy.size.width * fraction - 7), max(0, proxy.size.width - 14)))
                }
            }
            .frame(height: 14)

            HStack {
                Text("50 Avg")
                Spacer()
                Text("70 F")
                Spacer()
                Text("80 VF")
                Spacer()
                Text("90 XF")
                Spacer()
                Text("100 Gem")
            }
            .font(.caption2.monospacedDigit())
            .foregroundStyle(.secondary)
        }
    }

    private func gradeColor(forScore score: Int) -> Color {
        switch score {
        case 95...: return .green
        case 85..<95: return .stampTeal
        case 75..<85: return .stampBlue
        case 70..<75: return .orange
        default: return .red
        }
    }

    private func imagePanel(
        _ analysis: StampCenteringAnalyzer.Analysis,
        measurement: StampCenteringAnalyzer.Measurement?
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            CenteringImageCanvas(
                image: analysis.image,
                imageSize: analysis.imageSize,
                stampBounds: displayedStampBounds,
                designBounds: displayedDesignBounds,
                measurement: measurement,
                annotationOptions: annotationOptions,
                editing: edit?.boundary,
                zoom: $zoom,
                moveCorner: { corner, point in
                    move(corner, to: point, in: analysis)
                }
            )
            .frame(height: horizontalSizeClass == .regular ? 465 : 340)
            .clipShape(RoundedRectangle(cornerRadius: 12))

            // Compact iOS overlay & adjust chip strip
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    let adjustHighlighted = isShowingAdjustDrawer || edit != nil
                    Button {
                        withAnimation(.snappy(duration: 0.2)) {
                            if edit != nil {
                                edit = nil
                                isShowingAdjustDrawer = false
                            } else {
                                isShowingAdjustDrawer.toggle()
                            }
                        }
                    } label: {
                        Label("Adjust", systemImage: "crop.rotate")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                adjustHighlighted ? Color.stampBlue.opacity(0.22) : Color(.secondarySystemGroupedBackground),
                                in: Capsule()
                            )
                            .foregroundStyle(adjustHighlighted ? Color.stampBlue : .primary)
                            .overlay {
                                Capsule().stroke(adjustHighlighted ? Color.stampBlue.opacity(0.5) : Color.primary.opacity(0.12), lineWidth: 1)
                            }
                    }
                    .buttonStyle(.plain)

                    overlayToggleChip("Boundaries", systemImage: "rectangle.dashed", isOn: $annotationOptions.showBoundaries)
                    overlayToggleChip("Margins", systemImage: "arrow.left.and.right", isOn: $annotationOptions.showMarginCallouts)
                    overlayToggleChip("Crosshairs", systemImage: "plus.circle", isOn: $annotationOptions.showCenterCrosshairs)
                    overlayToggleChip("Grid", systemImage: "grid", isOn: $annotationOptions.showAlignmentGrid)
                }
            }

            if edit == nil {
                if analysis.lightBackgroundNeedsVerification, stampBounds == analysis.stampBounds {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "info.circle.fill")
                            .foregroundStyle(Color.stampBlue)
                            .padding(.top, 1)
                        Text(analysis.usedLightBackground
                             ? "Light background blended with stamp paper. Tap Adjust Stamp Outline to align the cyan box to the perforations."
                             : "Estimated from handheld photo. Drag any corner in Adjust with the magnifier to fine-tune boundaries.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.stampBlue.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                } else if analysis.wasPerspectiveCorrected || analysis.wasExtractedFromScene {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "wand.and.stars")
                            .foregroundStyle(Color.stampTeal)
                            .padding(.top, 1)
                        Text(analysis.wasExtractedFromScene && analysis.wasPerspectiveCorrected
                             ? "Stamp auto-isolated from album mount and perspective-straightened. Tap Adjust to refine boundaries if needed."
                             : analysis.wasExtractedFromScene
                             ? "Stamp auto-isolated from album mount. Tap Adjust if you want to refine the boundaries."
                             : "Camera tilt was automatically perspective-straightened. Tap Adjust if you want to refine the boundaries.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.stampTeal.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }

            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 12) { imageLabels }
                VStack(alignment: .leading, spacing: 8) { imageLabels }
            }

            if let edit {
                Text(edit.boundary.instructions)
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                fineNudgeBar(for: edit, in: analysis)

                HStack {
                    Button("Cancel", role: .cancel) { self.edit = nil }
                        .buttonStyle(.bordered)
                    Button("Use Boundary") { finish(edit, in: analysis) }
                        .buttonStyle(.borderedProminent)
                        .disabled(!canUse(edit, in: analysis))
                }
            } else if isShowingAdjustDrawer || stampBounds == nil || designBounds == nil || analysis.lightBackgroundNeedsVerification {
                if let guidance = guidance(for: analysis) {
                    Text(guidance)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 10) {
                    adjustmentControls(analysis)

                    if baseSourceImage != nil {
                        Button {
                            withAnimation(.snappy(duration: 0.2)) {
                                isShowingStraightenTools.toggle()
                            }
                        } label: {
                            HStack {
                                Label("Rotate & Deskew", systemImage: "rotate.right")
                                    .font(.caption.weight(.semibold))
                                Spacer()
                                Image(systemName: isShowingStraightenTools ? "chevron.up" : "chevron.down")
                                    .font(.caption2)
                            }
                            .foregroundStyle(.secondary)
                            .padding(.top, 2)
                        }
                        .buttonStyle(.plain)

                        if isShowingStraightenTools {
                            straightenControlsCard
                        }
                    }
                }
                .padding(12)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
    }

    private var straightenControlsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Button {
                    applyRotationDelta(-90)
                } label: {
                    Label("−90°", systemImage: "rotate.left")
                }
                .buttonStyle(.bordered)

                Button {
                    applyRotationDelta(90)
                } label: {
                    Label("+90°", systemImage: "rotate.right")
                }
                .buttonStyle(.bordered)

                Spacer()

                Text(String(format: "%.1f°", rotationDegrees))
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.secondary)

                if abs(rotationDegrees) > 0.05 {
                    Button("Reset") {
                        rotationDegrees = 0
                        reanalyzeWithCurrentRotation()
                    }
                    .font(.caption.weight(.semibold))
                }
            }

            HStack(spacing: 10) {
                Text("Deskew")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Slider(value: $rotationDegrees, in: -15...15, step: 0.5)
                    .tint(.stampBlue)
                Button("Apply") {
                    reanalyzeWithCurrentRotation()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
        }
        .padding(12)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func fineNudgeBar(for edit: BoundaryEdit, in analysis: StampCenteringAnalyzer.Analysis) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Picker("Edge", selection: $activeNudgeEdge) {
                    Text("Left").tag(EdgeDirection.left)
                    Text("Right").tag(EdgeDirection.right)
                    Text("Top").tag(EdgeDirection.top)
                    Text("Bottom").tag(EdgeDirection.bottom)
                }
                .pickerStyle(.segmented)

                Button {
                    nudgeEdge(activeNudgeEdge, by: -1, in: analysis)
                } label: {
                    Image(systemName: "minus")
                        .font(.body.weight(.bold))
                        .frame(width: 40, height: 36)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel("Nudge edge inward")

                Button {
                    nudgeEdge(activeNudgeEdge, by: 1, in: analysis)
                } label: {
                    Image(systemName: "plus")
                        .font(.body.weight(.bold))
                        .frame(width: 40, height: 36)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel("Nudge edge outward")
            }
        }
        .padding(10)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var conditionAndFaultsCard: some View {
        DisclosureGroup(isExpanded: $isShowingConditionControls) {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Stamp Format")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Picker("Stamp Format", selection: $gradingProfile.format) {
                        ForEach(StampCenteringAnalyzer.StampFormat.allCases) { format in
                            Text(format.localizedTitle).tag(format)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                HStack {
                    Text("Gum / Status")
                        .font(.subheadline)
                    Spacer()
                    Menu {
                        ForEach(StampCenteringAnalyzer.GumStatus.allCases) { status in
                            Button {
                                gradingProfile.gumStatus = status
                            } label: {
                                if gradingProfile.gumStatus == status {
                                    Label(status.localizedTitle, systemImage: "checkmark")
                                } else {
                                    Text(status.localizedTitle)
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(gradingProfile.gumStatus.localizedTitle)
                                .font(.subheadline.weight(.medium))
                                .lineLimit(1)
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.caption2)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Faults & Deductions")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        if gradingProfile.totalFaultDeduction > 0 {
                            Text("-\(gradingProfile.totalFaultDeduction) pts")
                                .font(.caption.weight(.bold).monospacedDigit())
                                .foregroundStyle(.orange)
                        }
                    }

                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 148), spacing: 8, alignment: .leading)],
                        alignment: .leading,
                        spacing: 8
                    ) {
                        ForEach(StampCenteringAnalyzer.StampFault.allCases) { fault in
                            let isSelected = gradingProfile.faults.contains(fault)
                            Button {
                                if isSelected {
                                    gradingProfile.faults.remove(fault)
                                } else {
                                    gradingProfile.faults.insert(fault)
                                }
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                        .font(.caption)
                                    Text("\(fault.localizedTitle) (-\(fault.pointDeduction))")
                                        .font(.caption.weight(.medium))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.8)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    isSelected ? Color.orange.opacity(0.20) : Color(.tertiarySystemGroupedBackground),
                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                )
                                .foregroundStyle(isSelected ? .orange : .primary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Toggle(isOn: $isShowingMMCalibration.animation(.snappy(duration: 0.2))) {
                    Text("Calibrate width in mm")
                        .font(.subheadline)
                }

                if isShowingMMCalibration {
                    HStack(spacing: 10) {
                        Text("Stamp Width (mm)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        TextField("e.g. 25", text: $widthMMText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 90)
                    }
                }
            }
            .padding(.top, 10)
        } label: {
            HStack {
                Label("Format, Gum & Fault Adjustments", systemImage: "slider.horizontal.3")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if gradingProfile.totalFaultDeduction > 0 || gradingProfile.gumStatus != .unspecified || gradingProfile.format != .perforated {
                    Text(conditionSummaryBadge)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var conditionSummaryBadge: String {
        var parts: [String] = []
        if gradingProfile.format != .perforated { parts.append(gradingProfile.format.localizedTitle) }
        if !gradingProfile.gumStatus.abbreviation.isEmpty { parts.append(gradingProfile.gumStatus.abbreviation) }
        if gradingProfile.totalFaultDeduction > 0 { parts.append("-\(gradingProfile.totalFaultDeduction)") }
        return parts.joined(separator: " • ")
    }

    private func overlayToggleChip(_ title: LocalizedStringKey, systemImage: String, isOn: Binding<Bool>) -> some View {
        Button {
            isOn.wrappedValue.toggle()
        } label: {
            Label(title, systemImage: systemImage)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    isOn.wrappedValue ? Color.stampTeal.opacity(0.22) : Color(.secondarySystemGroupedBackground),
                    in: Capsule()
                )
                .foregroundStyle(isOn.wrappedValue ? Color.stampTeal : .secondary)
                .overlay {
                    Capsule().stroke(isOn.wrappedValue ? Color.stampTeal.opacity(0.45) : Color.primary.opacity(0.1), lineWidth: 1)
                }
        }
        .buttonStyle(.plain)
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

    private func comprehensiveReportPanel(
        _ measurement: StampCenteringAnalyzer.Measurement,
        analysis: StampCenteringAnalyzer.Analysis,
        stampBounds: CGRect,
        designBounds: CGRect
    ) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Centering Report")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)

                axisBalanceBar(
                    title: "Left / Right",
                    firstPercent: measurement.leftPercent,
                    secondPercent: measurement.rightPercent,
                    symmetry: measurement.horizontalBalancePercent,
                    shift: measurement.horizontalShiftDescription
                )

                axisBalanceBar(
                    title: "Top / Bottom",
                    firstPercent: measurement.topPercent,
                    secondPercent: measurement.bottomPercent,
                    symmetry: measurement.verticalBalancePercent,
                    shift: measurement.verticalShiftDescription
                )

                Divider()

                if let rawGrade = measurement.grade {
                    LabeledContent("Optical Centering") {
                        Text("\(rawGrade.shortCode) (\(measurement.exactCenteringScore))")
                            .fontWeight(.semibold)
                            .monospacedDigit()
                    }
                }

                LabeledContent("Overall Symmetry") {
                    Text(String(format: "%.1f%%", measurement.overallBalancePercent))
                        .fontWeight(.semibold)
                        .monospacedDigit()
                }

                LabeledContent("Design Clearance") {
                    Text(measurement.clearanceStatus.localizedTitle)
                        .fontWeight(.medium)
                }

                Divider()

                marginRow("Top Margin", px: measurement.top, share: measurement.topMarginSharePercent, mm: measurement.topMM)
                marginRow("Bottom Margin", px: measurement.bottom, share: measurement.bottomMarginSharePercent, mm: measurement.bottomMM)
                marginRow("Left Margin", px: measurement.left, share: measurement.leftMarginSharePercent, mm: measurement.leftMM)
                marginRow("Right Margin", px: measurement.right, share: measurement.rightMarginSharePercent, mm: measurement.rightMM)

                Divider()

                Text(measurement.summaryNarrative)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))

            // Certificate Details & Export Card
            VStack(alignment: .leading, spacing: 12) {
                Text("Certificate & Export")
                    .font(.headline)

                TextField("Stamp title (optional, shown on PDF)", text: $stampTitle)
                    .textFieldStyle(.roundedBorder)

                TextField("Catalog # (optional, e.g. Scott #294)", text: $catalogNumber)
                    .textFieldStyle(.roundedBorder)

                TextField("Collector notes (optional)", text: $collectorNotes, axis: .vertical)
                    .lineLimit(2...4)
                    .textFieldStyle(.roundedBorder)

                Button {
                    generatePDFReport(
                        analysis: analysis,
                        stampBounds: stampBounds,
                        designBounds: designBounds,
                        measurement: measurement
                    )
                } label: {
                    Label("Create PDF Certificate", systemImage: "doc.richtext")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .tint(.stampBlue)

                HStack(spacing: 10) {
                    Button {
                        let annotated = analysis.annotatedImage(
                            stampBounds: stampBounds,
                            designBounds: designBounds,
                            measurement: measurement,
                            options: annotationOptions
                        )
                        sharedAnnotatedImage = SharedAnnotatedImage(image: annotated)
                    } label: {
                        Label("Share Image", systemImage: "photo.badge.arrow.down")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                    }
                    .buttonStyle(.bordered)

                    Button {
                        withAnimation(.snappy(duration: 0.22)) {
                            isShowingCompareCard = true
                        }
                    } label: {
                        Label("Compare", systemImage: "rectangle.split.2x1")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                    }
                    .buttonStyle(.bordered)
                }

                if let onSaveCentering {
                    Button {
                        onSaveCentering(measurement.canonicalCenteringString)
                    } label: {
                        Label("Save Centering to Stamp", systemImage: "checkmark.circle.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.stampTeal)
                }
            }
            .padding(16)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private func axisBalanceBar(
        title: LocalizedStringKey,
        firstPercent: Int,
        secondPercent: Int,
        symmetry: Double,
        shift: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.subheadline.weight(.medium))
                Spacer()
                Text("\(firstPercent) / \(secondPercent)")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
            }

            GeometryReader { proxy in
                let split = CGFloat(min(max(firstPercent, 5), 95)) / 100.0
                ZStack(alignment: .leading) {
                    HStack(spacing: 2) {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color.stampBlue)
                            .frame(width: max(6, proxy.size.width * split - 1))
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color.stampTeal)
                    }
                    Rectangle()
                        .fill(Color.white.opacity(0.85))
                        .frame(width: 2, height: 12)
                        .offset(x: proxy.size.width / 2 - 1)
                }
            }
            .frame(height: 8)

            HStack {
                Text(String(format: "%.1f%%", symmetry))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                Spacer()
                Text(shift)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func marginRow(_ label: LocalizedStringKey, px: CGFloat, share: Double, mm: Double?) -> some View {
        LabeledContent {
            if let mm {
                Text(String(format: "%.2f mm • %d px (%.1f%%)", mm, Int(px.rounded()), share))
                    .monospacedDigit()
            } else {
                Text(String(format: "%d px (%.1f%%)", Int(px.rounded()), share))
                    .monospacedDigit()
            }
        } label: {
            Text(label)
        }
    }

    private func generatePDFReport(
        analysis: StampCenteringAnalyzer.Analysis,
        stampBounds: CGRect,
        designBounds: CGRect,
        measurement: StampCenteringAnalyzer.Measurement
    ) {
        do {
            let annotated = analysis.annotatedImage(
                stampBounds: stampBounds,
                designBounds: designBounds,
                measurement: measurement,
                options: annotationOptions
            )
            let url = try PDFExporter.exportCenteringReport(
                annotatedImage: annotated,
                measurement: measurement,
                stampTitle: stampTitle,
                catalogNumber: catalogNumber,
                collectorNotes: collectorNotes,
                annotationOptions: annotationOptions
            )
            let title = stampTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? String(localized: "Centering Certificate")
                : stampTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            exportedPDF = CenteringReportPDF(url: url, title: title)
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    private func applyRotationDelta(_ delta: Double) {
        guard let currentBase = baseSourceImage else { return }
        let rotated = StampCenteringAnalyzer.rotateImage(currentBase, byDegrees: delta)
        baseSourceImage = rotated
        rotationDegrees = 0
        select(.image(rotated), resetRotation: false)
    }

    private func reanalyzeWithCurrentRotation() {
        guard let currentBase = baseSourceImage else { return }
        let rotated = StampCenteringAnalyzer.rotateImage(currentBase, byDegrees: rotationDegrees)
        select(.image(rotated), resetRotation: false)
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
        return analysis.measure(stampBounds: stamp, designBounds: design, profile: gradingProfile)
    }

    private func guidance(for analysis: StampCenteringAnalyzer.Analysis) -> LocalizedStringKey? {
        if stampBounds == nil {
            switch analysis.issue {
            case .clippedStamp:
                return "A stamp edge appears near the frame border. Tap Adjust Stamp Outline to place boundaries manually, or retake the photo."
            case .perspective:
                return "The stamp appears tilted. Use Rotate/Deskew above or tap Adjust Stamp Outline to measure manually."
            case .multipleStamps:
                return "More than one object was detected (e.g., stamp on cover). Tap Adjust Stamp Outline to frame the stamp manually."
            case .unclearStampOutline, .unclearDesign, nil:
                return "Tap Adjust Stamp Outline to frame the four outer edges manually, or try a darker background."
            }
        }
        if designBounds == nil {
            return "Tap Adjust Design to frame the printed design edges."
        }
        return nil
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

    private enum EdgeDirection: Hashable {
        case left, right, top, bottom
    }

    private func nudgeEdge(_ edge: EdgeDirection, by delta: CGFloat, in analysis: StampCenteringAnalyzer.Analysis) {
        guard var edit else { return }
        let limits = boundaryLimits(edit.boundary, in: analysis)
        let minDim: CGFloat = 4
        var r = edit.bounds
        switch edge {
        case .left:
            let newX = min(max(limits.minX, r.minX + delta), r.maxX - minDim)
            r = CGRect(x: newX, y: r.minY, width: r.maxX - newX, height: r.height)
        case .right:
            let newMaxX = max(min(limits.maxX, r.maxX + delta), r.minX + minDim)
            r = CGRect(x: r.minX, y: r.minY, width: newMaxX - r.minX, height: r.height)
        case .top:
            let newY = min(max(limits.minY, r.minY + delta), r.maxY - minDim)
            r = CGRect(x: r.minX, y: newY, width: r.width, height: r.maxY - newY)
        case .bottom:
            let newMaxY = max(min(limits.maxY, r.maxY + delta), r.minY + minDim)
            r = CGRect(x: r.minX, y: r.minY, width: r.width, height: newMaxY - r.minY)
        }
        edit.bounds = r
        edit.hasMoved = true
        self.edit = edit
    }

    private func canUse(_ edit: BoundaryEdit, in analysis: StampCenteringAnalyzer.Analysis) -> Bool {
        if edit.boundary == .stamp {
            return edit.hasMoved || stampBounds != nil
        }
        guard edit.hasMoved || designBounds != nil, let stampBounds else { return false }
        return analysis.measure(stampBounds: stampBounds, designBounds: edit.bounds, profile: gradingProfile) != nil
    }

    private func finish(_ edit: BoundaryEdit, in analysis: StampCenteringAnalyzer.Analysis) {
        switch edit.boundary {
        case .stamp:
            stampBounds = edit.bounds
            if let designBounds, analysis.measure(stampBounds: edit.bounds, designBounds: designBounds, profile: gradingProfile) == nil {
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

    private func select(_ source: ImageSource, resetRotation: Bool) {
        if resetRotation {
            rotationDegrees = 0
            if case .image(let img) = source {
                baseSourceImage = img
            } else {
                baseSourceImage = nil
            }
        }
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
                let analyzed = try StampCenteringAnalyzer.analyze(image)
                return (image, analyzed)
            }
            let (resolvedImage, result) = try await withTaskCancellationHandler {
                try await measurementTask.value
            } onCancel: {
                measurementTask.cancel()
            }
            guard !Task.isCancelled, self.request?.id == request.id else { return }
            if baseSourceImage == nil {
                baseSourceImage = resolvedImage
            }
            analysis = result
            if gradingProfile.format != .onCover {
                gradingProfile.format = result.detectedFormat
            }
            restoreAutomaticBoundaries(result)
            self.request = nil
        } catch {
            guard !Task.isCancelled, self.request?.id == request.id else { return }
            problem = "This image could not be analyzed. Try another photo or scan."
            self.request = nil
        }
    }

    // MARK: - Two-Stamp Quick Compare

    private func comparisonPanel(
        copyAAnalysis: StampCenteringAnalyzer.Analysis,
        copyAStamp: CGRect,
        copyADesign: CGRect,
        copyAMeasurement: StampCenteringAnalyzer.Measurement
    ) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Side-by-Side Compare", systemImage: "rectangle.split.2x1")
                    .font(.headline)
                Spacer()
                Button {
                    withAnimation(.snappy(duration: 0.2)) {
                        isShowingCompareCard = false
                    }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close comparison")
            }

            if isLoadingComparison {
                ProgressView("Analyzing Copy B…")
                    .frame(maxWidth: .infinity, minHeight: 100)
            } else if let copyB = comparisonCopy,
                      let copyBMeasurement = copyB.measurement {
                let scoreA = copyAMeasurement.finalNumericScore
                let scoreB = copyBMeasurement.finalNumericScore
                let delta = scoreA - scoreB

                HStack(spacing: 10) {
                    compareStampTile(
                        label: "Copy A",
                        image: copyAAnalysis.annotatedImage(
                            stampBounds: copyAStamp,
                            designBounds: copyADesign,
                            measurement: copyAMeasurement,
                            options: annotationOptions
                        ),
                        measurement: copyAMeasurement,
                        isWinner: delta > 0
                    )

                    compareStampTile(
                        label: "Copy B",
                        image: copyB.annotatedImage,
                        measurement: copyBMeasurement,
                        isWinner: delta < 0
                    )
                }

                // Winner summary banner
                HStack(spacing: 6) {
                    Image(systemName: delta == 0 ? "equal.circle.fill" : "trophy.fill")
                        .foregroundStyle(delta == 0 ? Color.stampBlue : .green)
                    if delta > 0 {
                        Text("Copy A is better centered (+\(delta) pts)")
                            .font(.subheadline.weight(.semibold))
                    } else if delta < 0 {
                        Text("Copy B is better centered (+\(-delta) pts)")
                            .font(.subheadline.weight(.semibold))
                    } else {
                        Text("Both copies grade equally (\(scoreA) / 100)")
                            .font(.subheadline.weight(.semibold))
                    }
                    Spacer()
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(
                    (delta == 0 ? Color.stampBlue : Color.green).opacity(0.12),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                )

                // Compact side-by-side metrics table
                VStack(spacing: 6) {
                    compareMetricRow(
                        "Overall Grade",
                        valueA: copyAMeasurement.overallGradeCode,
                        valueB: copyBMeasurement.overallGradeCode,
                        highlightA: delta > 0,
                        highlightB: delta < 0
                    )
                    compareMetricRow(
                        "Exact Score",
                        valueA: "\(copyAMeasurement.exactCenteringScore)",
                        valueB: "\(copyBMeasurement.exactCenteringScore)",
                        highlightA: copyAMeasurement.exactCenteringScore > copyBMeasurement.exactCenteringScore,
                        highlightB: copyBMeasurement.exactCenteringScore > copyAMeasurement.exactCenteringScore
                    )
                    compareMetricRow(
                        "Left / Right",
                        valueA: "\(copyAMeasurement.leftPercent)/\(copyAMeasurement.rightPercent)",
                        valueB: "\(copyBMeasurement.leftPercent)/\(copyBMeasurement.rightPercent)",
                        highlightA: copyAMeasurement.horizontalBalancePercent > copyBMeasurement.horizontalBalancePercent + 0.5,
                        highlightB: copyBMeasurement.horizontalBalancePercent > copyAMeasurement.horizontalBalancePercent + 0.5
                    )
                    compareMetricRow(
                        "Top / Bottom",
                        valueA: "\(copyAMeasurement.topPercent)/\(copyAMeasurement.bottomPercent)",
                        valueB: "\(copyBMeasurement.topPercent)/\(copyBMeasurement.bottomPercent)",
                        highlightA: copyAMeasurement.verticalBalancePercent > copyBMeasurement.verticalBalancePercent + 0.5,
                        highlightB: copyBMeasurement.verticalBalancePercent > copyAMeasurement.verticalBalancePercent + 0.5
                    )
                    compareMetricRow(
                        "Overall Symmetry",
                        valueA: String(format: "%.1f%%", copyAMeasurement.overallBalancePercent),
                        valueB: String(format: "%.1f%%", copyBMeasurement.overallBalancePercent),
                        highlightA: copyAMeasurement.overallBalancePercent > copyBMeasurement.overallBalancePercent + 0.5,
                        highlightB: copyBMeasurement.overallBalancePercent > copyAMeasurement.overallBalancePercent + 0.5
                    )
                    compareMetricRow(
                        "Clearance",
                        valueA: copyAMeasurement.clearanceStatus.localizedTitle,
                        valueB: copyBMeasurement.clearanceStatus.localizedTitle,
                        highlightA: false,
                        highlightB: false
                    )
                }

                HStack(spacing: 8) {
                    Button {
                        swapComparisonWithPrimary(
                            copyAAnalysis: copyAAnalysis,
                            copyAStamp: copyAStamp,
                            copyADesign: copyADesign,
                            copyAMeasurement: copyAMeasurement
                        )
                    } label: {
                        Label("Swap A ↔ B", systemImage: "arrow.left.arrow.right")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)

                    compareSourceMenu(label: "Replace Copy B")
                }
            } else {
                Text("Load a second copy of the stamp to compare centering side by side.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                if let comparisonError {
                    Text(comparisonError)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }

                HStack(spacing: 8) {
                    Button {
                        showsCompareCamera = true
                    } label: {
                        Label("Camera", systemImage: "camera")
                    }
                    .disabled(!UIImagePickerController.isSourceTypeAvailable(.camera))

                    PhotosPicker(selection: $comparePhotoItem, matching: .images) {
                        Label("Photos", systemImage: "photo.on.rectangle")
                    }

                    Button {
                        if let pasted = UIPasteboard.general.image {
                            loadComparison(from: .image(pasted))
                        } else {
                            alertMessage = String(localized: "No image was found on the clipboard. Copy a stamp image first, then tap Paste.")
                        }
                    } label: {
                        Label("Paste", systemImage: "doc.on.clipboard")
                    }
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.stampBlue.opacity(0.28), lineWidth: 1)
        }
    }

    private func compareStampTile(
        label: LocalizedStringKey,
        image: UIImage,
        measurement: StampCenteringAnalyzer.Measurement,
        isWinner: Bool
    ) -> some View {
        let score = measurement.finalNumericScore
        let accent = gradeColor(forScore: score)
        return VStack(spacing: 8) {
            HStack(spacing: 4) {
                Text(label)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                if isWinner {
                    Image(systemName: "crown.fill")
                        .font(.caption2)
                        .foregroundStyle(.green)
                }
                Spacer()
                Text(measurement.overallGradeCode)
                    .font(.caption.weight(.bold).monospacedDigit())
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(accent, in: Capsule())
                    .foregroundStyle(.white)
            }

            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .frame(height: 145)
                .frame(maxWidth: .infinity)
                .background(Color.stampInk, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(isWinner ? Color.green.opacity(0.8) : Color.primary.opacity(0.1), lineWidth: isWinner ? 2 : 1)
                }
        }
        .frame(maxWidth: .infinity)
    }

    private func compareMetricRow(
        _ label: LocalizedStringKey,
        valueA: String,
        valueB: String,
        highlightA: Bool,
        highlightB: Bool
    ) -> some View {
        HStack(spacing: 6) {
            Text(valueA)
                .font(.caption.weight(highlightA ? .bold : .medium).monospacedDigit())
                .foregroundStyle(highlightA ? .green : .primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            Text(label)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: 96, alignment: .center)
                .lineLimit(1)

            Text(valueB)
                .font(.caption.weight(highlightB ? .bold : .medium).monospacedDigit())
                .foregroundStyle(highlightB ? .green : .primary)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.vertical, 3)
    }

    private func compareSourceMenu(label: LocalizedStringKey) -> some View {
        Menu {
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button {
                    showsCompareCamera = true
                } label: {
                    Label("Camera", systemImage: "camera")
                }
            }
            Button {
                if let pasted = UIPasteboard.general.image {
                    loadComparison(from: .image(pasted))
                } else {
                    alertMessage = String(localized: "No image was found on the clipboard. Copy a stamp image first, then tap Paste.")
                }
            } label: {
                Label("Paste from Clipboard", systemImage: "doc.on.clipboard")
            }
            Button(role: .destructive) {
                comparisonCopy = nil
                comparisonError = nil
            } label: {
                Label("Clear Copy B", systemImage: "trash")
            }
        } label: {
            Label(label, systemImage: "photo.badge.plus")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
    }

    private func loadComparison(from source: ImageSource) {
        isLoadingComparison = true
        comparisonError = nil
        Task {
            do {
                let resolved: UIImage
                switch source {
                case .image(let img):
                    resolved = img
                case .photo(let item):
                    guard let data = try await item.loadTransferable(type: Data.self),
                          let decoded = UIImage(data: data) else {
                        throw CocoaError(.fileReadCorruptFile)
                    }
                    resolved = decoded
                case .sample:
                    resolved = StampCenteringAnalyzer.sampleImage()
                }

                let analyzed = try await Task.detached(priority: .userInitiated) {
                    try StampCenteringAnalyzer.analyze(resolved)
                }.value

                guard let sBounds = analyzed.stampBounds,
                      let dBounds = analyzed.designBounds else {
                    isLoadingComparison = false
                    comparisonError = String(localized: "Could not automatically detect Copy B’s borders. Try a clearer photo or flatter angle.")
                    return
                }

                var profileB = StampCenteringAnalyzer.GradingProfile()
                profileB.format = analyzed.detectedFormat
                profileB.knownWidthMM = gradingProfile.knownWidthMM
                let measured = analyzed.measure(stampBounds: sBounds, designBounds: dBounds, profile: profileB)
                let annotated: UIImage
                if let measured {
                    annotated = analyzed.annotatedImage(
                        stampBounds: sBounds,
                        designBounds: dBounds,
                        measurement: measured,
                        options: annotationOptions
                    )
                } else {
                    annotated = analyzed.image
                }

                comparisonCopy = ComparisonCopy(
                    sourceImage: resolved,
                    analysis: analyzed,
                    stampBounds: sBounds,
                    designBounds: dBounds,
                    measurement: measured,
                    annotatedImage: annotated
                )
                isLoadingComparison = false
            } catch {
                isLoadingComparison = false
                comparisonError = String(localized: "Could not analyze Copy B. Try another photo.")
            }
        }
    }

    private func swapComparisonWithPrimary(
        copyAAnalysis: StampCenteringAnalyzer.Analysis,
        copyAStamp: CGRect,
        copyADesign: CGRect,
        copyAMeasurement: StampCenteringAnalyzer.Measurement
    ) {
        guard let copyB = comparisonCopy else { return }
        let oldCopyAImage = baseSourceImage ?? copyAAnalysis.image
        let oldCopyAAnnotated = copyAAnalysis.annotatedImage(
            stampBounds: copyAStamp,
            designBounds: copyADesign,
            measurement: copyAMeasurement,
            options: annotationOptions
        )

        // Promote Copy B to primary
        baseSourceImage = copyB.sourceImage
        rotationDegrees = 0
        analysis = copyB.analysis
        stampBounds = copyB.stampBounds
        designBounds = copyB.designBounds
        if gradingProfile.format != .onCover {
            gradingProfile.format = copyB.analysis.detectedFormat
        }
        edit = nil
        zoom = 1

        // Demote Copy A into comparison slot
        comparisonCopy = ComparisonCopy(
            sourceImage: oldCopyAImage,
            analysis: copyAAnalysis,
            stampBounds: copyAStamp,
            designBounds: copyADesign,
            measurement: copyAMeasurement,
            annotatedImage: oldCopyAAnnotated
        )
    }

    private struct ComparisonCopy {
        let sourceImage: UIImage
        let analysis: StampCenteringAnalyzer.Analysis
        let stampBounds: CGRect
        let designBounds: CGRect
        let measurement: StampCenteringAnalyzer.Measurement?
        let annotatedImage: UIImage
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

    private struct CenteringReportPDF: Identifiable {
        let id = UUID()
        let url: URL
        let title: String
    }

    private struct SharedAnnotatedImage: Identifiable {
        let id = UUID()
        let image: UIImage
    }
}

private struct CenteringActivitySheet: UIViewControllerRepresentable {
    let activityItems: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

private struct CenteringPDFPreview: View {
    @Environment(\.dismiss) private var dismiss
    let url: URL
    let title: String

    var body: some View {
        CenteringPDFKitRepresentable(url: url)
            .ignoresSafeArea(edges: .bottom)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") { dismiss() }
                }

                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        printPDF()
                    } label: {
                        Image(systemName: "printer")
                    }
                    .accessibilityLabel("Print")

                    ShareLink(item: url) {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityLabel("Share")
                }
            }
    }

    private func printPDF() {
        let printController = UIPrintInteractionController.shared
        let info = UIPrintInfo(dictionary: nil)
        info.outputType = .general
        info.jobName = title
        printController.printInfo = info
        printController.printingItem = url
        printController.present(animated: true)
    }
}

private struct CenteringPDFKitRepresentable: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> PDFView {
        let pdfView = PDFView()
        pdfView.autoScales = true
        pdfView.displayMode = .singlePageContinuous
        pdfView.displayDirection = .vertical
        pdfView.backgroundColor = .systemBackground
        return pdfView
    }

    func updateUIView(_ pdfView: PDFView, context: Context) {
        if pdfView.document?.documentURL != url {
            pdfView.document = PDFDocument(url: url)
        }
    }
}

private struct CenteringImageCanvas: View {
    let image: UIImage
    let imageSize: CGSize
    let stampBounds: CGRect?
    let designBounds: CGRect?
    let measurement: StampCenteringAnalyzer.Measurement?
    let annotationOptions: StampCenteringAnalyzer.AnnotationOptions
    let editing: CenteringBoundary?
    @Binding var zoom: CGFloat
    let moveCorner: (CenteringCorner, CGPoint) -> Void

    @GestureState private var magnification: CGFloat = 1
    @State private var activeDragCorner: CenteringCorner?
    @Namespace private var canvasSpace

    var body: some View {
        GeometryReader { proxy in
            let effectiveZoom = min(6, max(1, zoom * magnification))
            let horizontalScale = max(1, proxy.size.width - 64) / imageSize.width
            let verticalScale = max(1, proxy.size.height - 64) / imageSize.height
            let scale = min(horizontalScale, verticalScale) * effectiveZoom
            ZStack(alignment: .topLeading) {
                ScrollView([.horizontal, .vertical]) {
                    imageOverlay(scale: scale)
                        .padding(32)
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

                // Floating 2.5× finger magnifier loupe positioned opposite the dragged corner
                if let editing,
                   let activeDragCorner,
                   let bounds = editing == .stamp ? stampBounds : designBounds {
                    let focusPoint = activeDragCorner.point(in: bounds)
                    let isRightSideLoupe = activeDragCorner == .topLeft || activeDragCorner == .bottomLeft
                    let loupeDiameter: CGFloat = 114
                    let loupeX: CGFloat = isRightSideLoupe
                        ? proxy.size.width - loupeDiameter / 2 - 14
                        : loupeDiameter / 2 + 14
                    let loupeY: CGFloat = loupeDiameter / 2 + 14

                    CenteringMagnifierLoupe(
                        image: image,
                        imageSize: imageSize,
                        focusPoint: focusPoint,
                        boundary: editing,
                        corner: activeDragCorner,
                        zoomScale: max(scale * 2.5, 2.2),
                        diameter: loupeDiameter
                    )
                    .position(x: loupeX, y: loupeY)
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
                    .allowsHitTesting(false)
                }
            }
        }
        .background(Color.stampInk)
        .onChange(of: editing) { _, newValue in
            if newValue == nil {
                activeDragCorner = nil
            }
        }
    }

    private func imageOverlay(scale: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            Image(uiImage: image)
                .resizable()
                .frame(width: imageSize.width * scale, height: imageSize.height * scale)
                .accessibilityLabel("Stamp front")

            if annotationOptions.showAlignmentGrid, let stampBounds {
                alignmentGridOverlay(stampBounds: stampBounds, scale: scale)
            }

            if annotationOptions.showBoundaries || editing != nil {
                if let stampBounds {
                    overlay(.stamp, at: stampBounds, scale: scale)
                }
                if let designBounds {
                    overlay(.design, at: designBounds, scale: scale)
                }
            }

            if annotationOptions.showCenterCrosshairs, let stampBounds, let designBounds {
                crosshair(at: CGPoint(x: stampBounds.midX * scale, y: stampBounds.midY * scale), color: .cyan)
                crosshair(at: CGPoint(x: designBounds.midX * scale, y: designBounds.midY * scale), color: .yellow)
            }

            if annotationOptions.showMarginCallouts,
               let stampBounds,
               let designBounds,
               let measurement {
                marginCalloutsOverlay(stampBounds: stampBounds, designBounds: designBounds, measurement: measurement, scale: scale)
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
                        onMove: { moveCorner(corner, $0) },
                        onDragStateChange: { isDragging in
                            if isDragging {
                                activeDragCorner = corner
                            } else if activeDragCorner == corner {
                                activeDragCorner = nil
                            }
                        }
                    )
                    .position(x: point.x * scale, y: point.y * scale)
                }
            }
        }
        .frame(width: imageSize.width * scale, height: imageSize.height * scale, alignment: .topLeading)
        .coordinateSpace(name: canvasSpace)
    }

    private func alignmentGridOverlay(stampBounds: CGRect, scale: CGFloat) -> some View {
        let rect = stampBounds.applying(CGAffineTransform(scaleX: scale, y: scale))
        return Path { path in
            let divisions = 8
            for i in 1..<divisions {
                let x = rect.minX + rect.width * CGFloat(i) / CGFloat(divisions)
                path.move(to: CGPoint(x: x, y: rect.minY))
                path.addLine(to: CGPoint(x: x, y: rect.maxY))
                let y = rect.minY + rect.height * CGFloat(i) / CGFloat(divisions)
                path.move(to: CGPoint(x: rect.minX, y: y))
                path.addLine(to: CGPoint(x: rect.maxX, y: y))
            }
        }
        .stroke(Color.white.opacity(0.24), lineWidth: 0.8)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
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

    private func crosshair(at point: CGPoint, color: Color) -> some View {
        Path { path in
            let r: CGFloat = 7
            path.move(to: CGPoint(x: point.x - r, y: point.y))
            path.addLine(to: CGPoint(x: point.x + r, y: point.y))
            path.move(to: CGPoint(x: point.x, y: point.y - r))
            path.addLine(to: CGPoint(x: point.x, y: point.y + r))
        }
        .stroke(.black.opacity(0.8), lineWidth: 3)
        .overlay {
            Path { path in
                let r: CGFloat = 7
                path.move(to: CGPoint(x: point.x - r, y: point.y))
                path.addLine(to: CGPoint(x: point.x + r, y: point.y))
                path.move(to: CGPoint(x: point.x, y: point.y - r))
                path.addLine(to: CGPoint(x: point.x, y: point.y + r))
            }
            .stroke(color, lineWidth: 1.5)
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private func marginCalloutsOverlay(
        stampBounds: CGRect,
        designBounds: CGRect,
        measurement: StampCenteringAnalyzer.Measurement,
        scale: CGFloat
    ) -> some View {
        let s = stampBounds.applying(CGAffineTransform(scaleX: scale, y: scale))
        let d = designBounds.applying(CGAffineTransform(scaleX: scale, y: scale))
        let lineColor = Color(red: 0.28, green: 0.90, blue: 0.78)

        let topText = measurement.topMM.map { String(format: "T %d%% · %.1fmm", measurement.topPercent, $0) } ?? "T \(measurement.topPercent)%"
        let bottomText = measurement.bottomMM.map { String(format: "B %d%% · %.1fmm", measurement.bottomPercent, $0) } ?? "B \(measurement.bottomPercent)%"
        let leftText = measurement.leftMM.map { String(format: "L %d%% · %.1fmm", measurement.leftPercent, $0) } ?? "L \(measurement.leftPercent)%"
        let rightText = measurement.rightMM.map { String(format: "R %d%% · %.1fmm", measurement.rightPercent, $0) } ?? "R \(measurement.rightPercent)%"

        return ZStack(alignment: .topLeading) {
            Path { path in
                path.move(to: CGPoint(x: s.minX, y: d.midY))
                path.addLine(to: CGPoint(x: d.minX, y: d.midY))
                path.move(to: CGPoint(x: d.maxX, y: d.midY))
                path.addLine(to: CGPoint(x: s.maxX, y: d.midY))
                path.move(to: CGPoint(x: d.midX, y: s.minY))
                path.addLine(to: CGPoint(x: d.midX, y: d.minY))
                path.move(to: CGPoint(x: d.midX, y: d.maxY))
                path.addLine(to: CGPoint(x: d.midX, y: s.maxY))
            }
            .stroke(.black.opacity(0.75), lineWidth: 3)
            .overlay {
                Path { path in
                    path.move(to: CGPoint(x: s.minX, y: d.midY))
                    path.addLine(to: CGPoint(x: d.minX, y: d.midY))
                    path.move(to: CGPoint(x: d.maxX, y: d.midY))
                    path.addLine(to: CGPoint(x: s.maxX, y: d.midY))
                    path.move(to: CGPoint(x: d.midX, y: s.minY))
                    path.addLine(to: CGPoint(x: d.midX, y: d.minY))
                    path.move(to: CGPoint(x: d.midX, y: d.maxY))
                    path.addLine(to: CGPoint(x: d.midX, y: s.maxY))
                }
                .stroke(lineColor, lineWidth: 1.6)
            }

            marginPill(topText)
                .position(x: d.midX, y: max(12, s.minY - 14))
            marginPill(bottomText)
                .position(x: d.midX, y: min(imageSize.height * scale - 12, s.maxY + 14))
            marginPill(leftText)
                .position(x: max(26, s.minX - 20), y: d.midY)
            marginPill(rightText)
                .position(x: min(imageSize.width * scale - 26, s.maxX + 20), y: d.midY)
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private func marginPill(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .bold).monospacedDigit())
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color.black.opacity(0.78), in: Capsule())
            .overlay {
                Capsule().stroke(Color(red: 0.28, green: 0.90, blue: 0.78).opacity(0.85), lineWidth: 1)
            }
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

private struct CenteringMagnifierLoupe: View {
    let image: UIImage
    let imageSize: CGSize
    let focusPoint: CGPoint
    let boundary: CenteringBoundary
    let corner: CenteringCorner
    let zoomScale: CGFloat
    let diameter: CGFloat

    var body: some View {
        let radius = diameter / 2
        ZStack(alignment: .topLeading) {
            Color.stampInk

            Image(uiImage: image)
                .resizable()
                .frame(width: imageSize.width * zoomScale, height: imageSize.height * zoomScale)
                .offset(
                    x: radius - focusPoint.x * zoomScale,
                    y: radius - focusPoint.y * zoomScale
                )

            // Boundary corner guide lines radiating from center vertex
            Path { path in
                let goesRight = corner == .topLeft || corner == .bottomLeft
                let goesDown = corner == .topLeft || corner == .topRight
                path.move(to: CGPoint(x: radius, y: radius))
                path.addLine(to: CGPoint(x: goesRight ? diameter : 0, y: radius))
                path.move(to: CGPoint(x: radius, y: radius))
                path.addLine(to: CGPoint(x: radius, y: goesDown ? diameter : 0))
            }
            .stroke(Color.black.opacity(0.75), lineWidth: 3.5)

            Path { path in
                let goesRight = corner == .topLeft || corner == .bottomLeft
                let goesDown = corner == .topLeft || corner == .topRight
                path.move(to: CGPoint(x: radius, y: radius))
                path.addLine(to: CGPoint(x: goesRight ? diameter : 0, y: radius))
                path.move(to: CGPoint(x: radius, y: radius))
                path.addLine(to: CGPoint(x: radius, y: goesDown ? diameter : 0))
            }
            .stroke(boundary.color, style: boundary.stroke)

            // Precision center reticle
            Path { path in
                let r: CGFloat = 8
                path.move(to: CGPoint(x: radius - r, y: radius))
                path.addLine(to: CGPoint(x: radius + r, y: radius))
                path.move(to: CGPoint(x: radius, y: radius - r))
                path.addLine(to: CGPoint(x: radius, y: radius + r))
            }
            .stroke(Color.black.opacity(0.85), lineWidth: 2.6)

            Path { path in
                let r: CGFloat = 8
                path.move(to: CGPoint(x: radius - r, y: radius))
                path.addLine(to: CGPoint(x: radius + r, y: radius))
                path.move(to: CGPoint(x: radius, y: radius - r))
                path.addLine(to: CGPoint(x: radius, y: radius + r))
            }
            .stroke(Color.white, lineWidth: 1.2)
        }
        .frame(width: diameter, height: diameter, alignment: .topLeading)
        .clipShape(Circle())
        .overlay {
            Circle().stroke(Color.black.opacity(0.75), lineWidth: 4.5)
        }
        .overlay {
            Circle().stroke(boundary.color, lineWidth: 2.2)
        }
        .overlay(alignment: .bottom) {
            Text("2.5×")
                .font(.system(size: 9, weight: .bold).monospacedDigit())
                .foregroundStyle(.white)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.black.opacity(0.8), in: Capsule())
                .offset(y: -5)
        }
        .shadow(color: .black.opacity(0.55), radius: 10, y: 4)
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
    let onDragStateChange: (Bool) -> Void

    @State private var dragStart: CGPoint?

    var body: some View {
        Circle()
            .fill(boundary.color)
            .frame(width: 16, height: 16)
            .overlay { Circle().stroke(.black, lineWidth: 2) }
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
            .highPriorityGesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named(coordinateSpace))
                    .onChanged { value in
                        let start = dragStart ?? point
                        dragStart = start
                        onDragStateChange(true)
                        onMove(CGPoint(
                            x: start.x + value.translation.width / scale,
                            y: start.y + value.translation.height / scale
                        ))
                    }
                    .onEnded { _ in
                        dragStart = nil
                        onDragStateChange(false)
                    }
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
        case .stamp: "Drag any corner or use ±1 px buttons so the outline meets the four outer edges of the stamp."
        case .design: "Drag any corner or use ±1 px buttons to match the edges of the printed design."
        }
    }
}

private enum CenteringCorner: CaseIterable, Identifiable {
    case topLeft, topRight, bottomLeft, bottomRight

    var id: Self { self }
    var title: LocalizedStringKey {
        switch self {
        case .topLeft: "Top Left Corner"
        case .topRight: "Top Right Corner"
        case .bottomLeft: "Bottom Left Corner"
        case .bottomRight: "Bottom Right Corner"
        }
    }

    func point(in rect: CGRect) -> CGPoint {
        switch self {
        case .topLeft: CGPoint(x: rect.minX, y: rect.minY)
        case .topRight: CGPoint(x: rect.maxX, y: rect.minY)
        case .bottomLeft: CGPoint(x: rect.minX, y: rect.maxY)
        case .bottomRight: CGPoint(x: rect.maxX, y: rect.maxY)
        }
    }

    func moving(in rect: CGRect, to point: CGPoint, limitedTo limits: CGRect) -> CGRect {
        let minWidth = min(4, limits.width / 2)
        let minHeight = min(4, limits.height / 2)
        switch self {
        case .topLeft:
            let x = max(limits.minX, min(rect.maxX - minWidth, point.x))
            let y = max(limits.minY, min(rect.maxY - minHeight, point.y))
            return CGRect(x: x, y: y, width: rect.maxX - x, height: rect.maxY - y)
        case .topRight:
            let x = min(limits.maxX, max(rect.minX + minWidth, point.x))
            let y = max(limits.minY, min(rect.maxY - minHeight, point.y))
            return CGRect(x: rect.minX, y: y, width: x - rect.minX, height: rect.maxY - y)
        case .bottomLeft:
            let x = max(limits.minX, min(rect.maxX - minWidth, point.x))
            let y = min(limits.maxY, max(rect.minY + minHeight, point.y))
            return CGRect(x: x, y: rect.minY, width: rect.maxX - x, height: y - rect.minY)
        case .bottomRight:
            let x = min(limits.maxX, max(rect.minX + minWidth, point.x))
            let y = min(limits.maxY, max(rect.minY + minHeight, point.y))
            return CGRect(x: rect.minX, y: rect.minY, width: x - rect.minX, height: y - rect.minY)
        }
    }
}
