import CoreFoundation
import CoreGraphics
import Foundation

public struct GeoCoordinate: Sendable, Equatable {
    public let longitude: Double
    public let latitude: Double

    public init(longitude: Double, latitude: Double) {
        self.longitude = longitude
        self.latitude = latitude
    }
}

public enum GeoJSONGeometry: Sendable {
    case point(GeoCoordinate)
    case multiPoint([GeoCoordinate])
    case line([GeoCoordinate])
    case multiLine([[GeoCoordinate]])
    case polygon([[GeoCoordinate]])
    case multiPolygon([[[GeoCoordinate]]])
    case collection([GeoJSONGeometry])

    public var kindName: String {
        switch self {
        case .point: return "Point · 点"
        case .multiPoint: return "MultiPoint · 多点"
        case .line: return "LineString · 线"
        case .multiLine: return "MultiLineString · 多线"
        case .polygon: return "Polygon · 面"
        case .multiPolygon: return "MultiPolygon · 多面"
        case .collection: return "GeometryCollection · 几何集合"
        }
    }

    public var shortKind: String {
        switch self {
        case .point: return "Point"
        case .multiPoint: return "MultiPoint"
        case .line: return "LineString"
        case .multiLine: return "MultiLineString"
        case .polygon: return "Polygon"
        case .multiPolygon: return "MultiPolygon"
        case .collection: return "GeometryCollection"
        }
    }

    public var coordinateCount: Int {
        switch self {
        case .point: return 1
        case .multiPoint(let values): return values.count
        case .line(let values): return values.count
        case .multiLine(let lines): return lines.reduce(0) { $0 + $1.count }
        case .polygon(let rings): return rings.reduce(0) { $0 + $1.count }
        case .multiPolygon(let polygons): return polygons.reduce(0) { $0 + $1.reduce(0) { $0 + $1.count } }
        case .collection(let geometries): return geometries.reduce(0) { $0 + $1.coordinateCount }
        }
    }

    public func visitCoordinates(_ body: (GeoCoordinate) -> Void) {
        switch self {
        case .point(let coordinate): body(coordinate)
        case .multiPoint(let values), .line(let values): values.forEach(body)
        case .multiLine(let lines), .polygon(let lines): lines.forEach { $0.forEach(body) }
        case .multiPolygon(let polygons): polygons.forEach { $0.forEach { $0.forEach(body) } }
        case .collection(let geometries): geometries.forEach { $0.visitCoordinates(body) }
        }
    }
}

public struct GeoProperty: Sendable, Identifiable {
    public let id: Int
    public let key: String
    public let value: String

    public init(id: Int, key: String, value: String) {
        self.id = id
        self.key = key
        self.value = value
    }
}

public struct GeoJSONFeature: Sendable, Identifiable {
    public let id: Int
    public let title: String
    public let kind: String
    public let properties: [GeoProperty]
    public let geometry: GeoJSONGeometry?
    public let coordinateCount: Int
}

public struct GeoBounds: Sendable, Equatable {
    public var minLongitude: Double
    public var minLatitude: Double
    public var maxLongitude: Double
    public var maxLatitude: Double

    public init(minLongitude: Double, minLatitude: Double, maxLongitude: Double, maxLatitude: Double) {
        self.minLongitude = minLongitude
        self.minLatitude = minLatitude
        self.maxLongitude = maxLongitude
        self.maxLatitude = maxLatitude
    }

    public var longitudeSpan: Double { maxLongitude - minLongitude }
    public var latitudeSpan: Double { maxLatitude - minLatitude }
    public var center: GeoCoordinate {
        GeoCoordinate(longitude: (minLongitude + maxLongitude) / 2, latitude: (minLatitude + maxLatitude) / 2)
    }
}

public struct GeoJSONTypeCount: Sendable, Identifiable {
    public let kind: String
    public let count: Int
    public var id: String { kind }
}

