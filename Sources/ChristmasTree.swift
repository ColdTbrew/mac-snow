import AppKit
import QuartzCore

enum ChristmasTree {
    static let size = CGSize(width: 46, height: 64)
    private static let image: CGImage? = {
        guard let c = CGContext(data: nil, width: 184, height: 256, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.scaleBy(x: 4, y: 4)
        c.translateBy(x: 23, y: 0)
        func color(_ rgb: Int, _ alpha: CGFloat = 1) -> CGColor {
            CGColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
                    blue: CGFloat(rgb & 255) / 255, alpha: alpha)
        }
        func dot(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ rgb: Int) {
            c.setFillColor(color(rgb))
            c.fillEllipse(in: CGRect(x: x-r, y: y-r, width: 2*r, height: 2*r))
        }
        c.setFillColor(color(0x7C4532))
        c.fill(CGRect(x: -3.2, y: 0, width: 6.4, height: 13))
        c.setFillColor(color(0xBB7646))
        c.fill(CGRect(x: -2, y: 0, width: 1.8, height: 11))
        c.setFillColor(color(0xE1F5FF))
        c.fillEllipse(in: CGRect(x: -8, y: 0, width: 16, height: 3))
        func tier(_ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ green: Int) {
            let p = CGMutablePath()
            p.move(to: CGPoint(x: 0, y: y+h))
            p.addQuadCurve(to: CGPoint(x: -w, y: y+3), control: CGPoint(x: -w*0.45, y: y+9))
            for i in 0..<5 {
                let x = -w + CGFloat(i) * w * 0.4
                let dy = abs(CGFloat(i)-2) * 0.6
                p.addQuadCurve(to: CGPoint(x: x+w*0.4, y: y+2+dy), control: CGPoint(x: x+w*0.18, y: y-3+dy))
            }
            p.addQuadCurve(to: CGPoint(x: 0, y: y+h), control: CGPoint(x: w*0.45, y: y+9))
            p.closeSubpath()
            c.saveGState()
            c.addPath(p); c.clip()
            let colors = [color(0x06463F), color(green), color(0x063D37)] as CFArray
            let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: [0,0.42,1])!
            c.drawLinearGradient(gradient, start: CGPoint(x: -w,y: y), end: CGPoint(x: w,y: y+4), options: [.drawsBeforeStartLocation,.drawsAfterEndLocation])
            c.addPath(p); c.setStrokeColor(color(0xEEFBFF)); c.setLineWidth(3.5); c.strokePath()
            c.restoreGState()
            c.setStrokeColor(color(0xFFDA78)); c.setLineWidth(0.85)
            c.move(to: CGPoint(x: -w*0.65, y: y+9))
            c.addQuadCurve(to: CGPoint(x: w*0.7,y: y+7), control: CGPoint(x: 0,y: y+1.5))
            c.strokePath()
        }
        tier(6, 22, 29, 0x09815E)
        tier(19, 17, 26, 0x10A276)
        tier(32, 12.8, 23, 0x21B988)
        let ornaments: [(CGFloat,CGFloat,Int)] = [
            (-14,14,0xFF495B),(-7,11.8,0xFFCF50),(1,11,0xF64158),(10,12,0x78DFFF),(15,14,0xFFDA59),
            (-10,26.5,0xFFCE45),(-3,24.5,0x8AEAFF),(5,24.5,0xFF4556),(11,26,0xFFCF50),
            (-7,39.5,0xFF4860),(0,37.5,0xFFDE55),(7,39,0x81EDFF),(0,46,0xFF5166)
        ]
        for (x,y,rgb) in ornaments {
            dot(x,y-0.4,2.05,0x084C48)
            dot(x,y,1.85,rgb)
            dot(x-0.55,y+0.6,0.62,0xFFFCE9)
        }
        let star = CGMutablePath()
        for i in 0..<10 {
            let angle = CGFloat.pi * (0.5 + CGFloat(i) / 5)
            let r: CGFloat = i.isMultiple(of: 2) ? 6.6 : 3.1
            let pt = CGPoint(x: cos(angle)*r, y: 56+sin(angle)*r)
            if i == 0 { star.move(to: pt) } else { star.addLine(to: pt) }
        }
        star.closeSubpath()
        c.setShadow(offset: .zero, blur: 8, color: color(0xFFCE47, 0.9))
        c.addPath(star); c.setFillColor(color(0xFFCF32)); c.setStrokeColor(color(0xFFF6B2))
        c.setLineWidth(0.9); c.drawPath(using: .fillStroke)
        dot(-0.7,57,1.4,0xFFFAAB)
        return c.makeImage()
    }()

    static func makeLayer() -> CALayer {
        let layer = CALayer()
        layer.contents = image
        layer.bounds = CGRect(origin: .zero, size: size)
        layer.anchorPoint = CGPoint(x: 0.5, y: 0)
        layer.isHidden = true
        return layer
    }
}
