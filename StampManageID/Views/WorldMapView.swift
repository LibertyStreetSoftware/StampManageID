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
            .padding(.bottom, showsDoneButton ? 20 : 120)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Stamps Around the World")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if showsDoneButton {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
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
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(.orange)
                            .frame(width: 32, height: 32)
                            .background(Color.orange.opacity(0.16), in: Circle())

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
                            Image(systemName: "clock.arrow.circlepath")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.orange)
                                .frame(width: 28, height: 28)
                                .background(Color.orange.opacity(0.15), in: Circle())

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

private enum WorldMapSelection: Equatable {
    case modernCountry(String)
    case historical(String)
}

private enum WorldMapColorScale {
    static let uncollected = Color(red: 0.19, green: 0.24, blue: 0.31)
    static let tier1 = Color(red: 0.19, green: 0.54, blue: 0.63) // 1-4
    static let tier2 = Color(red: 0.13, green: 0.70, blue: 0.65) // 5-19
    static let tier3 = Color(red: 0.19, green: 0.82, blue: 0.56) // 20-49
    static let tier4 = Color(red: 0.95, green: 0.75, blue: 0.22) // 50+

    static func color(for stampCount: Int) -> Color {
        switch stampCount {
        case ...0: return uncollected
        case 1...4: return tier1
        case 5...19: return tier2
        case 20...49: return tier3
        default: return tier4
        }
    }

