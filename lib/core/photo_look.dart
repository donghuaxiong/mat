// Mat-authored, asset-free SDR looks. Stable IDs belong to the template format.
// We operate on sRGB channel values (not linear light); the alpha row is fixed.
enum PhotoLook {
  none('none', '原色'),
  amber('amber', '暖阳'),
  mist('mist', '清雾'),
  film('film', '柔片'),
  mono('mono', '黑白');

  const PhotoLook(this.id, this.label);
  final String id, label;

  static PhotoLook read(Object? id) =>
      values.firstWhere((look) => look.id == id, orElse: () => none);

  // Row-major RGBA, 0–255 offsets. Blend each row with identity so that
  // strength zero is a real bypass, even on transparent PNGs.
  List<double>? matrix(double strength) {
    if (this == none || !strength.isFinite || strength <= 0) return null;
    final amount = strength.clamp(0.0, 1.0);
    // dart format off
    const identity = <double>[
      1,0,0,0,0,
      0,1,0,0,0,
      0,0,1,0,0,
      0,0,0,1,0,
    ];
    final rgb = switch (this) {
      none => identity,
      amber => const <double>[
        1.04, .03, 0, 0, 5,
        .02, .99, 0, 0, 2,
        0, .03, .86, 0, 1,
      ],
      mist => const <double>[
        .86, .05, .02, 0, 4,
        .02, .93, .04, 0, 6,
        0, .03, .99, 0, 10,
      ],
      film => const <double>[
        .88, .06, 0, 0, 13,
        .04, .84, .03, 0, 11,
        .02, .08, .74, 0, 17,
      ],
      mono => const <double>[
        .2126, .7152, .0722, 0, 0,
        .2126, .7152, .0722, 0, 0,
        .2126, .7152, .0722, 0, 0,
      ],
    };
    // dart format on
    return [
      for (var i = 0; i < 15; i++)
        identity[i] + (rgb[i] - identity[i]) * amount,
      0,
      0,
      0,
      1,
      0,
    ];
  }
}
