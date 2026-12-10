import PhotosUI
import SwiftUI
import UIKit

struct PerforationGaugeSheet: View {
    @Environment(\.dismiss) private var dismiss
    var onSavePerforation: ((String) -> Void)?

    var body: some View {
        NavigationStack {
            PerforationGaugeView(onSavePerforation: { value in
                onSavePerforation?(value)
                dismiss()
            })
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

struct PerforationGaugeView: View {
    enum Mode: Hashable {
        case onScreen
        case camera
    }

    var onSavePerforation: ((String) -> Void)?

    @State private var mode: Mode = .onScreen

    var body: some View {
        VStack(spacing: 0) {
            Picker("Gauge Mode", selection: $mode) {
                Label("On-Screen", systemImage: "ruler")
                    .tag(Mode.onScreen)
                Label("Camera", systemImage: "camera")
                    .tag(Mode.camera)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color(.systemGroupedBackground))

            Divider()

            switch mode {
            case .onScreen:
                OnScreenPerforationGaugeView(onSavePerforation: onSavePerforation)
            case .camera:
                CameraPerforationGaugeView(onSavePerforation: onSavePerforation)
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Perforation Gauge")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Mode 1: On-Screen PPI-Calibrated Physical Gauge

private struct OnScreenPerforationGaugeView: View {
    enum VisualStyle: Hashable {
        case matcher
        case instanta
    }

    let onSavePerforation: ((String) -> Void)?

    @State private var style: VisualStyle = .matcher
    @State private var currentGauge: Double = 11.5
    @State private var horizontalGauge: Double?
    @State private var verticalGauge: Double?
    @State private var usesLightSurface = false

    private let presets: [Double] = [10, 11, 11.5, 12, 12.5, 13, 14]

    private var pointsPerMM: CGFloat {
        DisplayScaleCalibration.pointsPerMillimeter
    }

    private var formattedCombinedResult: String {
        switch (horizontalGauge, verticalGauge) {
        case let (h?, v?):
            if abs(h - v) < 0.01 {
                return StampPerforationAnalyzer.Measurement.formatQuarterValue(h)
            }
            return "\(StampPerforationAnalyzer.Measurement.formatQuarterValue(h)) × \(StampPerforationAnalyzer.Measurement.formatQuarterValue(v))"
        case let (h?, nil):
            return StampPerforationAnalyzer.Measurement.formatQuarterValue(h)
        case let (nil, v?):
            return StampPerforationAnalyzer.Measurement.formatQuarterValue(v)
        case (nil, nil):
            return StampPerforationAnalyzer.Measurement.formatQuarterValue(currentGauge)
        }
    }

    private var canonicalSaveString: String {
        switch (horizontalGauge, verticalGauge) {
        case let (h?, v?):
            if abs(h - v) < 0.01 {
                return StampPerforationAnalyzer.Measurement.formatQuarterValue(h)
            }
            return "\(StampPerforationAnalyzer.Measurement.formatQuarterValue(h)) x \(StampPerforationAnalyzer.Measurement.formatQuarterValue(v))"
        case let (h?, nil):
            return StampPerforationAnalyzer.Measurement.formatQuarterValue(h)
        case let (nil, v?):
            return StampPerforationAnalyzer.Measurement.formatQuarterValue(v)
        case (nil, nil):
            return StampPerforationAnalyzer.Measurement.formatQuarterValue(currentGauge)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 10) {
                    Picker("Style", selection: $style) {
                        Text("Tooth Matcher").tag(VisualStyle.matcher)
                        Text("Instanta Lines").tag(VisualStyle.instanta)
                    }
                    .pickerStyle(.segmented)

                    Button {
                        usesLightSurface.toggle()
                    } label: {
                        Image(systemName: usesLightSurface ? "moon.fill" : "sun.max.fill")
                            .font(.body.weight(.semibold))
                            .frame(width: 36, height: 32)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel(usesLightSurface ? "Use Dark Surface" : "Use Light Surface")
                }

                Text(style == .matcher
                     ? "Place a loose stamp gently on the screen along the guide line, then adjust until every dot centers inside a perforation hole."
                     : "Place a loose stamp gently on the screen and slide it up or down until the slanted lines align with every perforation hole.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                if style == .matcher {
                    matcherSurface
                    matcherControls
                } else {
                    instantaSurface
                }

                captureAndSaveCard
            }
            .frame(maxWidth: 760)
            .padding(16)
            .frame(maxWidth: .infinity)
        }
    }

    private var surfaceBackground: Color {
        usesLightSurface ? Color(red: 0.96, green: 0.95, blue: 0.91) : Color(red: 0.08, green: 0.09, blue: 0.11)
    }

    private var surfaceInk: Color {
        usesLightSurface ? Color(red: 0.10, green: 0.12, blue: 0.16) : .white
    }

    private var accentToothColor: Color {
        usesLightSurface ? Color.stampBlue : Color(red: 0.25, green: 0.88, blue: 0.78)
    }

    private var matcherSurface: some View {
        VStack(spacing: 0) {
            Canvas { context, size in
                let ppmm = pointsPerMM
                let pitchPts = (20.0 / CGFloat(currentGauge)) * ppmm
                let guideY = size.height * 0.56

                // Subtle 10mm background reference ticks above the stamp resting zone
                let centerX = size.width / 2
                let halfSpanMM = Double(size.width / (2 * ppmm))
                let toothRadius = min(max(pitchPts * 0.27, 2.2), 6.0)

                // Horizontal guide line where the stamp edge sits
                var guidePath = Path()
                guidePath.move(to: CGPoint(x: 16, y: guideY))
                guidePath.addLine(to: CGPoint(x: size.width - 16, y: guideY))
                context.stroke(guidePath, with: .color(surfaceInk.opacity(0.35)), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))

                // Render calibrated perforation hole dots centered symmetrically on the screen
                let maxIndex = Int(ceil((size.width - 32) / (2 * pitchPts)))
                for i in (-maxIndex)...maxIndex {
                    let x = centerX + CGFloat(i) * pitchPts
                    guard x >= 18 && x <= size.width - 18 else { continue }

                    // Hole circle
                    let circle = Path(ellipseIn: CGRect(
                        x: x - toothRadius,
                        y: guideY - toothRadius,
                        width: toothRadius * 2,
                        height: toothRadius * 2
                    ))
                    context.fill(circle, with: .color(accentToothColor))

                    // Short vertical alignment tick extending below the dot
                    var tick = Path()
                    tick.move(to: CGPoint(x: x, y: guideY + toothRadius + 2))
                    tick.addLine(to: CGPoint(x: x, y: guideY + toothRadius + 16))
                    context.stroke(tick, with: .color(accentToothColor.opacity(0.75)), lineWidth: 1.2)
                }

                // Exact 20 mm calibration bracket beneath the teeth
                let twentyMM = 20.0 * ppmm
                if twentyMM < size.width - 40 {
                    let bracketY = guideY + toothRadius + 30
                    let bx0 = centerX - twentyMM / 2
                    let bx1 = centerX + twentyMM / 2
                    var bracket = Path()
                    bracket.move(to: CGPoint(x: bx0, y: bracketY - 5))
                    bracket.addLine(to: CGPoint(x: bx0, y: bracketY))
                    bracket.addLine(to: CGPoint(x: bx1, y: bracketY))
                    bracket.addLine(to: CGPoint(x: bx1, y: bracketY - 5))
                    context.stroke(bracket, with: .color(surfaceInk.opacity(0.55)), lineWidth: 1.2)

                    let label = Text("20 mm")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(surfaceInk.opacity(0.65))
                    context.draw(label, at: CGPoint(x: centerX, y: bracketY + 12))
                }

                // Subtle label in the stamp placement area above the guide line
                let spanText = Text("Rest stamp edge here")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(surfaceInk.opacity(0.45))
                context.draw(spanText, at: CGPoint(x: centerX, y: 24))
                _ = halfSpanMM
            }
            .frame(height: 215)
            .background(surfaceBackground)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Color.primary.opacity(0.14), lineWidth: 1)
            }
            .overlay(alignment: .topTrailing) {
                Text("Perf \(StampPerforationAnalyzer.Measurement.formatQuarterValue(currentGauge))")
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(accentToothColor)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(surfaceBackground.opacity(0.85), in: Capsule())
                    .padding(10)
            }
        }
    }

    private var matcherControls: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                Button {
                    nudgeGauge(by: -0.25)
                } label: {
                    Image(systemName: "minus")
                        .font(.headline.weight(.bold))
                        .frame(width: 40, height: 36)
                }
                .buttonStyle(.bordered)
                .disabled(currentGauge <= 7.0)
                .accessibilityLabel("Decrease gauge by 0.25")

                Slider(value: $currentGauge, in: 7.0...17.5, step: 0.25)
                    .tint(.stampTeal)
                    .onChange(of: currentGauge) { _, _ in
                        UISelectionFeedbackGenerator().selectionChanged()
                    }

                Button {
                    nudgeGauge(by: 0.25)
                } label: {
                    Image(systemName: "plus")
                        .font(.headline.weight(.bold))
                        .frame(width: 40, height: 36)
                }
                .buttonStyle(.bordered)
                .disabled(currentGauge >= 17.5)
                .accessibilityLabel("Increase gauge by 0.25")
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(presets, id: \.self) { preset in
                        let isSelected = abs(currentGauge - preset) < 0.01
                        Button {
                            currentGauge = preset
                            UISelectionFeedbackGenerator().selectionChanged()
                        } label: {
                            Text(StampPerforationAnalyzer.Measurement.formatQuarterValue(preset))
                                .font(.subheadline.weight(.semibold).monospacedDigit())
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(
                                    isSelected ? Color.stampTeal : Color(.tertiarySystemGroupedBackground),
                                    in: Capsule()
                                )
                                .foregroundStyle(isSelected ? .white : .primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var instantaSurface: some View {
        let minGauge = 8.0
        let maxGauge = 16.0
        return VStack(spacing: 10) {
            Canvas { context, size in
                let ppmm = pointsPerMM
                let leftMargin: CGFloat = 44
                let rightMargin: CGFloat = 18
                let topMargin: CGFloat = 22
                let bottomMargin: CGFloat = 22
                let usableHeight = size.height - topMargin - bottomMargin
                let usableWidth = size.width - leftMargin - rightMargin

                func yForGauge(_ g: Double) -> CGFloat {
                    let frac = (g - minGauge) / (maxGauge - minGauge)
                    return topMargin + CGFloat(frac) * usableHeight
                }

                // Horizontal scale lines for integer gauges 8...16
                for gInt in Int(minGauge)...Int(maxGauge) {
                    let y = yForGauge(Double(gInt))
                    var hLine = Path()
                    hLine.move(to: CGPoint(x: leftMargin, y: y))
                    hLine.addLine(to: CGPoint(x: size.width - rightMargin, y: y))
                    context.stroke(hLine, with: .color(surfaceInk.opacity(0.22)), lineWidth: 0.8)

                    let label = Text("\(gInt)")
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(surfaceInk.opacity(0.85))
                    context.draw(label, at: CGPoint(x: 20, y: y))
                }

                // Converging perforation tooth lines: x_k(g) = leftMargin + k * (20 / g) * ppmm
                let maxTeeth = Int(ceil(Double(usableWidth) / (Double(20.0 / maxGauge) * Double(ppmm)))) + 1
                for k in 0...maxTeeth {
                    var line = Path()
                    var started = false
                    for step in 0...40 {
                        let g = minGauge + (maxGauge - minGauge) * (Double(step) / 40.0)
                        let x = leftMargin + CGFloat(k) * (20.0 / CGFloat(g)) * ppmm
                        let y = yForGauge(g)
                        if x <= size.width - rightMargin {
                            if !started {
                                line.move(to: CGPoint(x: x, y: y))
                                started = true
                            } else {
                                line.addLine(to: CGPoint(x: x, y: y))
                            }
                        }
                    }
                    if started {
                        context.stroke(line, with: .color(accentToothColor.opacity(k == 0 ? 0.95 : 0.78)), lineWidth: k == 0 ? 1.6 : 1.0)
                    }
                }

                // Highlight active gauge hairline
                let clamped = min(max(currentGauge, minGauge), maxGauge)
                let activeY = yForGauge(clamped)
                var activeLine = Path()
                activeLine.move(to: CGPoint(x: leftMargin - 6, y: activeY))
                activeLine.addLine(to: CGPoint(x: size.width - rightMargin, y: activeY))
                context.stroke(activeLine, with: .color(.orange), lineWidth: 1.8)
            }
            .frame(height: 310)
            .background(surfaceBackground)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Color.primary.opacity(0.14), lineWidth: 1)
            }

            HStack(spacing: 10) {
                Text("Readout")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Slider(value: $currentGauge, in: minGauge...maxGauge, step: 0.25)
                    .tint(.orange)
                Text(StampPerforationAnalyzer.Measurement.formatQuarterValue(min(max(currentGauge, minGauge), maxGauge)))
                    .font(.headline.monospacedDigit())
                    .frame(width: 48, alignment: .trailing)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    private var captureAndSaveCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Measured Perforation")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textCase(.uppercase)
                    Text("Perf \(formattedCombinedResult)")
                        .font(.title2.bold().monospacedDigit())
                }
                Spacer()
                if horizontalGauge != nil || verticalGauge != nil {
                    Button("Clear") {
                        horizontalGauge = nil
                        verticalGauge = nil
                    }
                    .font(.subheadline)
                }
            }

            HStack(spacing: 10) {
                Button {
                    horizontalGauge = currentGauge
                    UISelectionFeedbackGenerator().selectionChanged()
                } label: {
                    VStack(spacing: 2) {
                        Text("Set Horizontal")
                            .font(.subheadline.weight(.semibold))
                        Text(horizontalGauge.map { StampPerforationAnalyzer.Measurement.formatQuarterValue($0) } ?? "Top / Bottom")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                }
                .buttonStyle(.bordered)
                .tint(horizontalGauge != nil ? .stampTeal : .primary)

                Button {
                    verticalGauge = currentGauge
                    UISelectionFeedbackGenerator().selectionChanged()
                } label: {
                    VStack(spacing: 2) {
                        Text("Set Vertical")
                            .font(.subheadline.weight(.semibold))
                        Text(verticalGauge.map { StampPerforationAnalyzer.Measurement.formatQuarterValue($0) } ?? "Left / Right")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                }
                .buttonStyle(.bordered)
                .tint(verticalGauge != nil ? .stampTeal : .primary)
            }

            if let onSavePerforation {
                Button {
                    onSavePerforation(canonicalSaveString)
                } label: {
                    Label("Save to Stamp", systemImage: "checkmark.circle.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .tint(.stampTeal)
            }

            Text("Auto-calibrated to your display (\(Int(DisplayScaleCalibration.physicalPPI.rounded())) PPI).")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func nudgeGauge(by delta: Double) {
        let next = min(max(currentGauge + delta, 7.0), 17.5)
        currentGauge = StampPerforationAnalyzer.Measurement.roundToQuarter(next)
        UISelectionFeedbackGenerator().selectionChanged()
    }
}

// MARK: - Mode 2: Camera Auto-Reference Gauge

private struct CameraPerforationGaugeView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @AppStorage("saveCameraCapturesToPhotoLibrary") private var saveCameraCapturesToPhotoLibrary = false
    @AppStorage("perforationReferenceObject") private var storedReferenceRaw = PerforationReferenceObject.defaultForCurrentLocale.rawValue

    let onSavePerforation: ((String) -> Void)?

    @State private var request: AnalysisRequest?
    @State private var photoItem: PhotosPickerItem?
    @State private var cameraImage: UIImage?
    @State private var showsCamera = false
    @State private var analysis: StampPerforationAnalyzer.Analysis?
    @State private var referenceBounds: CGRect?
    @State private var stampBounds: CGRect?
    @State private var edit: BoundaryEdit?
    @State private var zoom: CGFloat = 1
    @State private var problem: LocalizedStringKey?

    private var selectedReference: PerforationReferenceObject {
        PerforationReferenceObject(rawValue: storedReferenceRaw) ?? .defaultForCurrentLocale
    }

    private var currentMeasurement: StampPerforationAnalyzer.Measurement? {
        guard let analysis,
              let ref = displayedReferenceBounds,
              let stamp = displayedStampBounds else {
            return nil
        }
        return analysis.measure(referenceBounds: ref, stampBounds: stamp, reference: selectedReference)
    }

    private var displayedReferenceBounds: CGRect? {
        edit?.target == .reference ? edit?.bounds : referenceBounds
    }

    private var displayedStampBounds: CGRect? {
        edit?.target == .stamp ? edit?.bounds : stampBounds
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if analysis == nil {
                    Text("Place a coin or credit card flat beside the stamp, then shoot straight from above on a contrasting background.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                referencePickerCard
                captureButtons

                if request != nil {
                    ProgressView("Analyzing perforations…")
                        .frame(maxWidth: .infinity, minHeight: 150)
                } else if let analysis {
                    cameraAnalysisCanvas(analysis)
                    resultsCard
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
        .fullScreenCover(isPresented: $showsCamera) {
            ImagePicker(
                source: .camera,
                image: $cameraImage,
                saveCameraCapturesToPhotoLibrary: saveCameraCapturesToPhotoLibrary,
                captureMode: .perforation
            )
            .ignoresSafeArea()
        }
        .onChange(of: cameraImage) { _, image in
            guard let image else { return }
            startAnalysis(.image(image))
            cameraImage = nil
        }
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            startAnalysis(.photo(item))
            photoItem = nil
        }
        .task(id: request?.id) {
            guard let request else { return }
            await run(request)
        }
    }

    private var referencePickerCard: some View {
        HStack {
            Label("Reference", systemImage: selectedReference.isCircular ? "dollarsign.circle" : "creditcard")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)

            Spacer()

            Menu {
                ForEach(PerforationReferenceObject.allCases) { item in
                    Button {
                        storedReferenceRaw = item.rawValue
                    } label: {
                        if item == selectedReference {
                            Label(item.displayName, systemImage: "checkmark")
                        } else {
                            Text(item.displayName)
                        }
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Text(selectedReference.displayName)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption.weight(.semibold))
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var captureButtons: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { buttonItems }
            VStack(alignment: .leading, spacing: 8) { buttonItems }
        }
        .buttonStyle(.bordered)
    }

    @ViewBuilder
    private var buttonItems: some View {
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
            startAnalysis(.sample(selectedReference))
        } label: {
            Label("Try Sample", systemImage: "photo")
        }
    }

    private func cameraAnalysisCanvas(_ analysis: StampPerforationAnalyzer.Analysis) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            PerforationImageCanvas(
                image: analysis.image,
                imageSize: analysis.imageSize,
                referenceBounds: displayedReferenceBounds,
                referenceIsCircular: selectedReference.isCircular,
                stampBounds: displayedStampBounds,
                measurement: currentMeasurement,
                editing: edit?.target,
                zoom: $zoom,
                moveCorner: { corner, point in
                    move(corner, to: point, in: analysis)
                }
            )
            .frame(height: horizontalSizeClass == .regular ? 440 : 310)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            HStack(spacing: 12) {
                HStack(spacing: 10) {
                    Label {
                        Text(selectedReference.shortName)
                    } icon: {
                        Circle().stroke(Color.cyan, lineWidth: 2).frame(width: 10, height: 10)
                    }
                    Label {
                        Text("Stamp")
                    } icon: {
                        RoundedRectangle(cornerRadius: 2).stroke(Color.yellow, lineWidth: 2).frame(width: 10, height: 10)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)

                Spacer()

                HStack(spacing: 4) {
                    Button {
                        zoom = max(1, zoom / 1.5)
                    } label: {
                        Image(systemName: "minus.magnifyingglass")
                            .frame(width: 36, height: 36)
                    }
                    .disabled(zoom <= 1)
                    .accessibilityLabel("Zoom Out")

                    Text(Double(zoom).formatted(.number.precision(.fractionLength(0...1))) + "×")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)

                    Button {
                        zoom = min(6, zoom * 1.5)
                    } label: {
                        Image(systemName: "plus.magnifyingglass")
                            .frame(width: 36, height: 36)
                    }
                    .disabled(zoom >= 6)
                    .accessibilityLabel("Zoom In")
                }
                .buttonStyle(.borderless)
            }

            if let edit {
                Text(edit.target == .reference
                     ? "Drag the handles to frame the reference coin or card tightly."
                     : "Drag the handles to frame all four outer edges of the stamp.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                HStack {
                    Button("Cancel", role: .cancel) { self.edit = nil }
                        .buttonStyle(.bordered)
                    Button("Done Adjusting") {
                        commitEdit(edit)
                    }
                    .buttonStyle(.borderedProminent)
                }
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { adjustButtons(analysis) }
                    VStack(alignment: .leading, spacing: 8) { adjustButtons(analysis) }
                }
                .buttonStyle(.bordered)
            }
        }
    }

    @ViewBuilder
    private func adjustButtons(_ analysis: StampPerforationAnalyzer.Analysis) -> some View {
        Button("Adjust Reference") {
            beginEdit(.reference, in: analysis)
        }
        Button("Adjust Stamp") {
            beginEdit(.stamp, in: analysis)
        }
        if analysis.referenceBounds != nil && analysis.stampBounds != nil,
           referenceBounds != analysis.referenceBounds || stampBounds != analysis.stampBounds {
            Button("Restore Automatic") {
                referenceBounds = analysis.referenceBounds
                stampBounds = analysis.stampBounds
            }
        }
    }

    @ViewBuilder
    private var resultsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Perforation Measurement")
                .font(.headline)

            if let measurement = currentMeasurement {
                HStack(alignment: .firstTextBaseline) {
                    Text(measurement.isImperforate ? measurement.formattedGauge : "Perf \(measurement.formattedGauge)")
                        .font(.title2.bold().monospacedDigit())
                    Spacer()
                    if !measurement.isImperforate, measurement.canonicalPerforationString != nil {
                        confidenceBadge(for: measurement.averageConfidence)
                    }
                }

                Divider()

                if let h = measurement.horizontal {
                    LabeledContent("Horizontal (Top / Bottom)") {
                        Text(String(format: "%.2f (Perf %@)", h.gauge, StampPerforationAnalyzer.Measurement.formatQuarterValue(h.gauge)))
                            .monospacedDigit()
                    }
                }
                if let v = measurement.vertical {
                    LabeledContent("Vertical (Left / Right)") {
                        Text(String(format: "%.2f (Perf %@)", v.gauge, StampPerforationAnalyzer.Measurement.formatQuarterValue(v.gauge)))
                            .monospacedDigit()
                    }
                }

                LabeledContent("Scale") {
                    Text(String(format: "%.1f px/mm", measurement.pixelsPerMM))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }

                if let onSavePerforation, let saveValue = measurement.canonicalPerforationString {
                    Button {
                        onSavePerforation(saveValue)
                    } label: {
                        Label("Save to Stamp", systemImage: "checkmark.circle.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.stampTeal)
                    .padding(.top, 4)
                }
            } else {
                Text("Could not detect both the reference object and stamp automatically. Tap Adjust Reference and Adjust Stamp above to frame them.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func confidenceBadge(for confidence: Double) -> some View {
        let label: LocalizedStringKey
        let color: Color
        if confidence >= 0.60 {
            label = "High Confidence"
            color = .green
        } else if confidence >= 0.35 {
            label = "Medium Confidence"
            color = .orange
        } else {
            label = "Low Confidence"
            color = .red
        }
        return Text(label)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(color.opacity(0.18), in: Capsule())
            .foregroundStyle(color)
    }

    private func beginEdit(_ target: EditTarget, in analysis: StampPerforationAnalyzer.Analysis) {
        let imageRect = CGRect(origin: .zero, size: analysis.imageSize)
        let existing = target == .reference ? referenceBounds : stampBounds
        let fallback: CGRect
        if target == .reference {
            fallback = CGRect(
                x: imageRect.width * 0.08,
                y: imageRect.height * 0.25,
                width: imageRect.width * 0.32,
                height: imageRect.width * 0.32
            ).intersection(imageRect)
        } else {
            fallback = CGRect(
                x: imageRect.width * 0.48,
                y: imageRect.height * 0.18,
                width: imageRect.width * 0.42,
                height: imageRect.height * 0.60
            ).intersection(imageRect)
        }
        edit = BoundaryEdit(target: target, bounds: existing ?? fallback)
    }

    private func move(_ corner: HandleCorner, to point: CGPoint, in analysis: StampPerforationAnalyzer.Analysis) {
        guard var edit else { return }
        let limits = CGRect(origin: .zero, size: analysis.imageSize)
        edit.bounds = corner.moving(in: edit.bounds, to: point, limitedTo: limits)
        self.edit = edit
    }

    private func commitEdit(_ edit: BoundaryEdit) {
        switch edit.target {
        case .reference: referenceBounds = edit.bounds
        case .stamp: stampBounds = edit.bounds
        }
        self.edit = nil
    }

    private func startAnalysis(_ source: AnalysisSource) {
        request = AnalysisRequest(source: source, reference: selectedReference)
        analysis = nil
        referenceBounds = nil
        stampBounds = nil
        edit = nil
        problem = nil
        zoom = 1
    }

    private func run(_ request: AnalysisRequest) async {
        do {
            try Task.checkCancellation()
            let task = Task.detached(priority: .userInitiated) {
                let image: UIImage
                switch request.source {
                case .image(let captured):
                    image = captured
                case .photo(let item):
                    guard let data = try await item.loadTransferable(type: Data.self),
                          let decoded = UIImage(data: data) else {
                        throw CocoaError(.fileReadCorruptFile)
                    }
                    image = decoded
                case .sample(let ref):
                    image = StampPerforationAnalyzer.sampleImage(reference: ref)
                }
                try Task.checkCancellation()
                return try StampPerforationAnalyzer.analyze(image, reference: request.reference)
            }
            let result = try await withTaskCancellationHandler {
                try await task.value
            } onCancel: {
                task.cancel()
            }
            guard !Task.isCancelled, self.request?.id == request.id else { return }
            analysis = result
            referenceBounds = result.referenceBounds
            stampBounds = result.stampBounds
            self.request = nil
        } catch {
            guard !Task.isCancelled, self.request?.id == request.id else { return }
            problem = "This photo could not be analyzed. Try another photo on a plain background."
            self.request = nil
        }
    }

    private enum EditTarget {
        case reference
        case stamp
    }

    private struct BoundaryEdit {
        let target: EditTarget
        var bounds: CGRect
    }

    private struct AnalysisRequest: Identifiable {
        let id = UUID()
        let source: AnalysisSource
        let reference: PerforationReferenceObject
    }

    private enum AnalysisSource: Sendable {
        case image(UIImage)
        case photo(PhotosPickerItem)
        case sample(PerforationReferenceObject)
    }

    private enum HandleCorner: CaseIterable, Identifiable {
        case topLeft, bottomRight
        var id: Self { self }

        func point(in rect: CGRect) -> CGPoint {
            switch self {
            case .topLeft: CGPoint(x: rect.minX, y: rect.minY)
            case .bottomRight: CGPoint(x: rect.maxX, y: rect.maxY)
            }
        }

        func moving(in rect: CGRect, to point: CGPoint, limitedTo limits: CGRect) -> CGRect {
            let minDim: CGFloat = 20
            switch self {
            case .topLeft:
                let x = max(limits.minX, min(rect.maxX - minDim, point.x))
                let y = max(limits.minY, min(rect.maxY - minDim, point.y))
                return CGRect(x: x, y: y, width: rect.maxX - x, height: rect.maxY - y)
            case .bottomRight:
                let x = min(limits.maxX, max(rect.minX + minDim, point.x))
                let y = min(limits.maxY, max(rect.minY + minDim, point.y))
                return CGRect(x: rect.minX, y: rect.minY, width: x - rect.minX, height: y - rect.minY)
            }
        }
    }

    private struct PerforationImageCanvas: View {
        let image: UIImage
        let imageSize: CGSize
        let referenceBounds: CGRect?
        let referenceIsCircular: Bool
        let stampBounds: CGRect?
        let measurement: StampPerforationAnalyzer.Measurement?
        let editing: EditTarget?
        @Binding var zoom: CGFloat
        let moveCorner: (HandleCorner, CGPoint) -> Void

        @GestureState private var magnification: CGFloat = 1
        @Namespace private var canvasSpace

        var body: some View {
            GeometryReader { proxy in
                let effectiveZoom = min(6, max(1, zoom * magnification))
                let hScale = max(1, proxy.size.width - 36) / imageSize.width
                let vScale = max(1, proxy.size.height - 36) / imageSize.height
                let scale = min(hScale, vScale) * effectiveZoom

                ScrollView([.horizontal, .vertical]) {
                    ZStack(alignment: .topLeading) {
                        Image(uiImage: image)
                            .resizable()
                            .frame(width: imageSize.width * scale, height: imageSize.height * scale)

                        if let referenceBounds {
                            let scaled = referenceBounds.applying(CGAffineTransform(scaleX: scale, y: scale))
                            let shapePath = referenceIsCircular ? Path(ellipseIn: scaled) : Path(scaled)
                            shapePath
                                .stroke(.black.opacity(0.75), lineWidth: 4)
                                .overlay { shapePath.stroke(Color.cyan, lineWidth: 2) }
                                .allowsHitTesting(false)
                        }

                        if let stampBounds {
                            let scaled = stampBounds.applying(CGAffineTransform(scaleX: scale, y: scale))
                            Path(scaled)
                                .stroke(.black.opacity(0.75), lineWidth: 4)
                                .overlay { Path(scaled).stroke(Color.yellow, style: StrokeStyle(lineWidth: 2, dash: [5, 3])) }
                                .allowsHitTesting(false)

                            // Overlay detected perforation tooth ticks along stamp edges
                            if let measurement {
                                toothOverlay(stampBounds: stampBounds, measurement: measurement, scale: scale)
                                    .allowsHitTesting(false)
                            }
                        }

                        if let editing, let bounds = editing == .reference ? referenceBounds : stampBounds {
                            ForEach(HandleCorner.allCases) { corner in
                                let pt = corner.point(in: bounds)
                                DragHandle(
                                    color: editing == .reference ? .cyan : .yellow,
                                    coordinateSpace: canvasSpace,
                                    point: pt,
                                    scale: scale,
                                    onMove: { moveCorner(corner, $0) }
                                )
                                .position(x: pt.x * scale, y: pt.y * scale)
                            }
                        }
                    }
                    .frame(width: imageSize.width * scale, height: imageSize.height * scale, alignment: .topLeading)
                    .coordinateSpace(name: canvasSpace)
                    .padding(18)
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

        private func toothOverlay(
            stampBounds: CGRect,
            measurement: StampPerforationAnalyzer.Measurement,
            scale: CGFloat
        ) -> some View {
            Canvas { context, _ in
                let dotR: CGFloat = 2.6
                if let h = measurement.horizontal {
                    for xOffset in h.toothPositions {
                        let x = (stampBounds.minX + xOffset) * scale
                        for y in [stampBounds.minY * scale, stampBounds.maxY * scale] {
                            let dot = Path(ellipseIn: CGRect(x: x - dotR, y: y - dotR, width: dotR * 2, height: dotR * 2))
                            context.fill(dot, with: .color(.green))
                        }
                    }
                }
                if let v = measurement.vertical {
                    for yOffset in v.toothPositions {
                        let y = (stampBounds.minY + yOffset) * scale
                        for x in [stampBounds.minX * scale, stampBounds.maxX * scale] {
                            let dot = Path(ellipseIn: CGRect(x: x - dotR, y: y - dotR, width: dotR * 2, height: dotR * 2))
                            context.fill(dot, with: .color(.green))
                        }
                    }
                }
            }
            .frame(width: imageSize.width * scale, height: imageSize.height * scale)
        }
    }

    private struct DragHandle: View {
        let color: Color
        let coordinateSpace: Namespace.ID
        let point: CGPoint
        let scale: CGFloat
        let onMove: (CGPoint) -> Void

        @State private var dragStart: CGPoint?

        var body: some View {
            Circle()
                .fill(color)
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
        }
    }
}
