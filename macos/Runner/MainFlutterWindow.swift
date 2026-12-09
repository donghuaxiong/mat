import Cocoa
import CoreGraphics
import Darwin
import FlutterMacOS
import ImageIO
import UniformTypeIdentifiers

private let photoFilenameExtensions: Set<String> = ["jpeg", "jpg", "jpe", "jfif", "png", "heic", "heif"]

class MainFlutterWindow: NSWindow {
  private var photos: PhotoBridge?

  override func awakeFromNib() {
    let flutter = FlutterViewController()
    let windowFrame = frame
    contentViewController = flutter
    setFrame(windowFrame, display: true)
    title = "Mat"
    titleVisibility = .hidden
    titlebarAppearsTransparent = true
    styleMask.insert(.fullSizeContentView)
    contentMinSize = NSSize(width: 980, height: 640)
    setContentSize(NSSize(width: 1240, height: 780))
    center()
    RegisterGeneratedPlugins(registry: flutter)
    photos = PhotoBridge(window: self, messenger: flutter.engine.binaryMessenger)
    FinderOpenInbox.shared.connect(to: flutter.engine.binaryMessenger)
    super.awakeFromNib()
  }
}

/// Launch Services may deliver an open event before Dart has installed its
/// handler. Queue exact paths until the workbench explicitly drains them.
final class FinderOpenInbox: NSObject, FlutterAppLifecycleDelegate {
  static let shared = FinderOpenInbox()
  private var channel: FlutterMethodChannel?
  private var ready = false
  private var pending: [String] = []
  private var pendingSet: Set<String> = []
  private var securityScopes: [String: URL] = [:]
  private let maxPending = 1_024

  func connect(to messenger: FlutterBinaryMessenger) {
    ready = false
    channel?.setMethodCallHandler(nil)
    let channel = FlutterMethodChannel(name: "com.hxwatermark/commands", binaryMessenger: messenger)
    self.channel = channel
    channel.setMethodCallHandler { [weak self] call, reply in
      guard let self else { reply(FlutterMethodNotImplemented); return }
      switch call.method {
      case "takePendingOpenFiles":
        self.ready = true
        let paths = self.pending
        self.pending.removeAll(keepingCapacity: true)
        self.pendingSet.removeAll(keepingCapacity: true)
        reply(paths)
      case "releaseFinderOpenFiles":
        let args = call.arguments as? [String: Any]
        for path in args?["paths"] as? [String] ?? [] where !self.pendingSet.contains(path) {
          self.securityScopes.removeValue(forKey: path)?.stopAccessingSecurityScopedResource()
        }
        reply(nil)
      default:
        reply(FlutterMethodNotImplemented)
      }
    }
  }

  @objc(handleOpenURLs:)
  func handleOpen(_ urls: [URL]) -> Bool {
    var accepted = false
    for url in urls where url.isFileURL && photoFilenameExtensions.contains(url.pathExtension.lowercased()) {
      guard pending.count < maxPending else { break }
      let path = url.path
      guard !path.isEmpty else { continue }
      accepted = true
      guard pendingSet.insert(path).inserted else { continue }
      // Reuse a scope if the same file is opened more than once. Finder may
      // instead give an implicit sandbox extension; a false return is not an
      // error and ordinary import reports unreadable inputs unchanged.
      if securityScopes[path] == nil && url.startAccessingSecurityScopedResource() {
        securityScopes[path] = url
      }
      pending.append(path)
    }
    if ready && accepted { channel?.invokeMethod("openFilesAvailable", arguments: nil) }
    return accepted
  }

  @objc(handleWillTerminate:)
  func handleWillTerminate(_ notification: Notification) {
    for url in securityScopes.values { url.stopAccessingSecurityScopedResource() }
    securityScopes.removeAll()
  }
}

private enum PhotoError: LocalizedError {
  case invalid(String)
  var errorDescription: String? {
    if case let .invalid(message) = self { return message }
    return nil
  }
}

private final class PhotoBridge {
  private weak var window: NSWindow?
  private let channel: FlutterMethodChannel
  private let queue = DispatchQueue(label: "com.hxwatermark.imageio", qos: .userInitiated)
  private let fm = FileManager.default
  private let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
  private let supported = [UTType.jpeg, .png, .heic, .heif]

  init(window: NSWindow, messenger: FlutterBinaryMessenger) {
    self.window = window
    channel = FlutterMethodChannel(name: "com.hxwatermark/photos", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, reply in
      guard let self else { reply(FlutterMethodNotImplemented); return }
      self.handle(call, reply)
    }
  }

