import CoreGraphics
import Flutter
import ImageIO
import Photos
import PhotosUI
import UIKit
import UniformTypeIdentifiers

private let photoFilenameExtensions: Set<String> = [
  "jpeg", "jpg", "jpe", "jfif", "png", "heic", "heif",
]

private enum PhotoError: LocalizedError {
  case invalid(String)
  var errorDescription: String? {
    if case let .invalid(message) = self { return message }
    return nil
  }
}

/// iOS bridge for the same `com.hxwatermark/photos` protocol the macOS,
/// Windows and Android runners implement. Photos are imported through
/// PHPicker, documents through UIDocumentPicker, and finished frames are
/// written to Documents/Mat before being handed to the photo library.
final class PhotoBridge: NSObject {
  static let shared = PhotoBridge()

  private var channel: FlutterMethodChannel?
  private let queue = DispatchQueue(label: "com.hxwatermark.imageio", qos: .userInitiated)
  private let fm = FileManager.default
  private let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
  private let supported = [UTType.jpeg, .png, .heic, .heif]

  private var photoPickerReply: (([String]) -> Void)?
  private var documentReply: (([String]) -> Void)?

  private override init() {
    super.init()
  }

  /// Called from `didInitializeImplicitFlutterEngine`, which runs again after
  /// a hot restart — rebuild the channel each time so replies always reach the
  /// live engine.
  func attach(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "com.hxwatermark/photos", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, reply in
      guard let self else { reply(FlutterMethodNotImplemented); return }
      self.handle(call, reply)
    }
    self.channel = channel
  }

  private func handle(_ call: FlutterMethodCall, _ reply: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "choosePhotos":
      choosePhotos(reply)
    case "chooseDirectory", "suggestedExportDirectory":
      guard let directory = try? exportDirectory() else { reply(nil); return }
      reply(directory.path)
    case "chooseLogo":
      chooseDocuments([.png], multiple: false, reply) { paths in reply(paths.first) }
    case "choosePresetFiles":
      chooseDocuments([.json], multiple: true, reply) { paths in reply(paths) }
    case "reveal":
      // The frame already lives in the photo library; Photos is the only
      // meaningful "reveal" target on iOS.
      if let url = URL(string: "photos-redirect://") {
        UIApplication.shared.open(url, options: [:], completionHandler: nil)
      }
      reply(nil)
    case "inspect", "decode", "export", "expandPhotoInputs", "readPreferences", "writePreferences":
      queue.async { [self] in
        do {
          let result: Any?
          switch call.method {
          case "inspect":
            result = try inspect(path(args, "path"))
          case "decode":
            let scratch = args["scratch"] as? String
            result = try autoreleasepool {
              try self.decode(self.path(args, "path"), edge: args["edge"] as? Int, scratch: scratch)
            }
          case "export":
            result = try autoreleasepool { try self.export(args) }
          case "expandPhotoInputs":
            result = try expandPhotoInputs(args["paths"] as? [String] ?? [])
          case "readPreferences":
            result = try? String(contentsOf: preferences(), encoding: .utf8)
          default:
            guard let content = args["value"] as? String, content.utf8.count <= 16_000_000 else {
              throw PhotoError.invalid("本地设置过大，无法保存")
            }
            let url = try preferences()
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try content.write(to: url, atomically: true, encoding: .utf8)
            result = nil
          }
          DispatchQueue.main.async { reply(result) }
        } catch {
          DispatchQueue.main.async {
            reply(FlutterError(code: "photo_io", message: error.localizedDescription, details: nil))
          }
        }
      }
    default:
      reply(FlutterMethodNotImplemented)
    }
  }

  // MARK: - Pickers

  private var presenter: UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let windows = scenes.flatMap(\.windows)
    let window = windows.first(where: { $0.isKeyWindow }) ?? windows.first
    var controller = window?.rootViewController
    while let next = controller?.presentedViewController { controller = next }
    return controller
  }

  private func choosePhotos(_ reply: @escaping FlutterResult) {
    var configuration = PHPickerConfiguration(photoLibrary: .shared())
    configuration.filter = .images
    configuration.selectionLimit = 0
    configuration.preferredAssetRepresentationMode = .current
    let picker = PHPickerViewController(configuration: configuration)
    picker.delegate = self
    DispatchQueue.main.async { [weak self] in
      guard let self, let presenter = self.presenter else {
        reply(FlutterError(code: "photo_io", message: "无法打开照片选择器", details: nil))
        return
      }
      self.photoPickerReply = { paths in reply(paths) }
      presenter.present(picker, animated: true)
    }
  }

  private func chooseDocuments(
    _ types: [UTType], multiple: Bool, _ reply: @escaping FlutterResult,
    then finish: @escaping ([String]) -> Void
  ) {
    let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
    picker.allowsMultipleSelection = multiple
    picker.delegate = self
    documentReply = finish
    DispatchQueue.main.async { [weak self] in
      guard let self, let presenter = self.presenter else {
        reply(FlutterError(code: "photo_io", message: "无法打开文件选择器", details: nil))
        return
      }
      presenter.present(picker, animated: true)
    }
  }

  private func collect(_ results: [PHPickerResult], reply: @escaping ([String]) -> Void) {
    guard !results.isEmpty else { reply([String]()); return }
    let group = DispatchGroup()
    let lock = NSLock()
    var paths: [String] = []
    let folder = fm.temporaryDirectory.appendingPathComponent("mat-import-\(UUID().uuidString)", isDirectory: true)
    try? fm.createDirectory(at: folder, withIntermediateDirectories: true)

    for (index, result) in results.enumerated() {
      let provider = result.itemProvider
      guard provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) else { continue }
      group.enter()
      provider.loadFileRepresentation(forTypeIdentifier: UTType.image.identifier) { url, _ in
        defer { group.leave() }
        guard let url else { return }
        let ext = url.pathExtension.isEmpty ? "jpg" : url.pathExtension
        let name = "photo-\(index + 1).\(ext)"
        let target = folder.appendingPathComponent(name)
        try? FileManager.default.copyItem(at: url, to: target)
        guard FileManager.default.fileExists(atPath: target.path) else { return }
        lock.lock()
        paths.append(target.path)
        lock.unlock()
      }
    }
    group.notify(queue: .main) {
      reply(paths.sorted { $0.localizedStandardCompare($1) == .orderedAscending })
    }
  }

  // MARK: - Files

  private func path(_ args: [String: Any], _ key: String) throws -> URL {
    guard let value = args[key] as? String, !value.isEmpty else {
      throw PhotoError.invalid("没有收到文件路径")
    }
    return URL(fileURLWithPath: value)
  }

  private func exportDirectory() throws -> URL {
    let documents = try fm.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    let folder = documents.appendingPathComponent("Mat", isDirectory: true)
    try fm.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
  }

  private func preferences() throws -> URL {
    try fm.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
      .appendingPathComponent("Luokuan", isDirectory: true)
      .appendingPathComponent("workspace-v1.json")
  }

  /// Imported files already live in the app container, so only explicit
  /// entries are preserved; there are no user-visible directories to walk.
  private func expandPhotoInputs(_ inputs: [String]) throws -> [String] {
    guard inputs.count <= 1_024 else {
      throw PhotoError.invalid("一次最多可以导入 1024 个文件")
    }
    var expanded: [String] = []
    var seen: Set<String> = []
    for input in inputs where input.hasPrefix("/") && !input.utf8.contains(0) {
      guard seen.insert(input).inserted else { continue }
      let values = try? URL(fileURLWithPath: input)
        .resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
      if values?.isDirectory == true || values?.isPackage == true { continue }
      expanded.append(input)
    }
    return expanded
  }

  // MARK: - Image I/O

  private func source(_ url: URL) throws -> (CGImageSource, [String: Any]) {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
          let type = CGImageSourceGetType(source) as String?,
          let kind = UTType(type), supported.contains(where: { kind.conforms(to: $0) }),
          let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any] else {
      throw PhotoError.invalid("无法读取图片，或不是 JPEG、PNG、HEIC／HEIF")
    }
    return (source, props)
  }

  private func dims(_ props: [String: Any]) throws -> (Int, Int) {
    guard let w = (props[kCGImagePropertyPixelWidth as String] as? NSNumber)?.intValue,
          let h = (props[kCGImagePropertyPixelHeight as String] as? NSNumber)?.intValue,
          w > 0, h > 0, w <= 65535, h <= 65535, w * h <= 80_000_000 else {
      throw PhotoError.invalid("照片尺寸无效，或超出 8000 万像素的处理上限")
    }
    let orientation = (props[kCGImagePropertyOrientation as String] as? NSNumber)?.intValue ?? 1
    return (5...8).contains(orientation) ? (h, w) : (w, h)
  }

  private func table(_ props: [String: Any], _ key: CFString) -> [String: Any] {
    props[key as String] as? [String: Any] ?? [:]
  }

  private func text(_ values: [String: Any], _ key: CFString) -> String? {
    guard let value = values[key as String] as? String else { return nil }
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : String(trimmed.prefix(180))
  }

  private func positive(_ values: [String: Any], _ key: CFString) -> Double? {
    guard let value = (values[key as String] as? NSNumber)?.doubleValue, value.isFinite, value > 0 else {
      return nil
    }
    return value
  }

  private func decimal(_ n: Double) -> String {
    n.rounded() == n ? String(format: "%.0f", n) : String(format: "%.1f", n)
  }

  private func exposureBias(_ n: Double) -> String {
    if n == 0 { return "0 EV" }
    var value = String(format: "%+.2f", locale: Locale(identifier: "en_US_POSIX"), n)
    while value.hasSuffix("0") && value.contains(".") { value.removeLast() }
    if value.hasSuffix(".") { value.removeLast() }
    return "\(value) EV"
  }

  private func inspect(_ url: URL) throws -> [String: Any] {
    let (imageSource, properties) = try source(url)
    let (w, h) = try dims(properties)
    let tiff = table(properties, kCGImagePropertyTIFFDictionary)
    let exif = table(properties, kCGImagePropertyExifDictionary)
    var fields: [String: String] = [:]
    let make = text(tiff, kCGImagePropertyTIFFMake)
    fields["make"] = make
    if let model = text(tiff, kCGImagePropertyTIFFModel) {
      if let make, !model.lowercased().contains(make.lowercased()) { fields["camera"] = "\(make) \(model)" }
      else { fields["camera"] = model }
    } else { fields["camera"] = make }
    fields["lens"] = text(exif, kCGImagePropertyExifLensModel)
    if let v = positive(exif, kCGImagePropertyExifFocalLength) { fields["focal"] = "\(decimal(v)) mm" }
    if let v = positive(exif, kCGImagePropertyExifFNumber) { fields["aperture"] = "ƒ/\(decimal(v))" }
    if let v = positive(exif, kCGImagePropertyExifExposureTime) {
      fields["shutter"] = v < 1 ? "1/\(decimal(1 / v)) s" : "\(decimal(v)) s"
    }
    if let v = (exif[kCGImagePropertyExifISOSpeedRatings as String] as? [NSNumber])?.first?.intValue, v > 0 {
      fields["iso"] = "ISO \(v)"
    }
    let date = text(exif, kCGImagePropertyExifDateTimeOriginal)
    fields["captureDate"] = date
    if let v = (exif[kCGImagePropertyExifExposureBiasValue as String] as? NSNumber)?.doubleValue, v.isFinite {
      fields["exposureBias"] = exposureBias(v)
    }
    if let v = (exif[kCGImagePropertyExifWhiteBalance as String] as? NSNumber)?.intValue {
      if v == 0 { fields["whiteBalance"] = "自动" }
      if v == 1 { fields["whiteBalance"] = "手动" }
    }
    if let v = (exif[kCGImagePropertyExifFlash as String] as? NSNumber)?.intValue, (0...127).contains(v) {
      fields["flash"] = (v & 1) == 1 ? "已闪光" : "未闪光"
    }
    if let v = (properties[kCGImagePropertyOrientation as String] as? NSNumber)?.intValue, (1...8).contains(v) {
      fields["orientation"] = String(v)
    }
    fields["pixelSize"] = "\(w) × \(h) px"
    let depth = (properties[kCGImagePropertyDepth as String] as? NSNumber)?.intValue ?? 8
    let hdr = depth > 8
      || CGImageSourceCopyAuxiliaryDataInfoAtIndex(imageSource, 0, kCGImageAuxiliaryDataTypeHDRGainMap) != nil
    var result: [String: Any] = ["width": w, "height": h, "fields": fields, "hdr": hdr]
    if let date { result["date"] = date }
    return result
  }

  private func decode(_ url: URL, edge: Int?, scratch: String?) throws -> [String: Any] {
    let (imageSource, properties) = try source(url)
    let (w, h) = try dims(properties)
    let largest = max(w, h)
    let limit = min(largest, max(1, edge ?? largest))
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceThumbnailMaxPixelSize: limit,
      kCGImageSourceShouldCacheImmediately: true,
    ]
    guard let bitmap = CGImageSourceCreateThumbnailAtIndex(imageSource, 0, options as CFDictionary) else {
      throw PhotoError.invalid("照片解码失败")
    }
    if limit == largest && (bitmap.width != w || bitmap.height != h) {
      throw PhotoError.invalid("解码尺寸与原图不一致，已跳过以避免降低分辨率")
    }
    let dw = bitmap.width
    let dh = bitmap.height
    guard dw > 0, dh > 0, dw <= 65535, dh <= 65535, dw * dh <= 80_000_000 else {
      throw PhotoError.invalid("照片解码尺寸超出处理上限")
    }
    var pixels = Data(count: dw * dh * 4)
    let ok = pixels.withUnsafeMutableBytes { buffer -> Bool in
      let info = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
      guard let canvas = CGContext(data: buffer.baseAddress, width: dw, height: dh, bitsPerComponent: 8,
                                   bytesPerRow: dw * 4, space: srgb, bitmapInfo: info) else { return false }
      canvas.setBlendMode(.copy)
      canvas.draw(bitmap, in: CGRect(x: 0, y: 0, width: dw, height: dh))
      return true
    }
    guard ok else { throw PhotoError.invalid("无法分配照片缓冲区") }
    if let scratch, pixels.count > 16 * 1024 * 1024 {
      let folder = URL(fileURLWithPath: scratch, isDirectory: true)
      let sandboxTemp = fm.temporaryDirectory.resolvingSymlinksInPath().path
      let root = folder.deletingLastPathComponent().resolvingSymlinksInPath().path
      if root == sandboxTemp,
         folder.lastPathComponent.hasPrefix("hx-decode-"),
         let props = try? folder.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
         props.isDirectory == true, props.isSymbolicLink != true {
        let raw = folder.appendingPathComponent("pixels.rgba", isDirectory: false)
        try pixels.write(to: raw, options: .withoutOverwriting)
        return ["width": dw, "height": dh, "fileBacked": true]
      }
    }
    return ["width": dw, "height": dh, "pixels": FlutterStandardTypedData(bytes: pixels)]
  }

  private func export(_ args: [String: Any]) throws -> String {
    let raw = try path(args, "raw")
    let src = try path(args, "source")
    let directory = try exportDirectory()

    let format: (kind: UTType, ext: String)
    switch args["format"] as? String ?? "jpeg" {
    case "jpeg": format = (.jpeg, "jpg")
    case "png": format = (.png, "png")
    case "heic": format = (.heic, "heic")
    case "tiff": format = (.tiff, "tiff")
    default: throw PhotoError.invalid("不支持的成片格式")
    }
    let (kind, ext) = format
    if kind == .heic || kind == .tiff {
      let available = CGImageDestinationCopyTypeIdentifiers() as? [String] ?? []
      guard available.contains(kind.identifier) else {
        throw PhotoError.invalid("本机系统不支持编码 \(ext.uppercased())")
      }
    }
    guard let w = args["width"] as? Int, let h = args["height"] as? Int,
          w > 0, h > 0, w <= 16384, h <= 16384, w * h <= 80_000_000 else {
      throw PhotoError.invalid("导出尺寸超过当前支持的范围")
    }
    let expectedBytes = w * h * 4
    let rawFile = try raw.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
    guard rawFile.isRegularFile == true, rawFile.isSymbolicLink != true, rawFile.fileSize == expectedBytes else {
      throw PhotoError.invalid("成片缓冲区不完整")
    }
    let pixels = try Data(contentsOf: raw, options: .mappedIfSafe)
    let info = CGBitmapInfo(rawValue: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.last.rawValue)
    guard pixels.count == expectedBytes,
          let provider = CGDataProvider(data: pixels as CFData),
          let image = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32,
                              bytesPerRow: w * 4, space: srgb, bitmapInfo: info,
                              provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else {
      throw PhotoError.invalid("成片缓冲区不完整")
    }
    let temp = directory.appendingPathComponent(".mat-\(UUID().uuidString).part")
    defer { try? fm.removeItem(at: temp) }
    guard let dest = CGImageDestinationCreateWithURL(temp as CFURL, kind.identifier as CFString, 1, nil) else {
      throw PhotoError.invalid("无法写入成片目录，请检查磁盘空间")
    }
    var values: [CFString: Any] = [kCGImagePropertyOrientation: 1]
    if kind == .jpeg || kind == .heic {
      let quality = min(100, max(55, args["jpegQuality"] as? Int ?? 95))
      values[kCGImageDestinationLossyCompressionQuality] = Double(quality) / 100
    }
    if kind == .heic {
      values[kCGImageDestinationBackgroundColor] = CGColor(gray: 1, alpha: 1)
    }
    if args["preserve"] as? Bool == true {
      let (_, props) = try source(src)
      let tiff = allowed(table(props, kCGImagePropertyTIFFDictionary), [
        kCGImagePropertyTIFFMake, kCGImagePropertyTIFFModel,
      ])
      let exif = allowed(table(props, kCGImagePropertyExifDictionary), [
        kCGImagePropertyExifLensModel, kCGImagePropertyExifFocalLength, kCGImagePropertyExifFNumber,
        kCGImagePropertyExifExposureTime, kCGImagePropertyExifISOSpeedRatings, kCGImagePropertyExifDateTimeOriginal,
      ])
      if !tiff.isEmpty { values[kCGImagePropertyTIFFDictionary] = tiff }
      if !exif.isEmpty { values[kCGImagePropertyExifDictionary] = exif }
    }
    CGImageDestinationAddImage(dest, image, values as CFDictionary)
    guard CGImageDestinationFinalize(dest) else {
      throw PhotoError.invalid("成片编码失败，请检查磁盘空间")
    }
    let original = String(src.deletingPathExtension().lastPathComponent.prefix(64))
    let variant = sanitizedStem(args["filenameSuffix"] as? String, maxBytes: 20)
    let tail = variant.map { "-" + $0 } ?? ""
    let baseLimit = 196 - tail.utf8.count
    let base = sanitizedStem(args["filenameStem"] as? String, maxBytes: baseLimit)
      ?? sanitizedStem("\(original)-framed", maxBytes: baseLimit)
      ?? "Mat-framed"
    let stem = base + tail
    for index in 0..<10_000 {
      let suffix = index == 0 ? "" : "-\(index + 1)"
      let output = directory.appendingPathComponent("\(stem)\(suffix).\(ext)")
      let status = temp.path.withCString { from in output.path.withCString { to in renamex_np(from, to, UInt32(RENAME_EXCL)) } }
      if status == 0 {
        commitToLibrary(output)
        return output.path
      }
      if errno != EEXIST { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
    }
    throw PhotoError.invalid("同名文件过多，无法生成新文件名")
  }

  /// Frames are written into the container first so the caller always gets a
  /// real path; adding them to the library afterwards is best effort, because
  /// a denied add-only permission must not lose the encoded file.
  private func commitToLibrary(_ url: URL) {
    PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
      guard status == .authorized || status == .limited else { return }
      PHPhotoLibrary.shared().performChanges {
        let request = PHAssetCreationRequest.forAsset()
        let options = PHAssetResourceCreationOptions()
        options.shouldMoveFile = false
        request.addResource(with: .photo, fileURL: url, options: options)
      } completionHandler: { _, _ in }
    }
  }

  private func sanitizedStem(_ raw: String?, maxBytes: Int = 196) -> String? {
    guard let raw else { return nil }
    let forbidden = CharacterSet.controlCharacters.union(CharacterSet(charactersIn: "/\\:"))
    let trim = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "."))
    let cleaned = raw.precomposedStringWithCanonicalMapping
      .components(separatedBy: forbidden).joined(separator: "-")
      .trimmingCharacters(in: trim)
    var result = ""
    var byteCount = 0
    for part in cleaned {
      let length = String(part).utf8.count
      guard byteCount + length <= maxBytes else { break }
      result.append(part)
      byteCount += length
    }
    return result.isEmpty ? nil : result
  }

  private func allowed(_ dictionary: [String: Any], _ keys: [CFString]) -> [String: Any] {
    var filtered: [String: Any] = [:]
    for key in keys where dictionary[key as String] != nil {
      filtered[key as String] = dictionary[key as String]
    }
    return filtered
  }
}

extension PhotoBridge: PHPickerViewControllerDelegate {
  func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
    picker.dismiss(animated: true)
    guard let reply = photoPickerReply else { return }
    photoPickerReply = nil
    collect(results, reply: reply)
  }
}

extension PhotoBridge: UIDocumentPickerDelegate {
  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    let paths = urls.map(\.path)
    documentReply?(paths)
    documentReply = nil
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    documentReply?([String]())
    documentReply = nil
  }
}
