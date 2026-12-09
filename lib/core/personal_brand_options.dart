part of 'models.dart';

/// Identity artwork is independent of the camera mark. Only PNG bytes are
/// persisted; never an avatar path, remote URL or photo-library reference.
class PersonalBrandOptions {
  const PersonalBrandOptions({
    this.avatar,
    this.showAvatar = true,
    this.identityOpacity = 1,
    this.cornerRadius,
    this.shadow,
  });
  final Uint8List? avatar;
  final bool showAvatar;
  final double identityOpacity;
  final double? cornerRadius, shadow;
  bool get isDefault =>
      avatar == null &&
      showAvatar &&
      identityOpacity == 1 &&
      cornerRadius == null &&
      shadow == null;
  PersonalBrandOptions copyWith({
    Uint8List? avatar,
    bool clearAvatar = false,
    bool? showAvatar,
    double? identityOpacity,
    double? cornerRadius,
    double? shadow,
  }) => PersonalBrandOptions(
    avatar: clearAvatar ? null : avatar ?? this.avatar,
    showAvatar: showAvatar ?? this.showAvatar,
    identityOpacity: identityOpacity ?? this.identityOpacity,
    cornerRadius: cornerRadius ?? this.cornerRadius,
    shadow: shadow ?? this.shadow,
  );
  Map<String, Object?> toJson() => {
    if (avatar != null) 'avatarPng': base64Encode(avatar!),
    'showAvatar': showAvatar,
    'identityOpacity': identityOpacity,
    if (cornerRadius != null) 'cornerRadius': cornerRadius,
    if (shadow != null) 'shadow': shadow,
  };
  factory PersonalBrandOptions.fromJson(Map<String, dynamic> json) {
    double read(String k, double value, double max) {
      final v = json[k];
      return v is num && v.isFinite ? v.toDouble().clamp(0, max) : value;
    }

    Uint8List? avatar;
    final raw = json['avatarPng'];
    if (raw != null) {
      if (raw is! String || raw.length > 1400000) {
        throw const FormatException('头像 PNG 数据无效或过大');
      }
      avatar = base64Decode(raw);
      validateAvatar(avatar);
    }
    return PersonalBrandOptions(
      avatar: avatar,
      showAvatar: json['showAvatar'] != false,
      identityOpacity: read('identityOpacity', 1, 1),
      cornerRadius: json['cornerRadius'] is num
          ? read('cornerRadius', 0, .15)
          : null,
      shadow: json['shadow'] is num ? read('shadow', 0, .1) : null,
    );
  }
  static void validateAvatar(Uint8List bytes) {
    SavedLogo.validatePng(bytes);
    final b = ByteData.sublistView(bytes);
    if (bytes.length < 33 ||
        b.getUint32(8) != 13 ||
        b.getUint32(12) != 0x49484452) {
      throw const FormatException('头像 PNG 的 IHDR 无效');
    }
    final w = b.getUint32(16), h = b.getUint32(20);
    if (w < 1 || h < 1 || w > SavedLogo.maxPixels ~/ h) {
      throw const FormatException('请选择不超过 400 万像素的头像 PNG');
    }
  }
}
