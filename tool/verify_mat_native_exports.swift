// Verify actual integration-test output files using Image I/O, not app UI.
import Foundation
import ImageIO
import UniformTypeIdentifiers

func require(_ condition: @autoclosure () -> Bool, _ message: String) throws {
  if !condition() { throw NSError(domain: "MatQA", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
}
let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let entries = try JSONSerialization.jsonObject(with: Data(contentsOf: root.appendingPathComponent("manifest.json"))) as! [[String: Any]]
var results: [[String: Any]] = []
for item in entries {
  try autoreleasepool {
    let path = item["path"] as! String
    let url = URL(fileURLWithPath: path)
    let expected: UTType
    switch item["format"] as! String {
    case "jpeg": expected = .jpeg
    case "png": expected = .png
    case "heic": expected = .heic
    case "tiff": expected = .tiff
    default: throw NSError(domain: "MatQA", code: 2)
    }
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let rawType = CGImageSourceGetType(source), let kind = UTType(rawType as String),
          let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
          let image = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    else { throw NSError(domain: "MatQA", code: 3, userInfo: [NSLocalizedDescriptionKey: "Cannot decode \(path)"]) }
    try require(kind.conforms(to: expected), "Wrong format \(path): \(kind.identifier)")
    try require(image.width == item["width"] as! Int && image.height == item["height"] as! Int, "Wrong dimensions \(path)")
    let gps = props[kCGImagePropertyGPSDictionary as String] as? [String: Any] ?? [:]
    try require(gps.isEmpty, "GPS retained: \(path)")
    let tiff = props[kCGImagePropertyTIFFDictionary as String] as? [String: Any] ?? [:]
    let exif = props[kCGImagePropertyExifDictionary as String] as? [String: Any] ?? [:]
    if !url.lastPathComponent.contains("full-jpg") {
      try require(tiff[kCGImagePropertyTIFFMake as String] == nil && tiff[kCGImagePropertyTIFFModel as String] == nil, "Camera metadata unexpectedly retained: \(path)")
      try require(exif[kCGImagePropertyExifISOSpeedRatings as String] == nil, "ISO unexpectedly retained: \(path)")
    } else if url.lastPathComponent.hasPrefix("lake-exif") {
      try require(tiff[kCGImagePropertyTIFFModel as String] as? String == "D5500", "Original model lost")
      let iso = exif[kCGImagePropertyExifISOSpeedRatings as String] as? [Int]
      try require(iso == [200], "Must preserve original source ISO, not the manually displayed ISO500")
    }
    results.append(["file": url.lastPathComponent, "format": kind.identifier,
                    "width": image.width, "height": image.height, "gps": "absent"])
  }
}
let data = try JSONSerialization.data(withJSONObject: results, options: [.prettyPrinted, .sortedKeys])
try data.write(to: root.appendingPathComponent("native-file-verification.json"), options: .atomic)
print("Verified \(results.count) real JPEG/PNG/HEIC/TIFF exports: type, full decode, exact dimensions, GPS absent, metadata policy.")