  private func handle(_ call: FlutterMethodCall, _ reply: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "choosePhotos", "chooseDirectory", "chooseLogo", "choosePresetFiles":
      choose(call.method, reply)
    case "reveal":
      guard let path = args["path"] as? String else { reply(nil); return }
      let url = URL(fileURLWithPath: path)
      if (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
        NSWorkspace.shared.open(url)
      } else {
        NSWorkspace.shared.activateFileViewerSelecting([url])
      }
      reply(nil)
    case "inspect", "decode", "export", "expandPhotoInputs", "readPreferences", "writePreferences":
      queue.async { [self] in
        do {
          let result: Any?
          switch call.method {
          case "inspect": result = try inspect(path(args, "path"))
          case "decode":
            let scratch = args["scratch"] as? String
            result = try autoreleasepool {
              try self.decode(self.path(args, "path"), edge: args["edge"] as? Int, scratch: scratch)
            }
          case "export":
            result = try autoreleasepool { try self.export(args) }
          case "expandPhotoInputs":
            result = try expandPhotoInputs(args["paths"] as? [String] ?? [], recursive: args["recursive"] as? Bool ?? true)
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
    default: reply(FlutterMethodNotImplemented)
    }
  }

  private func path(_ args: [String: Any], _ key: String) throws -> URL {
    guard let value = args[key] as? String, !value.isEmpty else {
      throw PhotoError.invalid("没有收到文件路径")
    }
    return URL(fileURLWithPath: value)
  }

  private func choose(_ method: String, _ reply: @escaping FlutterResult) {
    let p = NSOpenPanel()
    let directory = method == "chooseDirectory"
    let logo = method == "chooseLogo"
    let presets = method == "choosePresetFiles"
    p.canChooseDirectories = directory
    p.canChooseFiles = !directory
    p.canCreateDirectories = directory
    p.allowsMultipleSelection = !directory && !logo
    p.prompt = directory ? "选择导出文件夹" : "选择"
    if directory {
      p.message = "成片将保存到这个文件夹，原图不会被修改。"
    } else if logo {
      p.message = "选择透明 PNG 标识"
      p.allowedContentTypes = [.png]
    } else if presets {
      p.message = "选择从 Mat 导出的个人模板 JSON"
      p.allowedContentTypes = [.json]
    } else {
      p.message = "选择已经处理好的照片"
      p.allowedContentTypes = supported
    }
    let completion: (NSApplication.ModalResponse) -> Void = { response in
      if method == "choosePhotos" || presets {
        reply(response == .OK ? p.urls.map(\.path) : [])
      } else {
        reply(response == .OK ? p.url?.path : nil)
      }
    }
    if let window { p.beginSheetModal(for: window, completionHandler: completion) }
    else { p.begin(completionHandler: completion) }
  }

  /// Walk only user-supplied roots; keep the granted paths instead of
  /// resolving symlinks or rebuilding paths relative to another directory.
  private func expandPhotoInputs(_ inputs: [String], recursive: Bool) throws -> [String] {
    let maxPhotos = 1_024
    let maxVisited = 20_000
    guard inputs.count <= maxPhotos else { throw PhotoError.invalid("一次最多可以导入 1024 个文件") }
    let keys: Set<URLResourceKey> = [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey, .isPackageKey]
    var options: FileManager.DirectoryEnumerationOptions = [.skipsHiddenFiles, .skipsPackageDescendants]
    if !recursive { options.insert(.skipsSubdirectoryDescendants) }
    var expanded: [String] = []
    var seen: Set<String> = []
    var visited = 0

    func append(_ path: String) throws {
      guard seen.insert(path).inserted else { return }
      guard expanded.count < maxPhotos else { throw PhotoError.invalid("文件夹中的照片太多，一次最多可导入 1024 张") }
      expanded.append(path)
    }

    for input in inputs where input.hasPrefix("/") && !input.utf8.contains(0) {
      let root = URL(fileURLWithPath: input)
      let values = try? root.resourceValues(forKeys: keys)
      if values?.isSymbolicLink == true || values?.isPackage == true { continue }
      if values?.isDirectory != true {
        // Preserve explicit files, even if unsupported/missing, so the
        // existing import path reports the file error instead of dropping it.
        try append(input)
        continue
      }
      var cannotReadRoot = false
      guard let entries = fm.enumerator(
        at: root, includingPropertiesForKeys: Array(keys), options: options,
        errorHandler: { item, _ in
          if item.path == root.path { cannotReadRoot = true; return false }
          return true
        }
      ) else {
        throw PhotoError.invalid("无法读取文件夹「\(root.lastPathComponent)」")
      }
      var matched: [String] = []
      for case let item as URL in entries {
        visited += 1
        guard visited <= maxVisited else { throw PhotoError.invalid("文件夹包含过多项目，请分批拖入") }
        guard let props = try? item.resourceValues(forKeys: keys) else {
          entries.skipDescendants()
          continue
        }
        if props.isSymbolicLink == true || props.isPackage == true {
          entries.skipDescendants()
          continue
        }
        if props.isRegularFile == true && photoFilenameExtensions.contains(item.pathExtension.lowercased()) {
          matched.append(item.path)
          guard matched.count <= maxPhotos else { throw PhotoError.invalid("文件夹中的照片太多，一次最多可导入 1024 张") }
        }
      }
      if cannotReadRoot { throw PhotoError.invalid("无法读取文件夹「\(root.lastPathComponent)」") }
      for path in matched.sorted(by: { $0.localizedStandardCompare($1) == .orderedAscending }) {
        try append(path)
      }
    }
    return expanded
  }

  private func preferences() throws -> URL {
    try fm.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
      .appendingPathComponent("Luokuan", isDirectory: true)
      .appendingPathComponent("workspace-v1.json")
  }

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
    guard let value = (values[key as String] as? NSNumber)?.doubleValue, value.isFinite, value > 0 else { return nil }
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
    var hdr = depth > 8
    if #available(macOS 14.0, *) {
      hdr = hdr || CGImageSourceCopyAuxiliaryDataInfoAtIndex(imageSource, 0, kCGImageAuxiliaryDataTypeHDRGainMap) != nil
    }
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
      // Do not write outside Foundation's current sandbox temp directory.
      // The inline channel remains usable if Dart reports a different temp root.
    }
    return ["width": dw, "height": dh, "pixels": FlutterStandardTypedData(bytes: pixels)]
  }

  private func export(_ args: [String: Any]) throws -> String {
    let raw = try path(args, "raw")
    let src = try path(args, "source")
    let directory = try path(args, "directory")
    let format: (kind: UTType, ext: String)
    switch args["format"] as? String ?? "jpeg" {
    case "jpeg": format = (.jpeg, "jpg")
    case "png":  format = (.png, "png")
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
    let temp = directory.appendingPathComponent(".luokuan-\(UUID().uuidString).part")
    defer { try? fm.removeItem(at: temp) }
    guard let dest = CGImageDestinationCreateWithURL(temp as CFURL, kind.identifier as CFString, 1, nil) else {
      throw PhotoError.invalid("无法写入目标文件夹，请检查权限和磁盘空间")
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
      let tiff = allowed(table(props, kCGImagePropertyTIFFDictionary), [kCGImagePropertyTIFFMake, kCGImagePropertyTIFFModel])
      let exif = allowed(table(props, kCGImagePropertyExifDictionary), [
        kCGImagePropertyExifLensModel, kCGImagePropertyExifFocalLength, kCGImagePropertyExifFNumber,
        kCGImagePropertyExifExposureTime, kCGImagePropertyExifISOSpeedRatings, kCGImagePropertyExifDateTimeOriginal,
      ])
      if !tiff.isEmpty { values[kCGImagePropertyTIFFDictionary] = tiff }
      if !exif.isEmpty { values[kCGImagePropertyExifDictionary] = exif }
    }
    CGImageDestinationAddImage(dest, image, values as CFDictionary)
    guard CGImageDestinationFinalize(dest) else {
      throw PhotoError.invalid("成片编码失败，请检查目标文件夹或磁盘空间")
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
      if output.standardizedFileURL.path == src.standardizedFileURL.path { continue }
      let status = temp.path.withCString { from in output.path.withCString { to in renamex_np(from, to, UInt32(RENAME_EXCL)) } }
      if status == 0 { return output.path }
      let code = errno
      if code != EEXIST { throw NSError(domain: NSPOSIXErrorDomain, code: Int(code)) }
    }
    throw PhotoError.invalid("同名文件过多，无法生成新文件名")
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
    for key in keys where dictionary[key as String] != nil { filtered[key as String] = dictionary[key as String] }
    return filtered
  }
}
