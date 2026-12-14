import 'dart:ui';

import 'models.dart';

/// Only call this for photographs. Paper, logos, type and camera bodies are
/// deliberately painted without the photo look.
Paint photoPaint(FrameStyle style) {
  final matrix = style.look.matrix(style.lookStrength);
  final paint = Paint();
  if (matrix != null) paint.colorFilter = ColorFilter.matrix(matrix);
  return paint;
}
