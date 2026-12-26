import SwiftUI

struct GeoJSONRendererView: View {
    let preview: GeoJSONPreview
    let allowsInteraction: Bool
    let density: PreviewDensity
    @State private var selectedFeatureID: Int?
    @Environment(\.colorScheme) private var colorScheme

    private var compact: Bool { density == .compact }

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 7 : 10) {
            mapSection
            if !preview.features.isEmpty {
                ScrollView(.vertical, showsIndicators: !compact) {
                    LazyVStack(spacing: compact ? 6 : 8) {
                        ForEach(preview.features) { feature in
                            GeoFeatureCard(
                                feature: feature,
                                color: featureColor(feature),
                                selected: selectedFeatureID == feature.id,
                                allowsInteraction: allowsInteraction,
                                density: density
                            ) {
                                guard allowsInteraction else { return }
                                withAnimation(.snappy(duration: 0.2)) {
                                    selectedFeatureID = selectedFeatureID == feature.id ? nil : feature.id
                                }
                            }
                        }
                    }
                    .padding(.bottom, 2)
                }
                .frame(maxHeight: .infinity)
            }
            if !preview.warnings.isEmpty && !compact {
                Label(preview.warnings.prefix(2).joined(separator: " "), systemImage: "info.circle")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .padding(.horizontal, 3)
            }
        }
        .padding(.horizontal, compact ? 10 : 16)
        .padding(.vertical, compact ? 9 : 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onChange(of: preview.coordinateCount) { _, _ in
            selectedFeatureID = nil
        }
    }

    private var mapSection: some View {
        ZStack {
            GeoJSONMapCanvas(preview: preview, selectedFeatureID: selectedFeatureID)
            if preview.coordinateCount == 0 {
                VStack(spacing: 7) {
                    Image(systemName: "map")
                        .font(.system(size: compact ? 23 : 30, weight: .light))
                        .foregroundStyle(.secondary.opacity(0.76))
                    Text("没有可绘制的几何坐标")
                        .font(.system(size: compact ? 11.5 : 13, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(height: compact ? 122 : 246)
        .overlay(alignment: .topLeading) {
            HStack(spacing: 6) {
                Image(systemName: "map.fill")
                    .font(.system(size: compact ? 9.5 : 10.5, weight: .semibold))
                    .foregroundStyle(RichTheme.accent)
                Text("GeoJSON")
                    .font(.system(size: compact ? 10 : 10.8, weight: .bold, design: .rounded))
                Text("·")
                    .foregroundStyle(.secondary)
                Text("\(preview.featureCount) 个要素")
                    .font(.system(size: compact ? 10 : 10.8, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, compact ? 8 : 10)
            .frame(height: compact ? 24 : 28)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(colorScheme == .dark ? 0.16 : 0.55), lineWidth: 0.7))
            .padding(compact ? 8 : 11)
        }
        .overlay(alignment: .topTrailing) {
            HStack(spacing: 4) {
                Image(systemName: "globe.americas.fill")
                    .font(.system(size: compact ? 8.5 : 9.5, weight: .semibold))
                Text(preview.crs)
                    .font(.system(size: compact ? 9.3 : 10, weight: .semibold))
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, compact ? 7 : 9)
            .frame(height: compact ? 23 : 27)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(colorScheme == .dark ? 0.15 : 0.5), lineWidth: 0.7))
            .padding(compact ? 8 : 11)
        }
        .overlay(alignment: .bottomTrailing) {
            if !preview.typeCounts.isEmpty {
                Text(preview.typeCounts.prefix(compact ? 1 : 2).map { "\($0.kind) × \($0.count)" }.joined(separator: "  ·  "))
                    .font(.system(size: compact ? 8.8 : 9.8, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, compact ? 7 : 9)
                    .frame(height: compact ? 22 : 25)
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.white.opacity(colorScheme == .dark ? 0.14 : 0.45), lineWidth: 0.7))
                    .padding(compact ? 8 : 11)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: compact ? 14 : 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: compact ? 14 : 18, style: .continuous)
                .strokeBorder(RichTheme.hairline(colorScheme), lineWidth: 0.8)
        )
        .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.18 : 0.055), radius: 10, y: 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("GeoJSON 地图，\(preview.featureCount) 个要素")
    }

    private func featureColor(_ feature: GeoJSONFeature) -> Color {
        RichTheme.geometryPalette[feature.id % RichTheme.geometryPalette.count]
    }
}

