import SwiftUI
import UIKit

struct WorldMapView: View {
    @Environment(\.dismiss) private var dismiss

    let records: [StampRecord]
    let showsDoneButton: Bool
    let onSelectCountry: (String) -> Void

    @State private var selection: WorldMapSelection?
    @State private var selectedTab: BreakdownTab = .countries
    @State private var showHistoricalPins = true
    @State private var isExporting = false
    @State private var exportedReport: WorldMapReport?
    @State private var exportError: String?

    init(
        records: [StampRecord],
        showsDoneButton: Bool = false,
        onSelectCountry: @escaping (String) -> Void
    ) {
        self.records = records
        self.showsDoneButton = showsDoneButton
        self.onSelectCountry = onSelectCountry
    }

    private var snapshot: WorldMapSnapshot {
        WorldMapSnapshot.build(from: records)
    }

    var body: some View {
        let currentSnapshot = snapshot
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                summaryHeaderCard(currentSnapshot)

                InteractiveWorldMapCard(
                    snapshot: currentSnapshot,
                    selection: $selection,
                    showHistoricalPins: $showHistoricalPins
                )

                if let selection {
                    selectedEntityCard(selection, in: currentSnapshot)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }

                breakdownSection(currentSnapshot)
            }
            .padding(16)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Stamps Around the World")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: showsDoneButton ? .topBarLeading : .topBarTrailing) {
                if isExporting {
                    ProgressView("Export to PDF").labelsHidden()
                } else {
                    Button("Export to PDF", systemImage: "square.and.arrow.up") {
                        isExporting = true
                    }
                    .labelStyle(.iconOnly)
                    .help("Export to PDF")
                }
            }
            if showsDoneButton {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
        .task(id: isExporting) {
            guard isExporting else { return }
            defer { isExporting = false }
            do {
                let report = try await WorldMapReport.export(
                    snapshot: currentSnapshot, selection: selection, showHistoricalPins: showHistoricalPins
                )
                if !Task.isCancelled { exportedReport = report }
            } catch {
                if !Task.isCancelled { exportError = error.localizedDescription }
            }
        }
        .sheet(item: $exportedReport) { report in
            FileShareSheet(urls: [report.url])
        }
        .alert("Could Not Create Report", isPresented: Binding(
            get: { exportError != nil },
            set: { if !$0 { exportError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(exportError ?? "")
        }
        .animation(.snappy(duration: 0.2), value: selection)
    }

    private func summaryHeaderCard(_ snapshot: WorldMapSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(snapshot.collectedUNCountryCount) of \(snapshot.totalUNCountries) Countries")
                        .font(.title3.bold())
                    Text("Modern sovereign countries collected")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Text(percentageString(snapshot.completionRatio))
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(Color.stampTeal)
            }

            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color(.systemGray5))

                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [Color.stampBlue, Color.stampTeal, Color.green],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(
                            width: snapshot.collectedUNCountryCount == 0
                                ? 0
                                : max(10, proxy.size.width * CGFloat(snapshot.completionRatio))
                        )
                }
            }
            .frame(height: 10)

            HStack(spacing: 10) {
                statPill(
                    title: "Stamps",
                    value: "\(snapshot.totalStamps)",
                    systemImage: "rectangle.stack",
                    tint: .stampBlue
                )
                statPill(
                    title: "Historical",
                    value: "\(snapshot.historicalEntities.count)",
                    systemImage: "clock.arrow.circlepath",
                    tint: .orange
                )
                statPill(
                    title: "Continents",
                    value: "\(snapshot.coveredContinentsCount)/\(WorldContinent.allCases.count)",
                    systemImage: "globe.americas",
                    tint: .stampTeal
                )
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func statPill(title: LocalizedStringKey, value: String, systemImage: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Image(systemName: systemImage)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(tint)
                Text(title)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                    .allowsTightening(true)
            }

            Text(value)
                .font(.headline.monospacedDigit())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 9)
        .padding(.vertical, 8)
        .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    @ViewBuilder
    private func selectedEntityCard(_ selection: WorldMapSelection, in snapshot: WorldMapSnapshot) -> some View {
        switch selection {
        case .modernCountry(let code):
            let summary = snapshot.modernCountries[code]
            let flag = WorldMapCatalog.flagEmoji(for: code)
            let name = summary?.localizedName ?? WorldMapCatalog.localizedCountryName(for: code)

            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center, spacing: 10) {
                    Text(flag.isEmpty ? "🌐" : flag)
                        .font(.title2)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(name)
                            .font(.headline)
                        if let summary {
                            Text(countrySubtitle(count: summary.stampCount, value: summary.totalValue))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        } else {
                            Text("No stamps collected yet")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Spacer()

                    Button {
                        self.selection = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                            .font(.title3)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close")
                }

                if let summary {
                    if summary.rawCountryNames.count == 1 {
                        Button {
                            jumpToCountry(summary.primaryCountryName)
                        } label: {
                            Label("View Stamps", systemImage: "arrow.right.circle.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.stampTeal)
                    } else {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(summary.rawCountryNames, id: \.self) { rawName in
                                Button {
                                    jumpToCountry(rawName)
                                } label: {
                                    HStack {
                                        Text(rawName)
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .font(.caption.weight(.semibold))
                                    }
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(.stampTeal)
                            }
                        }
                    }
                }
            }
            .padding(14)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Color.stampTeal.opacity(0.45), lineWidth: 1)
            }

        case .historical(let rawCountryName):
            if let entity = snapshot.historicalEntities.first(where: { $0.rawCountryName == rawCountryName }) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .center, spacing: 10) {
                        HistoricalFlagIcon(entity: entity, size: 32)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(entity.displayName)
                                .font(.headline)
                            Text(countrySubtitle(count: entity.stampCount, value: entity.totalValue))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            if let regionName = entity.modernRegionName {
                                Text("Historical / Former Issuing Entity • \(regionName)")
                                    .font(.caption)
                                    .foregroundStyle(.orange)
                            } else {
                                Text("Historical / Former Issuing Entity")
                                    .font(.caption)
                                    .foregroundStyle(.orange)
                            }
                        }

                        Spacer()

                        Button {
                            self.selection = nil
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                                .font(.title3)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Close")
                    }

                    Button {
                        jumpToCountry(entity.rawCountryName)
                    } label: {
                        Label("View Stamps", systemImage: "arrow.right.circle.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)
                }
                .padding(14)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Color.orange.opacity(0.45), lineWidth: 1)
                }
            }
        }
    }

    private func breakdownSection(_ snapshot: WorldMapSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Breakdown", selection: $selectedTab) {
                Text("Countries (\(snapshot.sortedModernCountries.count))")
                    .tag(BreakdownTab.countries)
                Text("Historical (\(snapshot.historicalEntities.count))")
                    .tag(BreakdownTab.historical)
                Text("Continents")
                    .tag(BreakdownTab.continents)
            }
            .pickerStyle(.segmented)

            switch selectedTab {
            case .countries:
                countriesListCard(snapshot.sortedModernCountries)
            case .historical:
                historicalListCard(snapshot.historicalEntities)
            case .continents:
                continentsListCard(snapshot.continentStats)
            }
        }
    }

    private func countriesListCard(_ countries: [CountryCollectionSummary]) -> some View {
        VStack(spacing: 0) {
            if countries.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "globe")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text("No countries collected yet")
                        .font(.headline)
                    Text("Identify and save stamps to shade countries on your world map.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(24)
            } else {
                ForEach(Array(countries.enumerated()), id: \.element.id) { index, country in
                    Button {
                        jumpToCountry(country.primaryCountryName)
                    } label: {
                        HStack(spacing: 12) {
                            Text(country.flag.isEmpty ? "🌐" : country.flag)
                                .font(.title3)
                                .frame(width: 28)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(country.localizedName)
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(.primary)
                                Text(CurrencyValueService.formattedCurrency(country.totalValue))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()

                            Text("\(country.stampCount)")
                                .font(.subheadline.weight(.semibold).monospacedDigit())
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(WorldMapColorScale.color(for: country.stampCount).opacity(0.22), in: Capsule())
                                .foregroundStyle(WorldMapColorScale.badgeForeground(for: country.stampCount))

                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 11)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if index < countries.count - 1 {
                        Divider()
                            .padding(.leading, 54)
                    }
                }
            }
        }
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func historicalListCard(_ entities: [HistoricalEntitySummary]) -> some View {
        VStack(spacing: 0) {
            if entities.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.largeTitle)
                        .foregroundStyle(.orange)
                    Text("No historical or dead countries yet")
                        .font(.headline)
                    Text("Stamps from former issuing entities like Bavaria, Newfoundland, USSR, French Colonies, Yugoslavia, or Rhodesia appear here.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(24)
            } else {
                ForEach(Array(entities.enumerated()), id: \.element.id) { index, entity in
                    Button {
                        jumpToCountry(entity.rawCountryName)
                    } label: {
                        HStack(spacing: 12) {
                            HistoricalFlagIcon(entity: entity, size: 28)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(entity.displayName)
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(.primary)

                                HStack(spacing: 6) {
                                    if let regionName = entity.modernRegionName {
                                        Text(regionName)
                                            .font(.caption)
                                            .foregroundStyle(.orange)
                                        Text("•")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Text(CurrencyValueService.formattedCurrency(entity.totalValue))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }

                            Spacer()

                            Text("\(entity.stampCount)")
                                .font(.subheadline.weight(.semibold).monospacedDigit())
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(Color.orange.opacity(0.18), in: Capsule())
                                .foregroundStyle(.orange)

                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 11)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if index < entities.count - 1 {
                        Divider()
                            .padding(.leading, 54)
                    }
                }
            }
        }
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func continentsListCard(_ stats: [ContinentProgress]) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(stats.enumerated()), id: \.element.id) { index, item in
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(item.continent.localizedName)
                            .font(.body.weight(.medium))
                        Spacer()
                        Text("\(item.collectedCount) / \(item.totalCount)")
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.primary)
                    }

                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(Color(.systemGray5))
                            Capsule()
                                .fill(Color.stampTeal)
                                .frame(
                                    width: item.collectedCount == 0
                                        ? 0
                                        : max(8, proxy.size.width * CGFloat(item.completionRatio))
                                )
                        }
                    }
                    .frame(height: 8)

                    HStack {
                        Text(percentageString(item.completionRatio))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(stampCountText(item.stampCount))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)

                if index < stats.count - 1 {
                    Divider()
                        .padding(.leading, 14)
                }
            }
        }
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func jumpToCountry(_ countryName: String) {
        onSelectCountry(countryName)
        if showsDoneButton {
            dismiss()
        }
    }

    private func percentageString(_ ratio: Double) -> String {
        (ratio * 100).formatted(.number.precision(.fractionLength(1))) + "%"
    }

    private func stampCountText(_ count: Int) -> String {
        if count == 1 {
            return String(localized: "1 stamp")
        }
        return String(localized: "\(count) stamps")
    }

    private func countrySubtitle(count: Int, value: Decimal) -> String {
        "\(stampCountText(count)) • \(CurrencyValueService.formattedCurrency(value))"
    }

    private enum BreakdownTab: Hashable {
        case countries
        case historical
        case continents
    }
}

