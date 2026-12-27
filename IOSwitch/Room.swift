import SwiftUI

extension Color {
    init(rgb: UInt32) {
        self.init(red: Double(rgb >> 16) / 255,
                  green: Double((rgb >> 8) & 255) / 255,
                  blue: Double(rgb & 255) / 255)
    }

    static let night = Color(rgb: 0x101422)
    static let panel = Color(rgb: 0x1D2335)
    static let secondaryButton = Color(rgb: 0x30384E)
    static let subtitle = Color(rgb: 0xB0BAD1)
    static let gold = Color(rgb: 0xFFD17D)
    static let mint = Color(rgb: 0x8AE6CD)
}

/// A small night scene reflecting the last two commands, never a sensor reading.
struct Room: View {
    var ceiling: Bool
    var desk: Bool

    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 360, y: size.height / 170)
            func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ color: UInt32, _ r: CGFloat = 0) {
                let shape = Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r)
                context.fill(shape, with: .color(Color(rgb: color)))
            }
            func oval(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ color: UInt32) {
                context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: w, height: h)), with: .color(Color(rgb: color)))
            }
            func path(_ points: [(CGFloat, CGFloat)]) -> Path {
                Path { p in
                    for (i, pair) in points.enumerated() {
                        let point = CGPoint(x: pair.0, y: pair.1)
                        if i == 0 { p.move(to: point) } else { p.addLine(to: point) }
                    }
                }
            }
            func shape(_ points: [(CGFloat, CGFloat)], _ color: UInt32) {
                context.fill(path(points), with: .color(Color(rgb: color)))
            }
            func glow(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat, _ color: Color) {
                context.fill(Path(CGRect(x: 0, y: 0, width: 360, height: 170)),
                             with: .radialGradient(Gradient(colors: [color, .clear]),
                                                   center: CGPoint(x: x, y: y), startRadius: 0, endRadius: radius))
            }
            func beam(_ points: [(CGFloat, CGFloat)], _ color: Color, _ y: CGFloat) {
                context.fill(path(points), with: .linearGradient(Gradient(colors: [color, color.opacity(0.06)]),
                                                               startPoint: CGPoint(x: 0, y: y),
                                                               endPoint: CGPoint(x: 0, y: 146)))
            }

            rect(0, 0, 360, 170, 0x272E49)
            glow(185, 65, 160, Color(rgb: 0x4E5480))
            // Window, moon and city.
            rect(114, 12, 128, 104, 0x1B203B, 8)
            context.fill(Path(roundedRect: CGRect(x: 120, y: 18, width: 116, height: 92), cornerRadius: 4),
                         with: .linearGradient(Gradient(colors: [Color(rgb: 0x3B488B), Color(rgb: 0xB297CA)]),
                                               startPoint: CGPoint(x: 0, y: 18), endPoint: CGPoint(x: 0, y: 110)))
            oval(194, 29, 21, 21, 0xFFF1C5)
            oval(200, 25, 19, 19, 0x514F91)
            for (x, y) in [(130, 33), (144, 51), (167, 29), (224, 42), (191, 62), (155, 66), (216, 59)] {
                oval(CGFloat(x), CGFloat(y), 2, 2, 0xF2EDFF)
            }
            rect(152, 36, 1, 9, 0xF2EDFF)
            rect(148, 40, 9, 1, 0xF2EDFF)
            for (i, top) in [80, 89, 74, 83, 92, 70, 82].enumerated() {
                let x = CGFloat(120 + 16 * i)
                rect(x, CGFloat(top), i == 6 ? 20 : 16, CGFloat(110 - top), i % 2 == 0 ? 0x444975 : 0x343B65)
                rect(x + 4, CGFloat(top + 5), 3, 4, 0xE8BD98)
                rect(x + 9, CGFloat(top + 12), 3, 4, 0x9D94BB)
            }
            rect(176, 14, 4, 99, 0x222940)
            rect(119, 65, 119, 3, 0x222940)
            rect(109, 113, 138, 5, 0x555F82, 2)
            rect(0, 146, 360, 24, 0x1A1F34)
            rect(0, 146, 360, 5, 0x5A5160)

            // Pendant lamp and a plant.
            if ceiling {
                glow(64, 63, 106, Color.gold.opacity(0.49))
                beam([(43, 59), (84, 59), (137, 146), (-10, 146)], .gold.opacity(0.40), 55)
                glow(62, 146, 80, Color.gold.opacity(0.28))
            }
            rect(62, 0, 3, 40, 0x151B31)
            rect(57, 30, 13, 13, 0x323653, 4)
            oval(56, 52, 15, 16, ceiling ? 0xFFF6C4 : 0x737691)
            shape([(37, 59), (49, 37), (78, 37), (90, 59)], ceiling ? 0xFDB85D : 0xA47554)
            rect(37, 57, 53, 4, ceiling ? 0xFFDE8D : 0xC19268, 2)
            for (dx, dy) in [(-26, -17), (-17, -35), (3, -43), (21, -33), (26, -14)] {
                let base = CGPoint(x: 67, y: 126)
                let end = CGPoint(x: 67 + dx, y: 126 + dy)
                var leaf = Path()
                leaf.move(to: base)
                leaf.addQuadCurve(to: end, control: CGPoint(x: end.x - 10, y: 115))
                leaf.addQuadCurve(to: base, control: CGPoint(x: end.x + 10, y: 114))
                context.fill(leaf, with: .color(Color(rgb: dx > 0 ? 0x69B099 : 0x41857F)))
            }
            shape([(49, 122), (85, 122), (80, 146), (54, 146)], 0xBF7564)
            rect(47, 121, 40, 6, 0xEEA482, 2)

            // Desk, books, cup and adjustable lamp.
            rect(166, 139, 161, 31, 0x191E32, 3)
            rect(179, 148, 62, 20, 0x363651, 2)
            rect(204, 153, 12, 3, 0x878298, 1)
            rect(152, 137, 190, 7, 0x896363, 3)
            rect(184, 128, 48, 9, 0xA87770, 2)
            rect(188, 130, 44, 5, 0xE4C8A7, 1)
            rect(191, 121, 37, 7, 0x657CB3, 2)
            oval(261, 122, 12, 11, 0xC4B7CE)
            oval(264, 124, 6, 6, 0x414466)
            rect(247, 118, 18, 19, 0xDACAE0, 4)
            if desk {
                glow(279, 99, 76, Color.mint.opacity(0.34))
                beam([(262, 88), (285, 97), (289, 137), (213, 137)], .mint.opacity(0.55), 88)
            }
            context.stroke(path([(304, 134), (320, 94), (285, 73), (278, 84)]),
                           with: .color(Color(rgb: 0x6CA8A0)), style: StrokeStyle(lineWidth: 5, lineJoin: .round))
            rect(287, 131, 35, 6, 0x6CA8A0, 3)
            oval(315, 89, 10, 10, 0xA5D5C0)
            oval(266, 86, 13, 13, desk ? 0xE5FFE2 : 0x676780)
            shape([(255, 86), (272, 72), (289, 80), (288, 101)], desk ? 0x83E1C7 : 0x50998F)
        }
        .aspectRatio(360.0 / 170, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .accessibilityHidden(true)
    }
}