    static func badgeForeground(for stampCount: Int) -> Color {
        switch stampCount {
        case 50...: return Color(red: 0.80, green: 0.56, blue: 0.04)
        default: return Color.stampTeal
        }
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

                ZStack {
                    Color(red: 0.06, green: 0.11, blue: 0.17)

                    Canvas { context, _ in
                        context.translateBy(
                            x: viewportSize.width / 2 + clampedOffset.width,
                            y: viewportSize.height / 2 + clampedOffset.height
                        )
                        context.scaleBy(x: currentZoom, y: currentZoom)
                        context.translateBy(x: -viewportSize.width / 2, y: -viewportSize.height / 2)

                        // Subtle globe outline
                        let globeOutline = projectedGlobeOutline(in: mapRect)
                        context.fill(globeOutline, with: .color(Color(red: 0.08, green: 0.15, blue: 0.23)))
                        context.stroke(
                            globeOutline,
                            with: .color(Color.white.opacity(0.12)),
                            lineWidth: 1 / currentZoom
                        )

                        // Draw all countries shaded by stamp count
                        for shape in WorldMapCatalog.shapes {
                            let path = projectedPath(for: shape, in: mapRect)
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
                            let pt = projectedPoint(for: pin.coordinate, in: mapRect)
                            let radius = 4.5 / sqrt(currentZoom)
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

                        // Draw historical / dead country pins
                        if showHistoricalPins {
                            for pin in placedHistoricalPins(in: mapRect) {
                                let radius = 4.8 / sqrt(currentZoom)
                                let diamond = diamondPath(centeredAt: pin.point, radius: radius)
                                context.fill(diamond, with: .color(.orange))
                                let isSelected = selection == .historical(pin.entity.rawCountryName)
                                context.stroke(
                                    diamond,
                                    with: .color(.white),
                                    lineWidth: (isSelected ? 2.2 : 1.0) / sqrt(currentZoom)
                                )
                            }
                        }
                    }
                    .contentShape(Rectangle())
                    .gesture(
                        SpatialTapGesture()
                            .onEnded { value in
                                handleTap(
                                    at: value.location,
                                    viewportSize: viewportSize,
                                    mapRect: mapRect,
                                    zoom: currentZoom,
                                    offset: clampedOffset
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
                    VStack(spacing: 6) {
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
                    .padding(10)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                }
            }
            .aspectRatio(1.72, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

            legendBar
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var legendBar: some View {
        HStack(spacing: 8) {
            legendItem(color: WorldMapColorScale.uncollected, label: "0")
            legendItem(color: WorldMapColorScale.tier1, label: "1–4")
            legendItem(color: WorldMapColorScale.tier2, label: "5–19")
            legendItem(color: WorldMapColorScale.tier3, label: "20–49")
            legendItem(color: WorldMapColorScale.tier4, label: "50+")
            if !snapshot.historicalEntities.isEmpty {
                Spacer(minLength: 2)
                HStack(spacing: 4) {
                    Rectangle()
                        .fill(Color.orange)
                        .frame(width: 8, height: 8)
                        .rotationEffect(.degrees(45))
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
                .frame(width: 32, height: 32)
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

    private func projectedPoint(for coordinate: WorldMapGeoCoordinate, in mapRect: CGRect) -> CGPoint {
        let relative = WorldMapCatalog.project(coordinate, in: mapRect.size)
        return CGPoint(x: mapRect.minX + relative.x, y: mapRect.minY + relative.y)
    }

    private func projectedPath(for shape: WorldCountryShape, in mapRect: CGRect) -> Path {
        var path = Path()
        for ring in shape.polygons {
            guard let first = ring.first else { continue }
            path.move(to: projectedPoint(for: first, in: mapRect))
            for coord in ring.dropFirst() {
                path.addLine(to: projectedPoint(for: coord, in: mapRect))
            }
            path.closeSubpath()
        }
        return path
    }

    private func projectedGlobeOutline(in mapRect: CGRect) -> Path {
        var path = Path()
        let latSteps = stride(from: -84.0, through: 84.0, by: 4.0)
        var started = false
        for lat in latSteps {
            let pt = projectedPoint(for: .init(lon: -180, lat: lat), in: mapRect)
            if !started {
                path.move(to: pt)
                started = true
            } else {
                path.addLine(to: pt)
            }
        }
        for lat in latSteps.reversed() {
            path.addLine(to: projectedPoint(for: .init(lon: 180, lat: lat), in: mapRect))
        }
        path.closeSubpath()
        return path
    }

    private func diamondPath(centeredAt center: CGPoint, radius: CGFloat) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: center.x, y: center.y - radius))
        path.addLine(to: CGPoint(x: center.x + radius, y: center.y))
        path.addLine(to: CGPoint(x: center.x, y: center.y + radius))
        path.addLine(to: CGPoint(x: center.x - radius, y: center.y))
        path.closeSubpath()
        return path
    }

    private struct PlacedHistoricalPin {
        let entity: HistoricalEntitySummary
        let point: CGPoint
    }

    private func placedHistoricalPins(in mapRect: CGRect) -> [PlacedHistoricalPin] {
        var bucketCounts: [String: Int] = [:]
        var placed: [PlacedHistoricalPin] = []

        for entity in snapshot.historicalEntities {
            guard let coordinate = entity.coordinate else { continue }
            let base = projectedPoint(for: coordinate, in: mapRect)
            let bucketKey = "\(Int(base.x.rounded()))-\(Int(base.y.rounded()))"
            let index = bucketCounts[bucketKey, default: 0]
            bucketCounts[bucketKey] = index + 1

            let point: CGPoint
            if index == 0 {
                point = base
            } else {
                let angle = Double(index) * 2.1
                let spread = 7.0 + Double(index / 4) * 4.0
                point = CGPoint(
                    x: base.x + CGFloat(cos(angle) * spread),
                    y: base.y + CGFloat(sin(angle) * spread)
                )
            }
            placed.append(PlacedHistoricalPin(entity: entity, point: point))
        }
        return placed
    }

    private func handleTap(
        at location: CGPoint,
        viewportSize: CGSize,
        mapRect: CGRect,
        zoom: CGFloat,
        offset: CGSize
    ) {
        let mapPoint = CGPoint(
            x: viewportSize.width / 2 + (location.x - viewportSize.width / 2 - offset.width) / zoom,
            y: viewportSize.height / 2 + (location.y - viewportSize.height / 2 - offset.height) / zoom
        )

        let pinHitThreshold = 15.0 / zoom

        if showHistoricalPins {
            if let closestHistorical = placedHistoricalPins(in: mapRect)
                .map({ ($0, hypot($0.point.x - mapPoint.x, $0.point.y - mapPoint.y)) })
                .filter({ $0.1 <= pinHitThreshold })
                .min(by: { $0.1 < $1.1 }) {
                UISelectionFeedbackGenerator().selectionChanged()
                selection = .historical(closestHistorical.0.entity.rawCountryName)
                return
            }
        }

        let collectedPins = WorldMapCatalog.microstatePins.filter { snapshot.modernCountries[$0.code] != nil }
        if let closestMicrostate = collectedPins
            .map({ pin -> (WorldMicrostatePin, CGFloat) in
                let pt = projectedPoint(for: pin.coordinate, in: mapRect)
                return (pin, hypot(pt.x - mapPoint.x, pt.y - mapPoint.y))
            })
            .filter({ $0.1 <= pinHitThreshold })
            .min(by: { $0.1 < $1.1 }) {
            UISelectionFeedbackGenerator().selectionChanged()
            selection = .modernCountry(closestMicrostate.0.code)
            return
        }

        for shape in WorldMapCatalog.shapes {
            if projectedPath(for: shape, in: mapRect).contains(mapPoint) {
                UISelectionFeedbackGenerator().selectionChanged()
                selection = .modernCountry(shape.code)
                return
            }
        }

        selection = nil
    }
}