private struct HistoricalFlagIcon: View {
    let entity: HistoricalEntitySummary
    let size: CGFloat

    var body: some View {
        let flags = HistoricalFlags.images(for: entity)
        // Stack different periods in the same column so names and dividers stay aligned.
        VStack(spacing: 3) {
            if flags.isEmpty {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: size * 0.55, weight: .semibold))
                    .foregroundStyle(.orange)
                    .frame(width: size, height: size)
                    .background(Color.orange.opacity(0.15), in: Circle())
            } else {
                ForEach(flags.indices, id: \.self) { index in
                    Image(uiImage: flags[index])
                        .resizable()
                        .scaledToFit()
                        .frame(width: size - 2)
                        .clipShape(RoundedRectangle(cornerRadius: 2))
                        .overlay {
                            RoundedRectangle(cornerRadius: 2)
                                .strokeBorder(.primary.opacity(0.18), lineWidth: 0.5)
                        }
                }
            }
        }
        .frame(width: size)
        .accessibilityHidden(true)
    }
}

private struct InteractiveWorldMapCard: View {
    let snapshot: WorldMapSnapshot
    @Binding var selection: WorldMapSelection?
    @Binding var showHistoricalPins: Bool

    @State private var zoom: CGFloat = 1
    @State private var gestureZoom: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var dragStartOffset: CGSize?

