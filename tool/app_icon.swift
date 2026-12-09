import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let space = CGColorSpace(name: CGColorSpace.sRGB)!
func shade(_ rgb: UInt32, alpha: Double = 1) -> CGColor {
  CGColor(colorSpace: space, components: [
    CGFloat((rgb >> 16) & 255) / 255, CGFloat((rgb >> 8) & 255) / 255, CGFloat(rgb & 255) / 255, alpha,
  ])!
}
for size in [16, 32, 64, 128, 256, 512, 1024] {
  let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  ctx.scaleBy(x: Double(size) / 1024, y: Double(size) / 1024)
  let tile = CGPath(roundedRect: CGRect(x: 108, y: 108, width: 808, height: 808), cornerWidth: 174, cornerHeight: 174, transform: nil)
  ctx.setShadow(offset: CGSize(width: 0, height: -15), blur: 30, color: shade(0x153254, alpha: 0.29))
  ctx.setFillColor(shade(0x235fc1))
  ctx.addPath(tile)
  ctx.fillPath()
  ctx.setShadow(offset: .zero, blur: 0, color: nil)
  ctx.saveGState()
  ctx.addPath(tile); ctx.clip()
  let gradient = CGGradient(colorsSpace: space, colors: [shade(0x143964),shade(0x3474dc)] as CFArray, locations: [0,1])!
  ctx.drawLinearGradient(gradient,start: CGPoint(x: 126,y: 126),end: CGPoint(x: 844,y: 920),options: [.drawsBeforeStartLocation,.drawsAfterEndLocation])
  ctx.restoreGState()
  ctx.setStrokeColor(shade(0xe5efff, alpha: 0.48))
  ctx.setLineWidth(24)
  ctx.addPath(CGPath(roundedRect: CGRect(x: 240,y: 273,width: 544,height: 475),cornerWidth: 55,cornerHeight: 55,transform:nil))
  ctx.strokePath()
  ctx.setFillColor(shade(0xf6f9ff))
  ctx.addPath(CGPath(roundedRect: CGRect(x: 309,y: 343,width: 406,height: 334),cornerWidth: 32,cornerHeight: 32,transform:nil))
  ctx.fillPath()
  ctx.setFillColor(shade(0x366397))
  ctx.fill(CGRect(x: 341,y: 452,width: 342,height: 188))
  ctx.setFillColor(shade(0xa8bde3))
  let hills = CGMutablePath()
  hills.move(to: CGPoint(x: 341,y: 452))
  hills.addLines(between: [CGPoint(x: 341,y: 480),CGPoint(x: 461,y: 590),CGPoint(x: 538,y: 524),CGPoint(x: 597,y: 559),CGPoint(x: 683,y: 493),CGPoint(x: 683,y: 452)])
  hills.closeSubpath(); ctx.addPath(hills); ctx.fillPath()
  ctx.setFillColor(shade(0x235fc1))
  ctx.fillEllipse(in: CGRect(x: 340, y: 380, width: 35, height: 35))
  ctx.fill(CGRect(x: 391,y: 391,width: 107,height: 11))
  ctx.fill(CGRect(x: 575,y: 391,width: 108,height: 11))
  let url = root.appendingPathComponent("app_icon_\(size).png")
  let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
  CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
  guard CGImageDestinationFinalize(dest) else { fatalError("Icon write failed") }
}
