// swift Scripts/Icon.swift <output directory>
// Coordinates use a 1024-square artboard, with y increasing upward.
import AppKit
import ImageIO
import UniformTypeIdentifiers

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
let space = CGColorSpace(name: CGColorSpace.sRGB)!
func rgb(_ hex: Int) -> CGColor {
    let channels = [16, 8, 0].map { CGFloat((hex >> $0) & 255) / 255 }
    return CGColor(colorSpace: space, components: channels + [1])!
}
func make(_ size: Int, _ filename: String) {
    let c = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                      space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    c.scaleBy(x: CGFloat(size)/1024, y: CGFloat(size)/1024)
    func gradient(_ colors: [Int], _ from: CGPoint, _ to: CGPoint) {
        let gradient = CGGradient(colorsSpace: space, colors: colors.map(rgb) as CFArray, locations: nil)!
        c.drawLinearGradient(gradient, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }
    gradient([0x292736, 0x101017, 0x08080D], CGPoint(x: 100, y: 960), CGPoint(x: 800, y: 0))
    let tile = CGMutablePath()
    tile.move(to: CGPoint(x: 512, y: 805))
    tile.addCurve(to: CGPoint(x: 878, y: 695), control1: CGPoint(x: 814, y: 805), control2: CGPoint(x: 855, y: 798))
    tile.addCurve(to: CGPoint(x: 878, y: 405), control1: CGPoint(x: 894, y: 625), control2: CGPoint(x: 894, y: 475))
    tile.addCurve(to: CGPoint(x: 630, y: 298), control1: CGPoint(x: 856, y: 303), control2: CGPoint(x: 788, y: 298))
    tile.addLine(to: CGPoint(x: 542, y: 210))
    tile.addQuadCurve(to: CGPoint(x: 482, y: 210), control: CGPoint(x: 512, y: 180))
    tile.addLine(to: CGPoint(x: 394, y: 298))
    tile.addCurve(to: CGPoint(x: 146, y: 405), control1: CGPoint(x: 236, y: 298), control2: CGPoint(x: 168, y: 303))
    tile.addCurve(to: CGPoint(x: 146, y: 695), control1: CGPoint(x: 130, y: 475), control2: CGPoint(x: 130, y: 625))
    tile.addCurve(to: CGPoint(x: 512, y: 805), control1: CGPoint(x: 169, y: 798), control2: CGPoint(x: 210, y: 805))
    tile.closeSubpath()
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -25), blur: 66, color: rgb(0xF32146).copy(alpha: 0.27))
    c.addPath(tile)
    c.setFillColor(rgb(0xEB1234))
    c.fillPath()
    c.restoreGState()
    c.saveGState()
    c.addPath(tile)
    c.clip()
    gradient([0xFF6649, 0xFF253D, 0xCB0445], CGPoint(x: 260, y: 830), CGPoint(x: 710, y: 235))
    c.restoreGState()
    let play = CGMutablePath()
    play.move(to: CGPoint(x: 407, y: 668))
    play.addQuadCurve(to: CGPoint(x: 449, y: 694), control: CGPoint(x: 407, y: 716))
    play.addLine(to: CGPoint(x: 665, y: 574))
    play.addQuadCurve(to: CGPoint(x: 665, y: 526), control: CGPoint(x: 709, y: 550))
    play.addLine(to: CGPoint(x: 449, y: 406))
    play.addQuadCurve(to: CGPoint(x: 407, y: 432), control: CGPoint(x: 407, y: 384))
    play.closeSubpath()
    c.addPath(play)
    c.setFillColor(rgb(0xFFFFFF))
    c.fillPath()
    let url = folder.appendingPathComponent(filename + ".png")
    let image = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(image, c.makeImage()!, nil)
    precondition(CGImageDestinationFinalize(image))
}
make(1024, "Playdrop")
make(180, "Icon60@3x")
make(120, "Icon60@2x")
make(87, "Icon29@3x")
make(58, "Icon29@2x")
make(120, "Icon40@3x")
make(80, "Icon40@2x")