    private var effectiveZoom: CGFloat {
        min(max(zoom * gestureZoom, 1), 6)
    }

    var body: some View {
        let markers = showHistoricalPins ? snapshot.historicalMarkers : []
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Tap a country for details")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)

                Spacer()

                if !snapshot.historicalEntities.isEmpty {
                    Button {
                        showHistoricalPins.toggle()
                    } label: {
                        Label("Historical", systemImage: showHistoricalPins ? "clock.fill" : "clock")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(
                                showHistoricalPins ? Color.orange.opacity(0.22) : Color(.tertiarySystemGroupedBackground),
                                in: Capsule()
                            )
                            .foregroundStyle(showHistoricalPins ? .orange : .secondary)
                    }
                    .buttonStyle(.plain)
                }
            }

            GeometryReader { proxy in
                let viewportSize = proxy.size
                let mapRect = fittedMapRect(in: viewportSize)
                let currentZoom = effectiveZoom
                let clampedOffset = clampOffset(offset, zoom: currentZoom, viewportSize: viewportSize)
                let transform = CGAffineTransform(
                    translationX: viewportSize.width / 2 + clampedOffset.width,
                    y: viewportSize.height / 2 + clampedOffset.height
                )
                .scaledBy(x: currentZoom, y: currentZoom)
                .translatedBy(x: -viewportSize.width / 2, y: -viewportSize.height / 2)
                let screenToMap = transform.inverted()
                let viewport = CGRect(origin: .zero, size: viewportSize)
                let controls = zoomControlsRect(in: viewport)
                let microstateRadius = 4.5 / sqrt(currentZoom)
                let historicalPins = snapshot.placedHistoricalPins(
                    markers, in: mapRect, flagWidth: (16 + 2 * currentZoom) / currentZoom,
                    microstateRadius: microstateRadius, visibleRect: viewport.applying(screenToMap),
                    avoiding: controls.applying(screenToMap)
                )

                ZStack {
                    Color(red: 0.06, green: 0.11, blue: 0.17)

                    Canvas { context, _ in
                        context.concatenate(transform)

                        // Subtle globe outline
                        let globeOutline = Path(snapshot.projectedGlobeOutline(in: mapRect))
                        context.fill(globeOutline, with: .color(Color(red: 0.08, green: 0.15, blue: 0.23)))
                        context.stroke(
                            globeOutline,
                            with: .color(Color.white.opacity(0.12)),
                            lineWidth: 1 / currentZoom
                        )

                        // Draw all countries shaded by stamp count
                        for shape in WorldMapCatalog.shapes {
                            let path = Path(snapshot.projectedPath(for: shape, in: mapRect))
                            let count = snapshot.modernCountries[shape.code]?.stampCount ?? 0
                            let fillColor = WorldMapColorScale.color(for: count)
                            context.fill(path, with: .color(fillColor))

                            let isSelected = selection == .modernCountry(shape.code)
                            context.stroke(
                                path,
                                with: .color(isSelected ? .white : Color.black.opacity(0.45)),
                                lineWidth: (isSelected ? 2.0 : 0.65) / currentZoom
                            )
                        }

                        // Draw collected microstates & territories as pins
                        for pin in WorldMapCatalog.microstatePins {
                            guard let summary = snapshot.modernCountries[pin.code] else { continue }
                            let pt = snapshot.projectedPoint(for: pin.coordinate, in: mapRect)
                            let radius = microstateRadius
                            let circle = Path(ellipseIn: CGRect(
                                x: pt.x - radius,
                                y: pt.y - radius,
                                width: radius * 2,
                                height: radius * 2
                            ))
                            context.fill(circle, with: .color(WorldMapColorScale.color(for: summary.stampCount)))
                            let isSelected = selection == .modernCountry(pin.code)
                            context.stroke(
                                circle,
                                with: .color(.white),
                                lineWidth: (isSelected ? 2.2 : 1.1) / sqrt(currentZoom)
                            )
                        }

                        context.withCGContext { cg in
                            snapshot.drawHistoricalPins(historicalPins, in: cg, selection: selection)
                        }
                    }
                    .contentShape(Rectangle())
                    .gesture(
                        SpatialTapGesture()
                            .onEnded { value in
                                handleTap(
                                    at: value.location.applying(screenToMap),
                                    mapRect: mapRect,
                                    historicalPins: historicalPins,
                                    zoom: currentZoom
                                )
                            }
                    )
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 6)
                            .onChanged { value in
                                guard effectiveZoom > 1 else { return }
                                let start = dragStartOffset ?? offset
                                dragStartOffset = start
                                offset = clampOffset(
                                    CGSize(
                                        width: start.width + value.translation.width,
                                        height: start.height + value.translation.height
                                    ),
                                    zoom: effectiveZoom,
                                    viewportSize: viewportSize
                                )
                            }
                            .onEnded { _ in
                                dragStartOffset = nil
                            }
                    )
                    .simultaneousGesture(
                        MagnifyGesture()
                            .onChanged { value in
                                gestureZoom = value.magnification
                            }
                            .onEnded { value in
                                zoom = min(max(zoom * value.magnification, 1), 6)
                                gestureZoom = 1
                                offset = clampOffset(offset, zoom: zoom, viewportSize: viewportSize)
                            }
                    )

