import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/services.dart';
import '../core/models.dart';
import '../core/preset_exchange.dart';

/// Shared channels. Desktop and mobile bridges implement the same protocol so
/// the workbench never branches on the host platform.
const MethodChannel photosChannel = MethodChannel('com.hxwatermark/photos');
const MethodChannel commandsChannel = MethodChannel('com.hxwatermark/commands');

abstract interface class PhotoPlatform {
  Future<List<String>> choosePhotos();
  Future<String?> chooseDirectory();

  /// A directory that is always writable without asking the user. Mobile uses
  /// it so exporting never requires a folder picker; desktop returns null.
  Future<String?> suggestedExportDirectory();
  Future<String?> chooseLogo();
  Future<List<String>> choosePresetFiles();
  Future<List<String>> expandPhotoInputs(
    List<String> paths, {
    bool recursive = true,
  });
  Future<PhotoData> inspect(String path);
  Future<ui.Image> decode(String path, {int? maxEdge});
  Future<String> write({
    required ui.Image image,
    required PhotoData photo,
    required ExportOptions options,
  });

  /// Persist a personal-template envelope. Returns a user-visible location.
  Future<String> saveTemplate({
    required String directory,
    required String name,
    required String content,
  });

  Future<String?> readPreferences();
  Future<void> writePreferences(String json);
  Future<void> reveal(String path);
}

/// Channel-backed implementation shared by every host.
class ChannelPhotoPlatform implements PhotoPlatform {
  const ChannelPhotoPlatform();

  @override
  Future<List<String>> choosePhotos() async =>
      await photosChannel.invokeListMethod<String>('choosePhotos') ?? [];
  @override
  Future<String?> chooseDirectory() =>
      photosChannel.invokeMethod<String>('chooseDirectory');
  @override
  Future<String?> suggestedExportDirectory() async =>
      await photosChannel.invokeMethod<String>('suggestedExportDirectory');
  @override
  Future<String?> chooseLogo() => photosChannel.invokeMethod<String>('chooseLogo');

  @override
  Future<List<String>> choosePresetFiles() async =>
      await photosChannel.invokeListMethod<String>('choosePresetFiles') ?? [];

  @override
  Future<List<String>> expandPhotoInputs(
    List<String> paths, {
    bool recursive = true,
  }) async {
    if (paths.isEmpty) return [];
    return await photosChannel.invokeListMethod<String>('expandPhotoInputs', {
          'paths': paths,
          'recursive': recursive,
        }) ??
        [];
  }

  @override
  Future<PhotoData> inspect(String path) async {
    final map = (await photosChannel.invokeMapMethod<String, dynamic>('inspect', {
      'path': path,
    }))!;
    final raw = (map['fields'] as Map?) ?? {};
    return PhotoData(
      path: path,
      name: map['name'] as String?,
      width: map['width'] as int,
      height: map['height'] as int,
      fields: {
        for (final f in PhotoField.values)
          if (raw[f.name] is String) f: raw[f.name] as String,
      },
      hdr: map['hdr'] == true,
      date: map['date'] as String?,
    );
  }

  @override
  Future<ui.Image> decode(String path, {int? maxEdge}) async {
    // Keep thumbnail/preview buffers inline. Large decoded bitmaps avoid
    // StandardMessageCodec's additional full-RGBA serialization copies.
    final scratch = maxEdge == null || maxEdge > 2048
        ? await Directory.systemTemp.createTemp('hx-decode-')
        : null;
    try {
      final map = (await photosChannel.invokeMapMethod<String, dynamic>('decode', {
        'path': path,
        'edge': ?maxEdge,
        'scratch': ?scratch?.path,
      }))!;
      final w = map['width'] as int, h = map['height'] as int;
      if (w < 1 || h < 1 || w > 65535 || h > 65535 || w * h > 80000000) {
        throw StateError('照片解码尺寸无效');
      }
      final fromFile = map['fileBacked'] == true;
      final raw = map['pixels'];
      final ui.ImmutableBuffer buffer;
      if (fromFile && scratch != null) {
        buffer = await ui.ImmutableBuffer.fromFilePath(
          '${scratch.path}/pixels.rgba',
        );
      } else if (!fromFile && raw is Uint8List && raw.length == w * h * 4) {
        buffer = await ui.ImmutableBuffer.fromUint8List(raw);
      } else {
        throw StateError('照片解码缓冲区不完整');
      }
      try {
        if (buffer.length != w * h * 4) throw StateError('照片解码缓冲区不完整');
        final descriptor = ui.ImageDescriptor.raw(
          buffer,
          width: w,
          height: h,
          pixelFormat: ui.PixelFormat.rgba8888,
        );
        try {
          final codec = await descriptor.instantiateCodec();
          try {
            return (await codec.getNextFrame()).image;
          } finally {
            codec.dispose();
          }
        } finally {
          descriptor.dispose();
        }
      } finally {
        buffer.dispose();
      }
    } finally {
      if (scratch != null) await _removeScratch(scratch);
    }
  }

  @override
  Future<String> write({
    required ui.Image image,
    required PhotoData photo,
    required ExportOptions options,
  }) async {
    final scratch = await Directory.systemTemp.createTemp('hx-frame-');
    try {
      final file = File('${scratch.path}/pixels.rgba');
      await _stageExportPixels(image, file);
      return (await photosChannel.invokeMethod<String>('export', {
        'raw': file.path,
        'source': photo.path,
        'width': image.width,
        'height': image.height,
        'directory': options.directory,
        'format': options.format.name,
        'preserve': options.preserve,
        'filenameStem': ?options.filenameStem,
        'filenameSuffix': ?options.filenameSuffix,
        if (options.format == OutputFormat.jpeg ||
            options.format == OutputFormat.heic)
          'jpegQuality': options.jpegQuality.clamp(55, 100),
      }))!;
    } finally {
      await _removeScratch(scratch);
    }
  }