public struct GeoJSONPreview: Sendable {
    public let name: String?
    public let features: [GeoJSONFeature]
    public let bounds: GeoBounds?
    public let typeCounts: [GeoJSONTypeCount]
    public let crs: String
    public let warnings: [String]

    public var featureCount: Int { features.count }
    public var coordinateCount: Int { features.reduce(0) { $0 + $1.coordinateCount } }
}

public enum GeoJSONParser {
    private struct Builder {
        var features: [GeoJSONFeature] = []
        var bounds: GeoBounds?
        var counts: [String: Int] = [:]
        var warnings: [String] = []

        mutating func include(_ geometry: GeoJSONGeometry) {
            counts[geometry.shortKind, default: 0] += 1
            geometry.visitCoordinates { coordinate in
                include(coordinate)
            }
        }

        mutating func include(_ coordinate: GeoCoordinate) {
            guard coordinate.longitude.isFinite, coordinate.latitude.isFinite else { return }
            if var bounds {
                bounds.minLongitude = min(bounds.minLongitude, coordinate.longitude)
                bounds.minLatitude = min(bounds.minLatitude, coordinate.latitude)
                bounds.maxLongitude = max(bounds.maxLongitude, coordinate.longitude)
                bounds.maxLatitude = max(bounds.maxLatitude, coordinate.latitude)
                self.bounds = bounds
            } else {
                bounds = GeoBounds(
                    minLongitude: coordinate.longitude,
                    minLatitude: coordinate.latitude,
                    maxLongitude: coordinate.longitude,
                    maxLatitude: coordinate.latitude
                )
            }
        }
    }