                    // Zoom controls overlay
                    VStack(spacing: controlSpacing) {
                        zoomControlButton(systemImage: "plus", label: "Zoom In", disabled: zoom >= 6) {
                            withAnimation(.snappy(duration: 0.2)) {
                                zoom = min(6, zoom * 1.6)
                                offset = clampOffset(offset, zoom: zoom, viewportSize: viewportSize)
                            }
                        }
                        zoomControlButton(systemImage: "minus", label: "Zoom Out", disabled: zoom <= 1) {
                            withAnimation(.snappy(duration: 0.2)) {
                                zoom = max(1, zoom / 1.6)
                                offset = clampOffset(offset, zoom: zoom, viewportSize: viewportSize)
                            }
                        }
                        if zoom > 1.05 {
                            zoomControlButton(systemImage: "arrow.counterclockwise", label: "Reset Zoom", disabled: false) {
                                withAnimation(.snappy(duration: 0.22)) {
                                    zoom = 1
                                    offset = .zero
                                }
                            }
                        }
                    }
                    .padding(controlPadding)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                }
            }
            .aspectRatio(1.72, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

            legendBar(markers)
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func legendBar(_ markers: [WorldMapSnapshot.HistoricalMarker]) -> some View {
        HStack(spacing: 8) {
            legendItem(color: WorldMapColorScale.uncollected, label: "0")
            legendItem(color: WorldMapColorScale.tier1, label: "1–4")
            legendItem(color: WorldMapColorScale.tier2, label: "5–19")
            legendItem(color: WorldMapColorScale.tier3, label: "20–49")
            legendItem(color: WorldMapColorScale.tier4, label: "50+")
            if !markers.isEmpty {
                Spacer(minLength: 2)
                HStack(spacing: 4) {
                    if markers.contains(where: { $0.flag != nil }) {
                        Image(systemName: "flag.fill")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }
                    if markers.contains(where: { $0.flag == nil }) {
                        Rectangle()
                            .fill(Color.orange)
                            .frame(width: 8, height: 8)
                            .rotationEffect(.degrees(45))
                    }
                    Text("Historical")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func legendItem(color: Color, label: String) -> some View {
        HStack(spacing: 3) {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(color)
                .frame(width: 10, height: 10)
            Text(label)
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
    }

    private let controlSize: CGFloat = 32
    private let controlSpacing: CGFloat = 6
    private let controlPadding: CGFloat = 10

    private func zoomControlsRect(in viewport: CGRect) -> CGRect {
        let count: CGFloat = zoom > 1.05 ? 3 : 2
        let height = controlPadding + count * controlSize + (count - 1) * controlSpacing
        let width = controlPadding + controlSize
        return CGRect(x: viewport.maxX - width, y: viewport.maxY - height, width: width, height: height)
    }

    private func zoomControlButton(
        systemImage: String,
        label: LocalizedStringKey,
        disabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.caption.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: controlSize, height: controlSize)
                .background(.ultraThinMaterial, in: Circle())
                .overlay {
                    Circle().stroke(Color.white.opacity(0.22), lineWidth: 1)
                }
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.4 : 1)
        .accessibilityLabel(label)
    }

    private func fittedMapRect(in viewportSize: CGSize) -> CGRect {
        let padding: CGFloat = 10
        let availableWidth = max(1, viewportSize.width - padding * 2)
        let availableHeight = max(1, viewportSize.height - padding * 2)
        let ratio = WorldMapCatalog.mapAspectRatio

        let width: CGFloat
        let height: CGFloat
        if availableWidth / availableHeight > ratio {
            height = availableHeight
            width = height * ratio
        } else {
            width = availableWidth
            height = width / ratio
        }
        return CGRect(
            x: (viewportSize.width - width) / 2,
            y: (viewportSize.height - height) / 2,
            width: width,
            height: height
        )
    }

    private func clampOffset(_ proposed: CGSize, zoom: CGFloat, viewportSize: CGSize) -> CGSize {
        guard zoom > 1 else { return .zero }
        let maxX = viewportSize.width * (zoom - 1) / 2
        let maxY = viewportSize.height * (zoom - 1) / 2
        return CGSize(
            width: min(max(proposed.width, -maxX), maxX),
            height: min(max(proposed.height, -maxY), maxY)
        )
    }

    private func handleTap(
        at mapPoint: CGPoint,
        mapRect: CGRect,
        historicalPins: [WorldMapSnapshot.PlacedHistoricalPin],
        zoom: CGFloat
    ) {
        let pinHitThreshold = 15.0 / zoom

        // Use the same displaced frames the user sees. Prefer a direct hit,
        // then the nearest marker within the tap tolerance.
        var closest: WorldMapSelection?
        var distance = pinHitThreshold
        for pin in WorldMapCatalog.microstatePins where snapshot.modernCountries[pin.code] != nil {
            let pt = snapshot.projectedPoint(for: pin.coordinate, in: mapRect)
            let d = hypot(pt.x - mapPoint.x, pt.y - mapPoint.y)
            if d <= distance {
                closest = .modernCountry(pin.code)
                distance = d
            }
        }
        for pin in historicalPins {
            let d = hypot(pin.point.x - mapPoint.x, pin.point.y - mapPoint.y)
            if pin.frame.contains(mapPoint) || d <= distance {
                closest = .historical(pin.marker.issuer)
                if pin.frame.contains(mapPoint) { break }
                distance = d
            }
        }
        if let closest {
            UISelectionFeedbackGenerator().selectionChanged()
            selection = closest
            return
        }

        for shape in WorldMapCatalog.shapes {
            if snapshot.projectedPath(for: shape, in: mapRect).contains(mapPoint) {
                UISelectionFeedbackGenerator().selectionChanged()
                selection = .modernCountry(shape.code)
                return
            }
        }

        selection = nil
    }
}