  @override
  Future<String> saveTemplate({
    required String directory,
    required String name,
    required String content,
  }) async {
    if (content.length > templateContentLimit) {
      throw const FormatException('模板超过 1.5 MB');
    }
    return (await photosChannel.invokeMethod<String>('saveTemplate', {
      'directory': directory,
      'name': name,
      'content': content,
    }))!;
  }

  @override
  Future<String?> readPreferences() =>
      photosChannel.invokeMethod<String>('readPreferences');
  @override
  Future<void> writePreferences(String json) =>
      photosChannel.invokeMethod<void>('writePreferences', {'value': json});
  @override
  Future<void> reveal(String path) =>
      photosChannel.invokeMethod<void>('reveal', {'path': path});
}

class MacPhotoPlatform extends ChannelPhotoPlatform {
  const MacPhotoPlatform();

  /// Install the handler for 'openFilesAvailable' on [commandsChannel] before
  /// the first call. It also enables notifications for later Finder-open
  /// events.
  Future<List<String>> takePendingOpenFiles() async =>
      await commandsChannel.invokeListMethod<String>('takePendingOpenFiles') ??
      [];

  Future<void> releaseFinderOpenFiles(List<String> paths) async {
    if (paths.isNotEmpty) {
      await commandsChannel.invokeMethod<void>('releaseFinderOpenFiles', {
        'paths': paths,
      });
    }
  }

  /// Finder-open and drag-and-drop templates are plain files, so the desktop
  /// writes them directly instead of routing through AppKit.
  @override
  Future<String> saveTemplate({
    required String directory,
    required String name,
    required String content,
  }) => writeTextFileUnique(directory, name, content);
}

/// Android: every path handed to Dart is either a real cache file or a
/// `content://` URI the Kotlin bridge resolves on its own.
class AndroidPhotoPlatform extends ChannelPhotoPlatform {
  const AndroidPhotoPlatform();
}

/// Windows: the C++ bridge mirrors the macOS contract over WIC.
class WindowsPhotoPlatform extends ChannelPhotoPlatform {
  const WindowsPhotoPlatform();

  @override
  Future<String> saveTemplate({
    required String directory,
    required String name,
    required String content,
  }) => writeTextFileUnique(directory, name, content);
}

/// iOS: imports arrive as copies inside the app container through PHPicker,
/// and finished frames are written to `Documents/Mat` before being mirrored
/// into the photo library.
class IOSPhotoPlatform extends ChannelPhotoPlatform {
  const IOSPhotoPlatform();

  @override
  Future<String> saveTemplate({
    required String directory,
    required String name,
    required String content,
  }) => writeTextFileUnique(directory, name, content);
}

PhotoPlatform createPhotoPlatform() {
  if (Platform.isAndroid) return const AndroidPhotoPlatform();
  if (Platform.isWindows) return const WindowsPhotoPlatform();
  if (Platform.isIOS) return const IOSPhotoPlatform();
  return const MacPhotoPlatform();
}

// Keep the straight RGBA byte buffer in the staging frame; the encoder
// request itself only retains the local file path and UI image.
Future<void> _stageExportPixels(ui.Image image, File file) async {
  final data = await image.toByteData(
    format: ui.ImageByteFormat.rawStraightRgba,
  );
  if (data == null) throw StateError('无法读取成片像素');
  await file.writeAsBytes(
    data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
  );
}

Future<void> _removeScratch(Directory scratch) async {
  try {
    await scratch.delete(recursive: true);
  } on FileSystemException {
    // The file may already be committed (or there may be a more informative
    // encode/decode failure). A cleanup error must not replace either result.
    developer.log('未能清理图像的临时处理目录。', name: 'Mat.PhotoPlatform');
  }
}

Future<ui.Image> decodeLogo(Uint8List bytes) async {
  SavedLogo.validatePng(bytes);
  // IHDR must be the first PNG chunk. Reject extreme dimensions before
  // handing the file to any engine codec, not only before decoding a frame.
  final header = ByteData.sublistView(bytes);
  if (header.lengthInBytes < 33 ||
      header.getUint32(8) != 13 ||
      header.getUint32(12) != 0x49484452) {
    throw const FormatException('PNG 标识的 IHDR 无效');
  }
  final headerWidth = header.getUint32(16), headerHeight = header.getUint32(20);
  if (headerWidth < 1 ||
      headerHeight < 1 ||
      headerWidth > SavedLogo.maxPixels ~/ headerHeight) {
    throw const FormatException('请选择不超过 400 万像素的 PNG 标识');
  }
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  try {
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    try {
      final w = descriptor.width, h = descriptor.height;
      if (w < 1 || h < 1 || w * h > SavedLogo.maxPixels) {
        throw const FormatException('请选择不超过 400 万像素的 PNG 标识');
      }
      final scale = math.min(1.0, 512 / math.max(w, h));
      final codec = await descriptor.instantiateCodec(
        targetWidth: math.max(1, (w * scale).round()),
        targetHeight: math.max(1, (h * scale).round()),
      );
      try {
        return (await codec.getNextFrame()).image;
      } finally {
        codec.dispose();
      }
    } finally {
      descriptor.dispose();
    }
  } finally {
    buffer.dispose();
  }
}

String stringifyError(Object error) {
  if (error is PlatformException) return error.message ?? error.code;
  if (error is FormatException) return error.message;
  return error.toString().replaceFirst('Bad state: ', '');
}

Map<String, dynamic> parsePreferences(String? value) =>
    value == null ? {} : (jsonDecode(value) as Map).cast<String, dynamic>();
