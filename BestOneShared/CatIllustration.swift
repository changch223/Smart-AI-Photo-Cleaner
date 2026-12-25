//
//  CatIllustration.swift
//  Free Photo CleanUp APP
//
//  見本と共有カードで使う猫のイラスト（ユーザーの写真は使わない）
//

import SwiftUI

struct CatIllustration: View {
    var awake = true

    var body: some View {
        Canvas { ctx, size in
            let s = max(size.width, size.height) / 300
            ctx.translateBy(x: (size.width - 300 * s) / 2, y: (size.height - 300 * s) / 2)
            ctx.scaleBy(x: s, y: s)

            func rgb(_ h: UInt32) -> GraphicsContext.Shading {
                .color(Color(red: Double(h >> 16 & 255) / 255, green: Double(h >> 8 & 255) / 255, blue: Double(h & 255) / 255))
            }
            func oval(_ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat, _ c: UInt32) {
                ctx.fill(Path(ellipseIn: CGRect(x: x - rx, y: y - ry, width: rx * 2, height: ry * 2)), with: rgb(c))
            }
            func poly(_ pts: [(CGFloat, CGFloat)], _ c: UInt32) {
                var p = Path()
                p.addLines(pts.map { CGPoint(x: $0.0, y: $0.1) })
                p.closeSubpath()
                ctx.fill(p, with: rgb(c))
            }
            func curve(_ a: (CGFloat, CGFloat), _ m: (CGFloat, CGFloat), _ b: (CGFloat, CGFloat), _ w: CGFloat, _ c: UInt32) {
                var p = Path()
                p.move(to: CGPoint(x: a.0, y: a.1))
                p.addQuadCurve(to: CGPoint(x: b.0, y: b.1), control: CGPoint(x: m.0, y: m.1))
                ctx.stroke(p, with: rgb(c), style: StrokeStyle(lineWidth: w, lineCap: .round))
            }

            ctx.fill(Path(CGRect(x: 0, y: 0, width: 300, height: 300)), with: rgb(0xFFD9A0))
            ctx.fill(Path(CGRect(x: 0, y: 205, width: 300, height: 95)), with: rgb(0x3E9C8F))
            ctx.fill(Path(CGRect(x: 0, y: 205, width: 300, height: 14)), with: rgb(0x5CB8AA))
            oval(242, 62, 34, 34, 0xFFF1CF)

            var body = Path()
            body.move(to: CGPoint(x: 80, y: 262))
            body.addQuadCurve(to: CGPoint(x: 150, y: 166), control: CGPoint(x: 72, y: 170))
            body.addQuadCurve(to: CGPoint(x: 220, y: 262), control: CGPoint(x: 228, y: 170))
            body.closeSubpath()
            ctx.fill(body, with: rgb(0xE8822E))

            poly([(92, 118), (96, 56), (138, 86)], 0xE8822E)
            poly([(208, 118), (204, 56), (162, 86)], 0xE8822E)
            poly([(103, 96), (105, 72), (123, 86)], 0xFFC2A8)
            poly([(197, 96), (195, 72), (177, 86)], 0xFFC2A8)
            oval(150, 130, 65, 54, 0xF2923D)
            curve((150, 80), (150, 88), (150, 98), 7, 0xC9661B)
            curve((132, 82), (134, 90), (136, 97), 7, 0xC9661B)
            curve((168, 82), (166, 90), (164, 97), 7, 0xC9661B)
            oval(150, 152, 27, 19, 0xFFF0DC)
            for x: CGFloat in [124, 176] {
                if awake {
                    oval(x, 127, 7.5, 7.5, 0x2A1C18)
                    oval(x + 2, 125, 2.5, 2.5, 0xFFFFFF)
                } else {
                    curve((x - 9, 127), (x, 137), (x + 9, 127), 4, 0x2A1C18)
                }
            }
            poly([(144, 143), (156, 143), (150, 150)], 0xB34A3C)
            curve((150, 150), (143, 160), (136, 153), 3, 0x2A1C18)
            curve((150, 150), (157, 160), (164, 153), 3, 0x2A1C18)
            oval(124, 258, 19, 11, 0xFFF0DC)
            oval(176, 258, 19, 11, 0xFFF0DC)
        }
        .accessibilityHidden(true)
    }
}
