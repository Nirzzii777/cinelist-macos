import AppKit
import CineCore

enum PosterArt {
    static func generate(into directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let movies = SeedData.demo().movies
        for (i, movie) in movies.enumerated() where movie.poster != nil {
            let image = NSImage(size: NSSize(width: 600, height: 900))
            image.lockFocus()
            let colors: [(UInt32, UInt32, UInt32)] = [
                (0x101F2E, 0x456D80, 0xE4C7A4), (0x243A3E, 0x6D8B81, 0xE8D5B4), (0x12232F, 0x3F5963, 0xF0D9A6),
                (0x9B5470, 0xE5B8AA, 0xF8E1BE), (0x173F39, 0x558669, 0xE7C85D), (0x131719, 0x5C4630, 0xE3B670),
                (0x164D53, 0x64A895, 0xECE0B0), (0x102323, 0x456857, 0xD5DAC4), (0x271C31, 0xA04C36, 0xF3C87E),
                (0x183F61, 0x5AA0A6, 0xD3E6CB), (0x40301E, 0xAA7847, 0xE3C58B), (0x25204E, 0x73649D, 0xEDCB7D)
            ]
            let c = colors[i % colors.count]
            let top = color(c.0), bottom = color(c.1), ink = color(c.2)
            NSGradient(starting: bottom, ending: top)!.draw(in: NSRect(x: 0, y: 0, width: 600, height: 900), angle: 90)
            // Deterministic original geometric artwork; no external poster assets.
            switch i % 8 {
            case 0, 2:
                var state: UInt64 = UInt64(i + 13)
                for _ in 0..<120 {
                    state = state &* 6364136223846793005 &+ 1; let x = Double(state % 600)
                    state = state &* 6364136223846793005 &+ 1; let y = Double(state % 900)
                    ink.withAlphaComponent(CGFloat(0.2 + Double(state % 60) / 100)).setFill()
                    NSBezierPath(ovalIn: NSRect(x: x, y: y, width: 1.5, height: 1.5)).fill()
                }
                let ring = NSBezierPath(ovalIn: NSRect(x: 90, y: 290, width: 420, height: 420)); ring.lineWidth = 3; ink.withAlphaComponent(0.8).setStroke(); ring.stroke()
                let inner = NSBezierPath(ovalIn: NSRect(x: 124, y: 324, width: 352, height: 352)); inner.lineWidth = 1; inner.stroke()
                top.withAlphaComponent(0.9).setFill(); NSBezierPath(ovalIn: NSRect(x: 142, y: 342, width: 316, height: 316)).fill()
                let beam = NSBezierPath(); beam.move(to: NSPoint(x: 0, y: 435)); beam.curve(to: NSPoint(x: 600, y: 590), controlPoint1: NSPoint(x: 200, y: 570), controlPoint2: NSPoint(x: 460, y: 480)); beam.lineWidth = 6; ink.withAlphaComponent(0.75).setStroke(); beam.stroke()
            case 1:
                top.withAlphaComponent(0.75).setFill(); let p = NSBezierPath(); p.move(to: NSPoint(x: 180, y: 320)); p.curve(to: NSPoint(x: 330, y: 740), controlPoint1: NSPoint(x: 80, y: 620), controlPoint2: NSPoint(x: 120, y: 710)); p.curve(to: NSPoint(x: 180, y: 320), controlPoint1: NSPoint(x: 460, y: 480), controlPoint2: NSPoint(x: 310, y: 310)); p.fill()
                ink.withAlphaComponent(0.3).setFill(); NSBezierPath(rect: NSRect(x: 0, y: 260, width: 600, height: 10)).fill()
            case 3:
                ink.withAlphaComponent(0.6).setFill(); NSBezierPath(rect: NSRect(x: 82, y: 285, width: 436, height: 340)).fill()
                let roof = NSBezierPath(); roof.move(to: NSPoint(x: 55, y: 625)); roof.line(to: NSPoint(x: 300, y: 735)); roof.line(to: NSPoint(x: 545, y: 625)); roof.close(); roof.fill()
                for row in 0..<4 { for column in 0..<6 { top.withAlphaComponent(0.7).setFill(); NSBezierPath(roundedRect: NSRect(x: 110 + column * 65, y: 320 + row * 72, width: 28, height: 46), xRadius: 13, yRadius: 13).fill() } }
                top.setFill(); NSBezierPath(roundedRect: NSRect(x: 263, y: 285, width: 74, height: 95), xRadius: 35, yRadius: 35).fill()
            case 4:
                ink.withAlphaComponent(0.8).setFill(); NSBezierPath(ovalIn: NSRect(x: 130, y: 380, width: 340, height: 340)).fill()
                bottom.withAlphaComponent(0.8).setFill(); NSBezierPath(ovalIn: NSRect(x: 95, y: 350, width: 330, height: 340)).fill()
                for k in 0..<12 { let x = CGFloat(k * 55); top.withAlphaComponent(0.5).setFill(); NSBezierPath(rect: NSRect(x: x, y: 260, width: 2, height: CGFloat(250 + (k % 3) * 40))).fill() }
            case 5:
                ink.withAlphaComponent(0.8).setFill(); NSBezierPath(ovalIn: NSRect(x: 78, y: 340, width: 445, height: 210)).fill()
                top.setFill(); NSBezierPath(ovalIn: NSRect(x: 99, y: 358, width: 405, height: 174)).fill()
                let stick = NSBezierPath(); stick.move(to: NSPoint(x: 145, y: 675)); stick.line(to: NSPoint(x: 420, y: 450)); stick.lineWidth = 13; ink.setStroke(); stick.stroke()
                let stick2 = NSBezierPath(); stick2.move(to: NSPoint(x: 445, y: 700)); stick2.line(to: NSPoint(x: 200, y: 450)); stick2.lineWidth = 13; stick2.stroke()
            case 6:
                ink.withAlphaComponent(0.8).setFill(); NSBezierPath(ovalIn: NSRect(x: 190, y: 535, width: 220, height: 220)).fill()
                for k in 0..<5 { let y = CGFloat(280 + k * 55); let p = NSBezierPath(); p.move(to: NSPoint(x: 0, y: y)); p.curve(to: NSPoint(x: 600, y: y + 40), controlPoint1: NSPoint(x: 210, y: y + 110), controlPoint2: NSPoint(x: 430, y: y - 90)); p.line(to: NSPoint(x: 600, y: 200)); p.line(to: NSPoint(x: 0, y: 200)); p.close(); color(k % 2 == 0 ? c.0 : c.1).withAlphaComponent(0.85).setFill(); p.fill() }
            default:
                for k in 0..<9 { let rect = NSRect(x: 55 + k * 25, y: 280 + k * 24, width: 480 - k * 50, height: 440 - k * 48); ink.withAlphaComponent(0.65).setStroke(); let p = NSBezierPath(rect: rect); p.lineWidth = 2; p.stroke() }
            }
            NSGradient(starting: top.withAlphaComponent(0.96), ending: top.withAlphaComponent(0))!.draw(in: NSRect(x: 0, y: 0, width: 600, height: 330), angle: 90)
            draw("C I N E L I S T   /   A R C H I V E   E D I T I O N", rect: NSRect(x: 35, y: 838, width: 530, height: 24), font: .systemFont(ofSize: 10, weight: .medium), color: ink.withAlphaComponent(0.8))
            draw(movie.title.uppercased(), rect: NSRect(x: 30, y: 100, width: 540, height: 140), font: NSFont(name: "Georgia", size: movie.title.count > 26 ? 30 : 39) ?? .systemFont(ofSize: 36), color: ink)
            draw("\(movie.year ?? 0)   ·   \(movie.directors.first?.name ?? "")", rect: NSRect(x: 40, y: 63, width: 520, height: 25), font: .systemFont(ofSize: 12, weight: .regular), color: ink.withAlphaComponent(0.7))
            image.unlockFocus()
            guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff), let data = rep.representation(using: .png, properties: [:]) else { continue }
            try data.write(to: directory.appendingPathComponent("seed-\(i + 1).png"))
        }
        let icon = NSImage(size: NSSize(width: 1024, height: 1024)); icon.lockFocus()
        color(0x181B20).setFill(); NSBezierPath(roundedRect: NSRect(x: 50, y: 50, width: 924, height: 924), xRadius: 210, yRadius: 210).fill()
        let amber = color(0xDBB16D)
        amber.setStroke(); let frame = NSBezierPath(roundedRect: NSRect(x: 260, y: 240, width: 504, height: 544), xRadius: 55, yRadius: 55); frame.lineWidth = 34; frame.stroke()
        amber.setFill()
        for y in [300, 410, 520, 630] { for x in [280, 687] { NSBezierPath(roundedRect: NSRect(x: x, y: y, width: 55, height: 60), xRadius: 8, yRadius: 8).fill() } }
        let play = NSBezierPath(); play.move(to: NSPoint(x: 455, y: 395)); play.line(to: NSPoint(x: 455, y: 640)); play.line(to: NSPoint(x: 620, y: 518)); play.close(); play.fill()
        icon.unlockFocus()
        let rep = NSBitmapImageRep(data: icon.tiffRepresentation!)!
        try rep.representation(using: .png, properties: [:])!.write(to: directory.appendingPathComponent("AppIcon.png"))
    }
    private static func color(_ n: UInt32) -> NSColor { NSColor(srgbRed: CGFloat((n >> 16) & 255) / 255, green: CGFloat((n >> 8) & 255) / 255, blue: CGFloat(n & 255) / 255, alpha: 1) }
    private static func draw(_ text: String, rect: NSRect, font: NSFont, color: NSColor) { let p = NSMutableParagraphStyle(); p.alignment = .center; p.lineBreakMode = .byWordWrapping; (text as NSString).draw(in: rect, withAttributes: [.font: font, .foregroundColor: color, .paragraphStyle: p]) }
}
