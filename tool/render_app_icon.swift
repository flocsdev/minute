// Writes every app icon from assets/brand/icon.svg.
//
//     swift tool/render_app_icon.swift
//
// macOS only, and nothing to install: AppKit reads the SVG. The PNGs are sRGB,
// full bleed and square, because iOS and the stores round the corners
// themselves. Android's vectors get the SVG's own path data, so they
// cannot drift from it.

import AppKit
import ImageIO
import UniformTypeIdentifiers

struct Failure: Error, CustomStringConvertible {
  let description: String
}

let root = URL(fileURLWithPath: #filePath)
  .deletingLastPathComponent().deletingLastPathComponent()
let brand = root.appending(path: "assets/brand")
let res = root.appending(path: "android/app/src/main/res")
let appIconSet = root.appending(path: "ios/Runner/Assets.xcassets/AppIcon.appiconset")
let svg = brand.appending(path: "icon.svg")

// MARK: PNGs

guard let icon = NSImage(contentsOf: svg) else {
  throw Failure(description: "cannot read \(svg.path)")
}

func writePNG(_ size: Int, to url: URL, alpha: Bool = false) throws {
  let info: CGImageAlphaInfo = alpha ? .premultipliedLast : .noneSkipLast
  guard
    let sRGB = CGColorSpace(name: CGColorSpace.sRGB),
    let context = CGContext(
      data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
      space: sRGB, bitmapInfo: info.rawValue)
  else { throw Failure(description: "no \(size) px canvas") }

  NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
  icon.draw(in: NSRect(x: 0, y: 0, width: size, height: size))

  guard
    let image = context.makeImage(),
    let file = CGImageDestinationCreateWithURL(
      url as CFURL, UTType.png.identifier as CFString, 1, nil)
  else { throw Failure(description: "cannot write \(url.path)") }
  CGImageDestinationAddImage(file, image, nil)
  guard CGImageDestinationFinalize(file) else {
    throw Failure(description: "cannot write \(url.path)")
  }
}

/// The part of an asset catalog's Contents.json that names a file and its size.
struct AppIconSet: Decodable {
  struct Entry: Decodable {
    let size: String
    let scale: String
    let filename: String
  }
  let images: [Entry]
}

let contents = try Data(contentsOf: appIconSet.appending(path: "Contents.json"))
for entry in try JSONDecoder().decode(AppIconSet.self, from: contents).images {
  guard
    let points = Double(entry.size.prefix { $0 != "x" }),
    let scale = Double(entry.scale.dropLast())
  else { throw Failure(description: "unreadable size for \(entry.filename)") }
  try writePNG(Int(points * scale), to: appIconSet.appending(path: entry.filename))
}

for (density, size) in ["mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192] {
  try writePNG(size, to: res.appending(path: "mipmap-\(density)/ic_launcher.png"))
}

try writePNG(1024, to: brand.appending(path: "app-store-1024.png"))
// Google Play asks for a 32-bit PNG. Every pixel is opaque all the same.
try writePNG(512, to: brand.appending(path: "play-store-512.png"), alpha: true)

// MARK: Android's vectors

let segments = try XMLDocument(contentsOf: svg).nodes(forXPath: "//*[local-name()='path']")
  .compactMap { node -> (fill: String, path: String)? in
    guard
      let element = node as? XMLElement,
      let fill = element.attribute(forName: "fill")?.stringValue,
      let path = element.attribute(forName: "d")?.stringValue
    else { return nil }
    return (fill, path)
  }

/// One Android vector: the SVG's paths on a square of `size` dp, scaled by
/// `scale` around the middle.
func writeVector(
  _ name: String, comment: String, size: Double, scale: Double,
  paths: [(fill: String, path: String)]
) throws {
  let offset = String(format: "%g", size / 2 - 90 * scale)
  let elements = paths.map { path in
    """
            <path
                android:fillColor="\(path.fill)"
                android:pathData="\(path.path)" />
    """
  }
  let side = String(format: "%g", size)
  let xml = """
    <?xml version="1.0" encoding="utf-8"?>
    <!-- \(comment)
         Written by tool/render_app_icon.swift from assets/brand/icon.svg. -->
    <vector xmlns:android="http://schemas.android.com/apk/res/android"
        android:width="\(side)dp"
        android:height="\(side)dp"
        android:viewportWidth="\(side)"
        android:viewportHeight="\(side)">
        <group
            android:scaleX="\(scale)"
            android:scaleY="\(scale)"
            android:translateX="\(offset)"
            android:translateY="\(offset)">
    \(elements.joined(separator: "\n"))
        </group>
    </vector>

    """
  try xml.write(
    to: res.appending(path: "drawable/\(name).xml"), atomically: true, encoding: .utf8)
}

let white = "#FFFFFFFF"

// A launcher shows the middle 72 dp of an adaptive icon's 108, so 180 units
// become 72 dp.
try writeVector(
  "ic_launcher_foreground", comment: "The dial, for the launcher icon.",
  size: 108, scale: 0.4, paths: segments)
try writeVector(
  "ic_launcher_monochrome", comment: "The dial for themed icons. The launcher tints it.",
  size: 108, scale: 0.4, paths: segments.map { (white, $0.path) })

// A status-bar icon has no tile around it, so the ring fills the 20 dp that
// Android keeps clear inside 24.
try writeVector(
  "ic_notification",
  comment: "The dial for notifications. Android reads only its opacity and tints it.",
  size: 24, scale: 0.16, paths: [(white, segments.map(\.path).joined())])