    public static func parse(text: String) throws -> GeoJSONPreview? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.hasPrefix("{"), let data = trimmed.data(using: .utf8),
           let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) as? [String: Any],
           let preview = parse(object: object) {
            return preview
        }
        // RFC 8142 GeoJSON Text Sequences use an ASCII record separator and may
        // contain pretty-printed, multi-line JSON inside each record.
        if trimmed.contains("\u{1E}") {
            let records = trimmed.split(separator: "\u{1E}", omittingEmptySubsequences: true)
            var builder = Builder()
            var parsedRecords = 0
            for record in records {
                let value = record.trimmingCharacters(in: .whitespacesAndNewlines)
                guard let data = value.data(using: .utf8),
                      let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) as? [String: Any] else { continue }
                if let partial = parse(object: object, builder: &builder) {
                    append(partial, to: &builder)
                    parsedRecords += 1
                }
            }
            guard parsedRecords > 0 else { return nil }
            builder.warnings.append("读取了 \(parsedRecords) 条 GeoJSON 文本序列记录。")
            return finish(builder)
        }

        // Newline-delimited GeoJSON: one feature or geometry object per line.
        let lines = trimmed.components(separatedBy: .newlines).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard lines.count > 1 else {
            if let data = trimmed.data(using: .utf8) {
                _ = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
            }
            return nil
        }
        var builder = Builder()
        var parsedLines = 0
        for line in lines {
            guard let data = line.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) as? [String: Any] else { continue }
            if let partial = parse(object: object, builder: &builder) {
                append(partial, to: &builder)
                parsedLines += 1
            }
        }
        guard parsedLines > 1 else { return nil }
        builder.warnings.append("按行读取了 \(parsedLines) 条 GeoJSON 记录。")
        return finish(builder)
    }

    private static func append(_ incoming: [GeoJSONFeature], to builder: inout Builder) {
        let start = builder.features.count
        for (offset, feature) in incoming.enumerated() {
            let ordinal = start + offset + 1
            var title = feature.title
            if title == "要素 \(feature.id + 1)" {
                title = "要素 \(ordinal)"
            } else if title == "几何图形" {
                title = "几何图形 \(ordinal)"
            }
            builder.features.append(GeoJSONFeature(
                id: start + offset,
                title: title,
                kind: feature.kind,
                properties: feature.properties,
                geometry: feature.geometry,
                coordinateCount: feature.coordinateCount
            ))
        }
    }

    private static func parse(object: [String: Any]) -> GeoJSONPreview? {
        var builder = Builder()
        guard let partial = parse(object: object, builder: &builder) else { return nil }
        builder.features = partial
        return finish(builder)
    }

    private static func finish(_ builder: Builder) -> GeoJSONPreview {
        var types: [GeoJSONTypeCount] = []
        for (kind, count) in builder.counts {
            types.append(GeoJSONTypeCount(kind: kind, count: count))
        }
        types.sort { lhs, rhs in
            if lhs.count == rhs.count { return lhs.kind < rhs.kind }
            return lhs.count > rhs.count
        }
        return GeoJSONPreview(
            name: builder.features.first?.title,
            features: builder.features,
            bounds: builder.bounds,
            typeCounts: types,
            crs: "WGS 84",
            warnings: builder.warnings
        )
    }

    private static func parse(object: [String: Any], builder: inout Builder) -> [GeoJSONFeature]? {
        guard let type = object["type"] as? String else { return nil }
        switch type {
        case "FeatureCollection":
            guard let rawFeatures = object["features"] as? [Any] else {
                builder.warnings.append("FeatureCollection 里没有 features 数组。")
                return []
            }
            var features: [GeoJSONFeature] = []
            for (index, raw) in rawFeatures.enumerated() {
                guard let dictionary = raw as? [String: Any] else { continue }
                if let feature = parseFeature(dictionary, index: index, builder: &builder) {
                    features.append(feature)
                }
            }
            return features
        case "Feature":
            if let feature = parseFeature(object, index: 0, builder: &builder) { return [feature] }
            return []
        case "Point", "MultiPoint", "LineString", "MultiLineString", "Polygon", "MultiPolygon", "GeometryCollection":
            let geometry = parseGeometry(object, builder: &builder)
            if let geometry { builder.include(geometry) }
            let feature = GeoJSONFeature(
                id: 0,
                title: builder.features.isEmpty ? "几何图形" : "几何图形 \(builder.features.count + 1)",
                kind: geometry?.kindName ?? "未知几何",
                properties: [],
                geometry: geometry,
                coordinateCount: geometry?.coordinateCount ?? 0
            )
            return [feature]
        default:
            builder.warnings.append("未识别的 GeoJSON 类型：\(type)")
            return nil
        }
    }

    private static func parseFeature(_ object: [String: Any], index: Int, builder: inout Builder) -> GeoJSONFeature? {
        let propertiesDictionary = object["properties"] as? [String: Any] ?? [:]
        let geometry: GeoJSONGeometry?
        if let rawGeometry = object["geometry"] as? [String: Any] {
            geometry = parseGeometry(rawGeometry, builder: &builder)
        } else {
            geometry = nil
            builder.warnings.append("要素 \(index + 1) 没有几何对象。")
        }
        if let geometry { builder.include(geometry) }

        let titleKeys = ["name", "Name", "NAME", "title", "Title", "TITLE", "label", "LABEL", "id", "ID"]
        var title: String?
        for key in titleKeys {
            if let raw = propertiesDictionary[key], let text = plainString(raw), !text.isEmpty {
                title = text
                break
            }
        }
        if title == nil, let identifier = object["id"], let text = plainString(identifier) {
            title = text
        }
        let properties = propertiesDictionary.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            .enumerated()
            .map { offset, key in
                GeoProperty(id: offset, key: key, value: formatted(propertiesDictionary[key] ?? NSNull()))
            }
        return GeoJSONFeature(
            id: index,
            title: title ?? "要素 \(index + 1)",
            kind: geometry?.kindName ?? "Geometry · null",
            properties: properties,
            geometry: geometry,
            coordinateCount: geometry?.coordinateCount ?? 0
        )
    }

    private static func parseGeometry(_ object: [String: Any], builder: inout Builder, depth: Int = 0) -> GeoJSONGeometry? {
        guard depth < 12, let type = object["type"] as? String else { return nil }
        let coordinates = object["coordinates"]
        switch type {
        case "Point":
            guard let position = parsePosition(coordinates) else { return nil }
            return .point(position)
        case "MultiPoint":
            guard let array = coordinates as? [Any] else { return nil }
            let points = array.compactMap(parsePosition)
            return points.isEmpty ? nil : .multiPoint(points)
        case "LineString":
            guard let line = parseLine(coordinates), !line.isEmpty else { return nil }
            return .line(line)
        case "MultiLineString":
            guard let array = coordinates as? [Any] else { return nil }
            let lines = array.compactMap(parseLine).filter { !$0.isEmpty }
            return lines.isEmpty ? nil : .multiLine(lines)
        case "Polygon":
            guard let polygon = parsePolygon(coordinates), !polygon.isEmpty else { return nil }
            return .polygon(polygon)
        case "MultiPolygon":
            guard let array = coordinates as? [Any] else { return nil }
            let polygons = array.compactMap(parsePolygon).filter { !$0.isEmpty }
            return polygons.isEmpty ? nil : .multiPolygon(polygons)
        case "GeometryCollection":
            guard let raw = object["geometries"] as? [Any] else { return nil }
            let geometries = raw.compactMap { value -> GeoJSONGeometry? in
                guard let dictionary = value as? [String: Any] else { return nil }
                return parseGeometry(dictionary, builder: &builder, depth: depth + 1)
            }
            return geometries.isEmpty ? nil : .collection(geometries)
        default:
            builder.warnings.append("暂不支持的几何类型：\(type)")
            return nil
        }
    }

    private static func number(_ value: Any?) -> Double? {
        if let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() {
            return number.doubleValue
        }
        if let double = value as? Double { return double }
        if let int = value as? Int { return Double(int) }
        return nil
    }

    private static func parsePosition(_ value: Any?) -> GeoCoordinate? {
        guard let array = value as? [Any], array.count >= 2,
              let longitude = number(array[0]), let latitude = number(array[1]) else { return nil }
        return GeoCoordinate(longitude: longitude, latitude: latitude)
    }

    private static func parseLine(_ value: Any?) -> [GeoCoordinate]? {
        guard let array = value as? [Any] else { return nil }
        let positions = array.compactMap(parsePosition)
        guard positions.count == array.count else { return nil }
        return positions
    }

    private static func parsePolygon(_ value: Any?) -> [[GeoCoordinate]]? {
        guard let array = value as? [Any] else { return nil }
        let rings = array.compactMap(parseLine).filter { $0.count >= 2 }
        return rings.isEmpty ? nil : rings
    }

    private static func plainString(_ value: Any) -> String? {
        if let string = value as? String { return string }
        if let number = value as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() { return number.boolValue ? "true" : "false" }
            let double = number.doubleValue
            if double.rounded() == double, abs(double) < 1e15 { return String(Int64(double)) }
            return number.stringValue
        }
        return nil
    }

    private static func formatted(_ value: Any) -> String {
        if value is NSNull { return "null" }
        if let string = value as? String { return truncate(string) }
        if let number = value as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() { return number.boolValue ? "true" : "false" }
            if let plain = plainString(number) { return plain }
            return number.stringValue
        }
        if let array = value as? [Any] {
            let parts = array.prefix(12).map(formatted)
            return truncate("[" + parts.joined(separator: ", ") + (array.count > 12 ? ", …]" : "]"))
        }
        if let dictionary = value as? [String: Any] {
            if let data = try? JSONSerialization.data(withJSONObject: dictionary, options: [.sortedKeys, .withoutEscapingSlashes]),
               let string = String(data: data, encoding: .utf8) {
                return truncate(string)
            }
        }
        return truncate(String(describing: value))
    }

    private static func truncate(_ value: String) -> String {
        value.count > 360 ? String(value.prefix(360)) + "…" : value
    }
}
