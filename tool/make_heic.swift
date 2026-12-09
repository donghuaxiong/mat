import Foundation
import ImageIO
import UniformTypeIdentifiers
let sourceURL = URL(fileURLWithPath: CommandLine.arguments[1])
let targetURL = URL(fileURLWithPath: CommandLine.arguments[2])
let source = CGImageSourceCreateWithURL(sourceURL as CFURL, nil)!
let image = CGImageSourceCreateImageAtIndex(source, 0, nil)!
let output = CGImageDestinationCreateWithURL(targetURL as CFURL, UTType.heic.identifier as CFString, 1, nil)!
let attrs: [CFString: Any] = [
  kCGImagePropertyOrientation: 1,
  kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFMake: "QA", kCGImagePropertyTIFFModel: "TEST HEIC"],
  kCGImagePropertyExifDictionary: [kCGImagePropertyExifISOSpeedRatings: [640], kCGImagePropertyExifFNumber: 2.8],
]
CGImageDestinationAddImage(output, image, attrs as CFDictionary)
guard CGImageDestinationFinalize(output) else { fatalError("Cannot create HEIC") }
