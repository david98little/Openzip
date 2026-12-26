import SwiftUI

struct FontFaceRendererView: View {
    let catalog: FontFaceCatalog
    let density: PreviewDensity
    @Environment(\.colorScheme) private var colorScheme

    private var compact: Bool { density == .compact }

    var body: some View {
        ScrollView(.vertical) {
            LazyVStack(spacing: compact ? 8 : 12) {
                ForEach(catalog.faces) { face in
                    faceCard(face)
                }
            }
            .padding(.horizontal, compact ? 10 : 18)
            .padding(.vertical, compact ? 10 : 16)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func faceCard(_ face: FontFacePreview) -> some View {
        let shape = RoundedRectangle(cornerRadius: compact ? 13 : 17, style: .continuous)
        return VStack(alignment: .leading, spacing: compact ? 6 : 10) {
            Text("Openzip 0123 Aa Bb Cc")
                .font(.custom(face.postScriptName, size: compact ? 25 : 35))
                .foregroundStyle(Color.primary.opacity(0.92))
                .lineLimit(1)
                .minimumScaleFactor(0.62)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text("Openzip · 字体样张 · 0123456789")
                .font(.custom(face.postScriptName, size: compact ? 17 : 23))
                .foregroundStyle(Color.primary.opacity(0.75))
                .lineLimit(1)
                .minimumScaleFactor(0.62)
                .frame(maxWidth: .infinity, alignment: .leading)
            if !compact {
                Rectangle()
                    .fill(RichTheme.hairline(colorScheme))
                    .frame(height: 0.7)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(face.displayName)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(Color.primary.opacity(0.86))
                            .lineLimit(1)
                        Text(face.familyName)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Text(face.postScriptName)
                        .font(.system(size: 10.2, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
        }
        .padding(.horizontal, compact ? 12 : 17)
        .padding(.vertical, compact ? 11 : 15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            shape.fill(
                LinearGradient(
                    colors: colorScheme == .dark
                        ? [Color.white.opacity(0.065), Color.white.opacity(0.025)]
                        : [Color.white.opacity(0.84), Color.white.opacity(0.54)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
        )
        .overlay(shape.strokeBorder(RichTheme.hairline(colorScheme), lineWidth: 0.8))
        .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.14 : 0.04), radius: 8, y: 3)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(face.displayName)，\(face.familyName)，\(face.postScriptName)")
    }
}
