// Draws the app icon PNGs. Run from the repository root on a Mac:
//   swift tool/render_app_icon.swift
// Android 8 and newer draw the icon from ic_launcher_foreground.xml instead:
// change the shape there too.
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

func color(_ rgb: UInt32) -> CGColor {
  CGColor(
    srgbRed: CGFloat(rgb >> 16 & 0xFF) / 255, green: CGFloat(rgb >> 8 & 0xFF) / 255,
    blue: CGFloat(rgb & 0xFF) / 255, alpha: 1)
}

// The shape is laid out on a 108 x 108 square, with y pointing down.
// iOS icons must have no transparency; old Android icons bring their own corners.
func render(_ size: Int, to path: String, rounded: Bool) {
  let alpha: CGImageAlphaInfo = rounded ? .premultipliedLast : .noneSkipLast
  let c = CGContext(
    data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: alpha.rawValue)!
  let unit = CGFloat(size) / 108
  c.translateBy(x: 0, y: CGFloat(size))
  c.scaleBy(x: unit, y: -unit)

  c.setFillColor(color(0x0F766E))
  let square = CGRect(x: 0, y: 0, width: 108, height: 108)
  if rounded {
    let inner = square.insetBy(dx: 5, dy: 5)
    c.addPath(CGPath(roundedRect: inner, cornerWidth: 22, cornerHeight: 22, transform: nil))
    c.fillPath()
  } else {
    c.fill(square)
  }

  c.move(to: CGPoint(x: 75, y: 33))
  c.addLine(to: CGPoint(x: 44, y: 33))
  c.addArc(
    center: CGPoint(x: 44, y: 43.5), radius: 10.5, startAngle: -.pi / 2, endAngle: .pi / 2,
    clockwise: true)
  c.addLine(to: CGPoint(x: 64, y: 54))
  c.addArc(
    center: CGPoint(x: 64, y: 64.5), radius: 10.5, startAngle: -.pi / 2, endAngle: .pi / 2,
    clockwise: false)
  c.addLine(to: CGPoint(x: 52, y: 75))
  c.setStrokeColor(color(0xFFFFFF))
  c.setLineWidth(12)
  c.setLineCap(.round)
  c.strokePath()
  c.setFillColor(color(0x5EC4B6))
  c.fillEllipse(in: CGRect(x: 27, y: 69, width: 12, height: 12))

  let url = URL(fileURLWithPath: path) as CFURL
  let out = CGImageDestinationCreateWithURL(url, UTType.png.identifier as CFString, 1, nil)!
  CGImageDestinationAddImage(out, c.makeImage()!, nil)
  guard CGImageDestinationFinalize(out) else { fatalError("Could not write \(path)") }
}

let ios = "ios/Runner/Assets.xcassets/AppIcon.appiconset"
let contents = try JSONSerialization.jsonObject(
  with: Data(contentsOf: URL(fileURLWithPath: "\(ios)/Contents.json"))) as! [String: Any]
for image in contents["images"] as! [[String: String]] {
  let points = Double(image["size"]!.split(separator: "x")[0])!
  let scale = Double(image["scale"]!.dropLast())!
  render(Int((points * scale).rounded()), to: "\(ios)/\(image["filename"]!)", rounded: false)
}
for (density, size) in ["mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192] {
  render(size, to: "android/app/src/main/res/mipmap-\(density)/ic_launcher.png", rounded: true)
}
