import 'dart:convert';
import 'dart:io';
import 'package:hx_water_mark/core/models.dart';

/// Export the actual registered catalogue, never infer coverage from filenames.
void main(List<String> args) {
  final target = args.isEmpty
      ? 'output/photoby-parity/brand-implementation-phase2-2026-12-05/catalog-source-snapshot.json'
      : args.single;
  final data = <String, Object?>{
    'registeredTemplates': FrameTemplate.all.length,
    'brandLayoutCount': brandWatermarkTemplates.length,
    'referenceCovers': BrandCatalog.referenceIds,
    'templates': [
      for (final t in brandWatermarkTemplates)
        {
          'id': t.id,
          'name': t.name,
          'brandId': t.brandId,
          'associatedBrandIds': t.associatedBrandIds.toList(),
          'layout': t.layout.name,
          'referenceCover': t.referenceCover,
          'referenceAliases': t.referenceAliases,
          'defaultLogoId': t.defaultLogoId,
          'defaultPrimaryHidden': t.defaultPrimaryHidden,
          'extraLogoIds': t.extraLogoIds,
          'cameraBodyTemplateId': t.cameraBodyTemplateId,
          'requiresSecondPhoto': t.requiresSecondPhoto,
          'requiresThirdPhoto': t.requiresThirdPhoto,
          'side': t.side,
          'top': t.top,
          'bottom': t.bottom,
          if (t.landscapeSide != null) 'landscapeSide': t.landscapeSide,
          if (t.landscapeTop != null) 'landscapeTop': t.landscapeTop,
          if (t.landscapeBottom != null) 'landscapeBottom': t.landscapeBottom,
          'rail': t.rail,
          'cornerRadius': t.cornerRadius,
          'darkPaper': t.darkPaper,
          'blurBackdrop': t.blurBackdrop,
          'shadow': t.shadow,
        },
    ],
    'scope':
        'Current Mat source registration, not proof of original runtime/export equivalence',
  };
  File(
    target,
  ).writeAsStringSync(const JsonEncoder.withIndent('  ').convert(data));
  stdout.writeln(
    'Exported ${FrameTemplate.all.length} templates / ${brandWatermarkTemplates.length} brand layouts to $target',
  );
}
