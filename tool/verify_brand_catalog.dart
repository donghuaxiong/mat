import 'dart:io';
import 'package:hx_water_mark/core/brand_catalog.dart';

void check(bool ok, String message) {
  if (!ok) throw StateError(message);
}

void main() {
  check(BrandCatalog.logos.length == 150, '150 logo resources');
  check(BrandCatalog.bodies.length == 33, '33 body layouts');
  check(BrandCatalog.silhouettes.length == 26, '26 separate silhouettes');
  check(BrandCatalog.referenceIds.length == 79, '79 reference covers');
  check(
    BrandCatalog.logos.map((x) => x.id).toSet().length == 150,
    'unique logos',
  );
  for (final logo in [...BrandCatalog.logos, ...BrandCatalog.silhouettes]) {
    check(File(logo.assetPath).existsSync(), 'asset ${logo.assetPath}');
    check(
      BrandCatalog.brandById(logo.brandId) != null,
      'brand ${logo.brandId}',
    );
  }
  for (final brand in BrandCatalog.brands) {
    for (final id in brand.logoIds) {
      check(BrandCatalog.logoById(id)?.brandId == brand.id, 'logo mapping $id');
    }
  }
  for (final body in BrandCatalog.bodies) {
    check(
      File(body.assetPath).existsSync() &&
          File(body.thumbnailPath).existsSync(),
      'body ${body.templateId}',
    );
    check(
      body.slotLeft >= 0 &&
          body.slotTop >= 0 &&
          body.slotLeft + body.slotWidth <= 1.001 &&
          body.slotTop + body.slotHeight <= 1.001,
      'slot ${body.templateId}',
    );
  }
  for (final ref in BrandCatalog.referenceIds) {
    check(File(BrandCatalog.referenceAsset(ref)!).existsSync(), 'cover $ref');
  }
  check(
    BrandCatalog.brandById('dji')!.logoIds.first == 'dji',
    'DJI default preserved',
  );
  check(
    BrandCatalog.brandById('insta360')!.logoIds.first == 'insta360',
    'Insta360 default preserved',
  );
  check(
    BrandCatalog.logoById('dji-logo-69')?.brandId == 'dji',
    'DJI supplement',
  );
  check(
    BrandCatalog.logoById('insta360-217')?.brandId == 'insta360',
    'Insta360 duplicate-source-id preserved',
  );
  final cases = <List<String?>>[
    ['NIKON CORPORATION', 'NIKON Z 8', 'nikon'],
    ['Canon', 'EOS R5', 'canon'],
    ['FUJIFILM', 'X-T5', 'fujifilm'],
    ['SONY', 'ILCE-7M3', 'sony'],
    ['RICOH IMAGING COMPANY, LTD.', 'RICOH GR III', 'ricoh'],
    ['Panasonic', 'DC-S9', 'lumix'],
    ['OM Digital Solutions', 'OM-1', 'olympus'],
    ['DJI Hasselblad', 'MAVIC3 PRO', 'dji'],
    ['Hasselblad', 'DJI', 'hasselblad'],
    ['Xiaomi', 'REDMI', 'xiaomi'],
    ['RED', 'V-RAPTOR', 'red'],
    ['PENTAX', 'K-1', 'pentax'],
    ['', 'ILCE-7M3', 'sony'],
    ['', 'GFX100RF', 'fujifilm'],
    ['', 'GR IIIx', 'ricoh'],
    ['', 'GR IV', 'ricoh'],
    ['unrecognized', 'unknown', null],
    ['CANONICAL', 'RICOHISH', null],
    ['REDMI', 'unknown', 'xiaomi'],
    [null, null, null],
  ];
  for (final c in cases) {
    check(
      BrandCatalog.detectBrand(c[0], c[1])?.id == c[2],
      'detect ${c[0]} / ${c[1]} expected ${c[2]} got ${BrandCatalog.detectBrand(c[0], c[1])?.id}',
    );
  }
  check(BrandCatalog.matches('哈苏', 'hasselblad'), 'Chinese search');
  check(BrandCatalog.matches('GFX100RF', 'fujifilm'), 'model search');
  check(!BrandCatalog.matches('尼康', 'canon'), 'brand boundary search');
  check(
    BrandCatalog.referenceAsset('6-1') == 'assets/brands/references/6-1.png',
    'reference path',
  );
  check(BrandCatalog.referenceAsset('unknown') == null, 'unknown ref');
  stdout.writeln(
    'PASS: ${BrandCatalog.logos.length} logos, ${BrandCatalog.bodies.length} body layouts, '
    '${BrandCatalog.silhouettes.length} silhouettes, ${BrandCatalog.referenceIds.length} covers; '
    'paths/geometry/mappings/search; ${cases.length} detection cases.',
  );
}