private struct GeoJSONMapCanvas: View {
    let preview: GeoJSONPreview
    let selectedFeatureID: Int?
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size)
            let dark = colorScheme == .dark
            let background = Gradient(colors: dark
                ? [Color(red: 0.055, green: 0.092, blue: 0.145), Color(red: 0.065, green: 0.105, blue: 0.17), Color(red: 0.07, green: 0.095, blue: 0.16)]
                : [Color(red: 0.925, green: 0.962, blue: 0.998), Color(red: 0.949, green: 0.973, blue: 1.0), Color(red: 0.914, green: 0.949, blue: 0.99)])
            context.fill(Path(rect), with: .linearGradient(background, startPoint: .zero, endPoint: CGPoint(x: size.width, y: size.height)))

            let gridColor = dark ? Color.white.opacity(0.055) : Color(red: 0.16, green: 0.37, blue: 0.62).opacity(0.075)
            for step in 1..<6 {
                let x = size.width * CGFloat(step) / 6
                var vertical = Path()
                vertical.move(to: CGPoint(x: x, y: 0))
                vertical.addLine(to: CGPoint(x: x, y: size.height))
                context.stroke(vertical, with: .color(gridColor), lineWidth: 0.65)
            }
            for step in 1..<4 {
                let y = size.height * CGFloat(step) / 4
                var horizontal = Path()
                horizontal.move(to: CGPoint(x: 0, y: y))
                horizontal.addLine(to: CGPoint(x: size.width, y: y))
                context.stroke(horizontal, with: .color(gridColor), lineWidth: 0.65)
            }

            guard let bounds = preview.bounds else { return }
            let regular = min(size.width, size.height) > 190
            let projection = GeoProjection(
                bounds: bounds,
                size: size,
                horizontalInset: regular ? 34 : 20,
                topInset: regular ? 41 : 33,
                bottomInset: regular ? 37 : 29
            )
            for feature in preview.features {
                guard let geometry = feature.geometry else { continue }
                let selected = feature.id == selectedFeatureID
                let base = selected ? RichTheme.orange : RichTheme.geometryPalette[feature.id % RichTheme.geometryPalette.count]
                Self.draw(geometry, in: &context, projection: projection, color: base, selected: selected, dark: dark)
            }
        }
    }

    private struct GeoProjection {
        let midLongitude: Double
        let midLatitude: Double
        let longitudeFactor: Double
        let scale: Double
        let center: CGPoint

        init(bounds: GeoBounds, size: CGSize, horizontalInset: CGFloat, topInset: CGFloat, bottomInset: CGFloat) {
            midLongitude = bounds.center.longitude
            midLatitude = bounds.center.latitude
            // Compress longitude by cos(latitude) so shapes keep realistic proportions.
            longitudeFactor = max(0.18, cos(midLatitude * .pi / 180))
            let spanX = max(bounds.longitudeSpan * longitudeFactor, 1e-7)
            let spanY = max(bounds.latitudeSpan, 1e-7)
            let availableWidth = max(1, Double(size.width) - Double(horizontalInset) * 2)
            let availableHeight = max(1, Double(size.height) - Double(topInset) - Double(bottomInset))
            scale = min(availableWidth / spanX, availableHeight / spanY)
            // Badges overlay the map corners; centre the drawing inside the safe area.
            center = CGPoint(x: size.width / 2, y: topInset + CGFloat(availableHeight) / 2)
        }

        func point(_ coordinate: GeoCoordinate) -> CGPoint {
            let dx = (coordinate.longitude - midLongitude) * longitudeFactor * scale
            let dy = (coordinate.latitude - midLatitude) * scale
            return CGPoint(x: center.x + CGFloat(dx), y: center.y - CGFloat(dy))
        }
    }

    private static func draw(_ geometry: GeoJSONGeometry, in context: inout GraphicsContext, projection: GeoProjection, color: Color, selected: Bool, dark: Bool) {
        let lineWidth: CGFloat = selected ? 2.5 : 1.65
        let fillOpacity = selected ? 0.42 : 0.23
        let outline = StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)

        switch geometry {
        case .point(let coordinate):
            drawPoint(coordinate, in: &context, projection: projection, color: color, selected: selected, dark: dark, radius: selected ? 6.2 : 4.8)
        case .multiPoint(let coordinates):
            for coordinate in coordinates {
                drawPoint(coordinate, in: &context, projection: projection, color: color, selected: selected, dark: dark, radius: selected ? 5.6 : 4.2)
            }
        case .line(let coordinates):
            guard let first = coordinates.first else { return }
            var path = Path()
            path.move(to: projection.point(first))
            for coordinate in coordinates.dropFirst() { path.addLine(to: projection.point(coordinate)) }
            if selected {
                context.stroke(path, with: .color(color.opacity(0.26)), style: StrokeStyle(lineWidth: lineWidth + 5, lineCap: .round, lineJoin: .round))
            }
            context.stroke(path, with: .color(color.opacity(0.95)), style: outline)
        case .multiLine(let lines):
            var path = Path()
            for line in lines {
                guard let first = line.first else { continue }
                path.move(to: projection.point(first))
                for coordinate in line.dropFirst() { path.addLine(to: projection.point(coordinate)) }
            }
            if selected {
                context.stroke(path, with: .color(color.opacity(0.26)), style: StrokeStyle(lineWidth: lineWidth + 5, lineCap: .round, lineJoin: .round))
            }
            context.stroke(path, with: .color(color.opacity(0.95)), style: outline)
        case .polygon(let rings):
            drawPolygons([rings], in: &context, projection: projection, color: color, selected: selected, lineWidth: lineWidth, fillOpacity: fillOpacity, outline: outline)
        case .multiPolygon(let polygons):
            drawPolygons(polygons, in: &context, projection: projection, color: color, selected: selected, lineWidth: lineWidth, fillOpacity: fillOpacity, outline: outline)
        case .collection(let geometries):
            for item in geometries {
                draw(item, in: &context, projection: projection, color: color, selected: selected, dark: dark)
            }
        }
    }

    private static func drawPolygons(_ polygons: [[[GeoCoordinate]]], in context: inout GraphicsContext, projection: GeoProjection, color: Color, selected: Bool, lineWidth: CGFloat, fillOpacity: Double, outline: StrokeStyle) {
        var path = Path()
        for rings in polygons {
            for ring in rings {
                guard let first = ring.first else { continue }
                path.move(to: projection.point(first))
                for coordinate in ring.dropFirst() { path.addLine(to: projection.point(coordinate)) }
                path.closeSubpath()
            }
        }
        if selected {
            context.stroke(path, with: .color(color.opacity(0.22)), style: StrokeStyle(lineWidth: lineWidth + 5, lineCap: .round, lineJoin: .round))
        }
        context.fill(path, with: .color(color.opacity(fillOpacity)), style: FillStyle(eoFill: true))
        context.stroke(path, with: .color(color.opacity(0.95)), style: outline)
    }

    private static func drawPoint(_ coordinate: GeoCoordinate, in context: inout GraphicsContext, projection: GeoProjection, color: Color, selected: Bool, dark: Bool, radius: CGFloat) {
        let point = projection.point(coordinate)
        let halo = CGRect(x: point.x - radius - 2, y: point.y - radius - 2, width: (radius + 2) * 2, height: (radius + 2) * 2)
        context.fill(Path(ellipseIn: halo), with: .color(color.opacity(selected ? 0.26 : 0.16)))
        let dot = CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)
        context.fill(Path(ellipseIn: dot), with: .color(color))
        context.stroke(Path(ellipseIn: dot), with: .color(dark ? Color(red: 0.075, green: 0.12, blue: 0.18) : Color.white.opacity(0.94)), lineWidth: 1.5)
    }
}

