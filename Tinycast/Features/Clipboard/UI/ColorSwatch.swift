import SwiftUI

/// The one place a colour is drawn, over the checkerboard that makes its alpha visible.
struct ColorSwatch: View {
    @Environment(\.metrics) private var metrics
    let color: ColorValue
    var cornerRadius: CGFloat?

    /// A colour is content, not chrome, so it carries the same hairline a thumbnail does.
    var body: some View {
        let shape = RoundedRectangle(
            cornerRadius: cornerRadius ?? metrics.radius.thumbnail, style: .continuous)
        shape
            .fill(Theme.Colors.controlSurface)
            .overlay {
                if color.hasAlpha {
                    CheckerboardPattern()
                        .fill(Theme.Colors.checkerDark, style: FillStyle(eoFill: true))
                        .background(Theme.Colors.checkerLight)
                        .clipShape(shape)
                }
            }
            .overlay { shape.fill(color.swiftUIColor) }
            .overlay { shape.strokeBorder(Theme.Colors.cardStroke, lineWidth: 1) }
            // A swatch renders no text at all, so VoiceOver would otherwise reach nothing.
            .accessibilityElement()
            .accessibilityLabel(ColorFormat.primary(for: color).string(for: color))
    }
}

private struct CheckerboardPattern: Shape {
    private static let cell: CGFloat = 5

    // Even-odd fill cancels the overlaps, so one stripe per pair replaces a path per square.
    func path(in rect: CGRect) -> Path {
        var path = Path()
        for x in stride(from: rect.minX, to: rect.maxX, by: 2 * Self.cell) {
            path.addRect(CGRect(x: x, y: rect.minY, width: Self.cell, height: rect.height))
        }
        for y in stride(from: rect.minY + Self.cell, to: rect.maxY, by: 2 * Self.cell) {
            path.addRect(CGRect(x: rect.minX, y: y, width: rect.width, height: Self.cell))
        }
        return path
    }
}

extension ColorValue {
    var swiftUIColor: Color {
        Color(.sRGB, red: red, green: green, blue: blue, opacity: alpha)
    }
}