private struct GeoFeatureCard: View {
    let feature: GeoJSONFeature
    let color: Color
    let selected: Bool
    let allowsInteraction: Bool
    let density: PreviewDensity
    let onTap: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    private var compact: Bool { density == .compact }
    private var propertyLimit: Int { compact ? 4 : 12 }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: onTap) {
                HStack(alignment: .center, spacing: compact ? 8 : 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: compact ? 8 : 9, style: .continuous)
                            .fill(color.opacity(colorScheme == .dark ? 0.19 : 0.14))
                        Image(systemName: symbol)
                            .font(.system(size: compact ? 11.5 : 12.5, weight: .semibold))
                            .symbolRenderingMode(.hierarchical)
                            .foregroundStyle(color)
                    }
                    .frame(width: compact ? 28 : 32, height: compact ? 28 : 32)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(feature.title)
                            .font(.system(size: compact ? 12 : 13, weight: .semibold))
                            .foregroundStyle(Color.primary.opacity(0.9))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        HStack(spacing: 5) {
                            Text(feature.kind)
                            if feature.coordinateCount > 0 {
                                Text("·")
                                Text("\(feature.coordinateCount) 个坐标")
                                    .monospacedDigit()
                            }
                        }
                        .font(.system(size: compact ? 9.8 : 10.8, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    }
                    Spacer(minLength: 6)
                    if !feature.properties.isEmpty {
                        Image(systemName: "chevron.down")
                            .font(.system(size: compact ? 8.5 : 9.5, weight: .bold))
                            .foregroundStyle(.secondary.opacity(0.8))
                            .rotationEffect(.degrees(selected ? 180 : 0))
                            .frame(width: 22, height: 22)
                            .background(Color.primary.opacity(0.045), in: Circle())
                    }
                }
                .padding(.horizontal, compact ? 8 : 10)
                .frame(height: compact ? 42 : 48)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!allowsInteraction || feature.properties.isEmpty)

            if selected {
                Rectangle()
                    .fill(RichTheme.hairline(colorScheme))
                    .frame(height: 0.7)
                    .padding(.horizontal, 9)
                if feature.properties.isEmpty {
                    Text("这个要素没有附加属性")
                        .font(.system(size: compact ? 10.5 : 11.5))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, compact ? 10 : 12)
                        .padding(.vertical, compact ? 7 : 9)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    VStack(alignment: .leading, spacing: compact ? 4 : 6) {
                        ForEach(feature.properties.prefix(propertyLimit)) { property in
                            HStack(alignment: .top, spacing: compact ? 7 : 10) {
                                Text(property.key)
                                    .font(.system(size: compact ? 10.2 : 11.2, weight: .medium))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .frame(width: compact ? 76 : 104, alignment: .leading)
                                Text(property.value)
                                    .font(.system(size: compact ? 10.2 : 11.2, weight: .medium))
                                    .foregroundStyle(Color.primary.opacity(0.86))
                                    .lineLimit(compact ? 2 : 4)
                                    .richTextSelection(allowsInteraction)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        if feature.properties.count > propertyLimit {
                            Text("另有 \(feature.properties.count - propertyLimit) 项属性")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(RichTheme.accent)
                        }
                    }
                    .padding(.horizontal, compact ? 10 : 12)
                    .padding(.vertical, compact ? 8 : 10)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
        }
        .background(
            RoundedRectangle(cornerRadius: compact ? 11 : 13, style: .continuous)
                .fill(selected
                      ? color.opacity(colorScheme == .dark ? 0.075 : 0.045)
                      : (colorScheme == .dark ? Color.white.opacity(0.04) : Color.white.opacity(0.62)))
        )
        .overlay(
            RoundedRectangle(cornerRadius: compact ? 11 : 13, style: .continuous)
                .strokeBorder(selected ? color.opacity(0.46) : RichTheme.hairline(colorScheme), lineWidth: selected ? 1.1 : 0.75)
        )
        .clipShape(RoundedRectangle(cornerRadius: compact ? 11 : 13, style: .continuous))
    }

    private var symbol: String {
        guard let geometry = feature.geometry else { return "questionmark" }
        switch geometry {
        case .point: return "mappin"
        case .multiPoint: return "circle.grid.2x2.fill"
        case .line: return "line.diagonal"
        case .multiLine: return "scribble.variable"
        case .polygon: return "pentagon"
        case .multiPolygon: return "square.on.square"
        case .collection: return "square.stack.3d.up"
        }
    }
}
