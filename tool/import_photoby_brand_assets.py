#!/usr/bin/env python3
"""Import the explicitly audited local PhotoBy artwork without changing the source.

No network access. Existing targets with different bytes are never overwritten.
The generated Dart catalogue describes resources and layouts, NOT independent
PhotoBy template counts, original Dart source, or verified export equivalence.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import shutil
import unicodedata
import urllib.parse
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DEFAULT_SOURCE = Path('/Applications/Photoby-Pro-Lab.app/Wrapper/Runner.app/Frameworks/App.framework/flutter_assets')

# Family IDs are stable Mat identifiers. Source names are retained verbatim.
FAMILIES = [
    ('hasselblad', '哈苏', 'Hasselblad', ['哈苏', 'Hasselblad', 'Hasselbad', 'X2D', 'X1D', '907X'], ['hasselblad', 'H-hasselblad', 'hasselblad2.0', 'Hasselblad5', 'Hasselblad7', 'Hasselblad8', 'hasselblad2.0_golden']),
    ('nikon', '尼康', 'Nikon', ['尼康', 'Nikon', 'Nikon Corporation'], ['nikon', 'NIKON金标', 'Z8', 'Z9']),
    ('canon', '佳能', 'Canon', ['佳能', 'Canon', 'EOS', 'PowerShot'], ['canon']),
    ('fujifilm', '富士', 'Fujifilm', ['富士', 'Fujifilm', 'Fuji', 'GFX', 'X100VI'], ['fujifilm', 'gfx100rf', 'gfx100s2', 'XT4', 'gfx100s3', 'XT5']),
    ('sony', '索尼', 'Sony', ['索尼', 'Sony', 'ILCE', 'DSC', 'G Master'], ['sony', 'sony2', 'gmaster']),
    ('leica', '徕卡', 'Leica', ['徕卡', '莱卡', 'Leica'], ['leica', 'leica2', 'leica3', 'leica_hui']),
    ('ricoh', '理光', 'Ricoh / GR', ['理光', 'Ricoh', 'GR', 'Pentax Ricoh Imaging'], ['ricoh', 'gr3', 'RICOH GRIV', 'GR3X', 'GR4', 'GR5']),
    ('lumix', '松下', 'Panasonic / LUMIX', ['松下', 'Panasonic', 'Lumix'], ['lumix', 'panasonic']),
    ('olympus', '奥林巴斯 / OM', 'Olympus / OM SYSTEM', ['奥林巴斯', '奥之心', 'Olympus', 'OM SYSTEM', 'OM Digital Solutions'], ['olympus', '奥之心']),
    ('pentax', '宾得', 'Pentax', ['宾得', 'Pentax'], ['pentax']),
    ('sigma', '适马', 'Sigma', ['适马', 'Sigma', 'Sigam'], ['sigma', '适马新logo']),
    ('zeiss', '蔡司', 'Zeiss', ['蔡司', 'Zeiss', 'Carl Zeiss'], ['zeiss']),
    ('tamron', '腾龙', 'Tamron', ['腾龙', 'Tamron'], ['tamron']),
    ('phase-one', '飞思', 'Phase One', ['飞思', 'Phase One', 'PhaseOne'], ['Phase One', '飞思2']),
    ('mamiya', '玛米亚', 'Mamiya', ['玛米亚', 'Mamiya'], ['mamiya']),
    ('kodak', '柯达', 'Kodak', ['柯达', 'Kodak', 'Eastman Kodak'], ['kodak']),
    ('rolleiflex', '禄莱', 'Rolleiflex', ['禄莱', 'Rolleiflex', 'Rollei', 'lvlai'], ['rolleiflex', 'lvlai']),
    ('bronica', '勃朗尼卡', 'Bronica', ['勃朗尼卡', 'Bronica'], ['勃朗尼卡']),
    ('minolta', '美能达', 'Minolta', ['美能达', 'Minolta', 'Konica Minolta'], ['美能达']),
    ('lucky', '乐凯', 'Lucky', ['乐凯', 'Lucky', 'lekai'], ['lekai']),
    ('yashica', '雅西卡', 'Yashica', ['雅西卡', 'Yashica'], ['YASHICA']),
    ('contax', '康泰时', 'Contax', ['康泰时', 'Contax'], ['contax']),
    ('viltrox', '唯卓仕', 'Viltrox', ['唯卓仕', 'Viltrox'], ['唯卓仕']),
    ('arri', '阿莱', 'ARRI', ['阿莱', 'ARRI'], ['ARRI']),
    ('red', 'RED', 'RED', ['RED', 'RED Digital Cinema'], ['RED1', 'RED2']),
    ('dji', '大疆', 'DJI', ['大疆', 'DJI', 'Mavic', 'Zenmuse'], ['大疆']),
    ('insta360', '影石', 'Insta360', ['影石', 'Insta360', 'install360'], ['install360']),
    ('apple', '苹果', 'Apple', ['苹果', 'Apple', 'iPhone', 'iPad'], ['apple']),
    ('huawei', '华为', 'Huawei / XMAGE', ['华为', 'Huawei', 'XMAGE'], ['huawei', 'xmage', 'huawei2', 'nova标识']),
    ('oneplus', '一加', 'OnePlus', ['一加', 'OnePlus'], ['oneplus']),
    ('oppo', 'OPPO', 'OPPO', ['OPPO'], ['oppo2']),
    ('samsung', '三星', 'Samsung', ['三星', 'Samsung'], ['samsung', '三星标识']),
    ('xiaomi', '小米 / Redmi', 'Xiaomi / Redmi', ['小米', '红米', 'Xiaomi', 'Redmi'], ['xiaomi', 'xiaomiUltra', 'xiaomi2', '红米REDMI']),
    ('vivo', 'vivo', 'vivo', ['vivo'], ['vivo']),
    ('honor', '荣耀', 'Honor', ['荣耀', 'Honor'], ['honor']),
    ('realme', '真我', 'realme', ['真我', 'realme'], ['真我手机标识']),
    ('meizu', '魅族', 'Meizu', ['魅族', 'Meizu'], ['魅族手机旧标识', '魅族手机新标识']),
    ('voigtlander', '福伦达', 'Voigtländer', ['福伦达', 'Voigtlander', 'Voigtländer'], []),
]
LOGO_IDS = {
    'H-hasselblad':'hasselblad-h', 'hasselblad2.0':'hasselblad-2', 'Hasselblad5':'hasselblad-5', 'Hasselblad7':'hasselblad-7', 'Hasselblad8':'hasselblad-8', 'hasselblad2.0_golden':'hasselblad-gold',
    'NIKON金标':'nikon-gold', 'Z8':'nikon-z8', 'Z9':'nikon-z9', 'gfx100rf':'fujifilm-gfx100rf', 'gfx100s2':'fujifilm-gfx100s2', 'gfx100s3':'fujifilm-gfx100s3', 'XT4':'fujifilm-xt4', 'XT5':'fujifilm-xt5',
    'sony2':'sony-2', 'gmaster':'sony-g-master', 'leica2':'leica-2', 'leica3':'leica-3', 'leica_hui':'leica-gray',
    'gr3':'ricoh-gr3', 'RICOH GRIV':'ricoh-griv', 'GR3X':'ricoh-gr3x', 'GR4':'ricoh-gr4', 'GR5':'ricoh-gr5',
    '奥之心':'om-system', '适马新logo':'sigma-new', 'Phase One':'phase-one', '飞思2':'phase-one-2', 'lvlai':'rolleiflex-2',
    '勃朗尼卡':'bronica', '美能达':'minolta', 'lekai':'lucky', '唯卓仕':'viltrox', 'RED1':'red-1', 'RED2':'red-2', '大疆':'dji', 'install360':'insta360',
    'oppo2':'oppo', 'xiaomiUltra':'xiaomi-ultra', 'xiaomi2':'xiaomi-2', 'huawei2':'huawei-2', '真我手机标识':'realme', '红米REDMI':'redmi', '三星标识':'samsung-2', 'nova标识':'huawei-nova', '魅族手机旧标识':'meizu-old', '魅族手机新标识':'meizu-new',
}
EXTRA_NAMES = ['Hasselblad8', 'hasselblad2.0_golden', 'Z9', 'XT5', 'gfx100s3', 'GR5']
REFERENCE_IDS = ['2-1', '5-1', '6-1', '9-1', '14-1', '15-1', '16-1', '17-1', '18-1', '19-1', '20-1', '26-1', '27-1', '28-1', '29-1', '30-1', '32-1', '33-1', '59-1', '68-1', '73-1', '75-1', '79-1', '80-1', '95-1', '96-1', '97-1', '98-1', '100-1', '102-1', '104-1', '113-1', '114-1', '159-1', '160-1', '161-1', '162-1', '163-1', '164-1', '165-1', '166-1', '167-1', '168-1', '169-1', '170-1', '191-1', '193-1', '194-1', '195-1', '196-1', '204-1', '205-1', '206-1', '207-1', '208-1', '209-1', '211-1', '212-1', '213-1', '214-1', '215-1', '235-1', '236-1', '237-1', '238-1', '240-1', '241-1', '242-1', '243-1', '248-1', '263-1', '269-1', '270-1', '272-1', '273-1', '274-1', '275-1', '276-1', '277-1']


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def canonical(value):
    return unicodedata.normalize('NFC', urllib.parse.unquote(value)).casefold()


def dart(value):
    # JSON double quoted strings are valid Dart literals except dollar interpolation.
    return json.dumps(value, ensure_ascii=False).replace('$', r'\$')


def body_family(name):
    for tokens, family in [(['Hasselblad','Hasselbad'],'hasselblad'), (['Leica'],'leica'), (['Canon','PowerShot'],'canon'), (['Fujifilm'],'fujifilm'), (['Nikon'],'nikon'), (['GR4','Ricoh'],'ricoh'), (['Sony'],'sony'), (['Lumix'],'lumix'), (['Sigma','Sigam'],'sigma')]:
        if any(x in name for x in tokens):
            return family
    return ''


def silhouette_family(name):
    for tokens,family in [(['bronica','勃朗尼卡'],'bronica'),(['奥林巴斯'],'olympus'),(['富士'],'fujifilm'),(['尼康'],'nikon'),(['福伦达'],'voigtlander'),(['美能达'],'minolta'),(['徕卡'],'leica'),(['禄莱'],'rolleiflex')]:
        if any(x in name.lower() for x in tokens):
            return family
    return ''


def generate(source, target, catalogue):
    expected_hashes = {
        'assets/data/icons.json': 'd2fdfc9097245ec9a90710469468aa76f033ace6b5f4b3f8ee943ce0beddd999',
        'assets/data/logos.json': '8ee417f8a99c8fc7dfbf787e48c6bc7195ddc03ec92024f185afa1d6131103c5',
        'assets/data/logos_camera.json': 'fe94ebc3c90d781cfecafa71a0d336314cbf200f52463b43ec5d8c4f753859d0',
        'assets/data/camera_frame.json': 'ee020e27adc8fc3e450df58b4ad01631f61fbbcfa9df3e77503db8cab0fde874',
        'assets/data/logos_dji.json': '5bebb930c04b453d6871feb3e4b94e43468cdc4cf438d5727e3a93da672f8578',
        'assets/data/logos_insta360.json': '11f7eff297c0dd0e347a982854230305eaf1b851c6ce8df4b36beed107593056',
    }
    for relative, expected in expected_hashes.items():
        path = source/relative
        if not path.exists() or digest(path) != expected:
            raise RuntimeError(f'Source identity changed: {path}; re-audit before import.')
    files = {}
    for path in (source/'assets/icons').rglob('*.png'):
        key = canonical(path.stem)
        # Prefer top-level icon over nested paths if identical names occur.
        if key not in files or len(path.parts) < len(files[key].parts):
            files[key] = path
    source_rows = json.loads((source/'assets/data/logos.json').read_text())
    prod = [x for x in source_rows if x.get('type') in (0,1)]
    assert len(prod) == 69, 'Source production logo inventory has changed; re-audit before import.'
    names_to_brand = {n:family[0] for family in FAMILIES for n in family[4]}
    entries,missing,logos,bodies,silhouettes = [],[],[],[],[]
    def copy(path, relative, category, source_name, **meta):
        dest=target/relative
        sha=digest(path)
        if dest.exists() and digest(dest) != sha:
            raise RuntimeError(f'Refusing to overwrite modified/unknown target {dest}')
        dest.parent.mkdir(parents=True,exist_ok=True)
        if not dest.exists():
            shutil.copy2(path,dest)
        entries.append({'category':category,'source_name':source_name,'source_path':str(path),'target_path':str(dest.relative_to(ROOT)),'sha256':sha,'bytes':path.stat().st_size,**meta})
        return str(dest.relative_to(ROOT))
    for row in prod + [{'name':n,'type':None,'id':None,'resource_only':True} for n in EXTRA_NAMES]:
        name=row['name'];path=files.get(canonical(name));bid=names_to_brand[name];lid=LOGO_IDS.get(name,name.lower())
        assert re.fullmatch('[a-z0-9-]+',lid),lid
        if path is None:
            missing.append({'category':'logo','source_name':name,'source_id':row.get('id')});continue
        asset=copy(path,f'logos/{lid}.png','logo',name,source_config='assets/data/logos.json' if not row.get('resource_only') else None,source_id=row.get('id'),source_type=row.get('type'),resource_only=bool(row.get('resource_only')))
        logos.append({'id':lid,'brandId':bid,'name':name,'assetPath':asset,'sourceName':name})
    supplemental_counts = {}
    for config, bid in [('logos_dji', 'dji'), ('logos_insta360', 'insta360')]:
        source_config = f'assets/data/{config}.json'
        rows = json.loads((source/source_config).read_text())
        supplemental_counts[config] = len(rows)
        for row_index, row in enumerate(rows):
            name = row['name']; path = files.get(canonical(name))
            lid = name.lower().replace('_', '-')
            if path is None:
                missing.append({'category':'logo', 'source_name':name, 'source_config':source_config, 'source_id':row.get('id')})
                continue
            sha = digest(path)
            shared = next((entry for entry in entries if entry['category']=='logo' and entry['sha256']==sha), None)
            if shared:
                asset = shared['target_path']
                entries.append({'category':'logo','source_name':name,'source_path':str(path),'target_path':asset,'sha256':sha,'bytes':path.stat().st_size,'source_config':source_config,'source_id':row.get('id'),'source_row':row_index+1,'resource_only':False,'shared_existing_asset':True})
            else:
                asset = copy(path, f'logos/{lid}.png', 'logo', name, source_config=source_config, source_id=row.get('id'), source_row=row_index+1, resource_only=False)
            logos.append({'id':lid,'brandId':bid,'name':name,'assetPath':asset,'sourceName':name})
    assert len({x['id'] for x in logos})==len(logos)
    frame_rows=json.loads((source/'assets/data/camera_frame.json').read_text())
    assert len(frame_rows)==33,'Camera frame inventory changed; re-audit before import.'
    for i,row in enumerate(frame_rows):
        name=row['iconName'].removeprefix('camera_frame_');tid=str(39+i);bid=body_family(name)
        paths=[source/'assets/icons/camera_frame_bac'/(row['bacName']+'.png'),source/'assets/icons/camera_frame_icon'/(row['iconName']+'.png')]
        if any(not p.exists() for p in paths):
            missing.append({'category':'camera_body','source_name':name});continue
        body=copy(paths[0],f'bodies/body-{i+1:02}.png','camera_body',name,source_config='assets/data/camera_frame.json',source_row=i+1)
        thumb=copy(paths[1],f'thumbnails/body-{i+1:02}.png','camera_body_thumbnail',name,source_config='assets/data/camera_frame.json',source_row=i+1)
        bodies.append({'templateId':tid,'brandId':bid,'name':name.replace('_',' '),'assetPath':body,'thumbnailPath':thumb,'sourceName':name,**{k:float(row[k]) for k in ['wmWidth','wmHeight','imgWidth','imgHeight','wmX','wmY','imgX','imgY']}})
    for i,row in enumerate(json.loads((source/'assets/data/logos_camera.json').read_text())):
        name=row['name'];path=files.get(canonical(name));bid=silhouette_family(name)
        if path is None:
            missing.append({'category':'camera_silhouette','source_name':name});continue
        asset=copy(path,f'silhouettes/camera-{i+1:02}.png','camera_silhouette',name,source_config='assets/data/logos_camera.json',source_id=row.get('id'))
        silhouettes.append({'id':f'camera-{i+1:02}','brandId':bid,'name':name,'assetPath':asset,'sourceName':name})
    for ref in REFERENCE_IDS:
        path=source/('assets/watermarkviews' if ref in {'30-1', '32-1', '33-1', '59-1', '68-1', '75-1', '79-1', '80-1', '95-1', '96-1', '100-1', '113-1', '114-1'} else 'assets/watermark_classify')/(ref+'.png')
        if not path.exists():
            missing.append({'category':'reference_thumbnail','source_name':ref});continue
        copy(path,f'references/{ref}.png','reference_thumbnail',ref,source_config=None,usage='Unmodified original catalogue cover for no-photo browsing ONLY; never use as rendered photo output.')
    theme = [
        ('watermarkviews/75bg.png', 'leaf-paper.png', 'e3917c52ed68583ecc07cfced4a07d679d0eb28e4733bf9e20623b3b47a0322a'),
        ('icons/yuebing.png', 'moon-cake.png', 'c40201c3034c853411449542bbeb085d647b40b935b44749a96bb2c44893be4b'),
        ('icons/yueliang.png', 'full-moon.png', '0d7f3268e55c04ef4ead161fe549cd5947ff7780ef1bd4b97f2d6c78a8c184a0'),
    ]
    for rel, name, expected in theme:
        path = source/'assets'/rel
        if digest(path) != expected:
            raise RuntimeError(f'Theme artwork identity changed: {path}')
        copy(path, f'decorations/{name}', 'theme_artwork', rel)
    from derive_photoby_dragon import BBOX, GOLD, dragon_png
    cover = source/'assets/watermarkviews/75-1.png'
    background = source/'assets/watermarkviews/75bg.png'
    cover_sha = '256ba33a9f88531c70be1395778d55216906edd1edeb236053530d1286d598a2'
    if digest(cover) != cover_sha:
        raise RuntimeError('Original dragon boat source cover changed')
    content = dragon_png(cover, background)
    dest = target/'decorations/dragon-boat.png'
    if dest.exists() and dest.read_bytes() != content:
        raise RuntimeError(f'Refusing to overwrite modified/unknown target {dest}')
    if not dest.exists():
        dest.write_bytes(content)
    entries.append({'category':'derived_theme_artwork', 'source_name':'75-1 dragon boat only',
        'source_path':str(cover), 'source_sha256':cover_sha, 'secondary_source_path':str(background),
        'secondary_source_sha256':theme[0][2], 'crop_box':list(BBOX), 'ink_rgb':list(GOLD),
        'target_path':str(dest.relative_to(ROOT)), 'sha256':hashlib.sha256(content).hexdigest(),
        'bytes':len(content), 'derivation':'Measured ink alpha mask; no reference photo or paper pixels'})
    hashes={str((source/p).resolve()):digest(source/p) for p in ['assets/data/icons.json','assets/data/logos.json','assets/data/logos_camera.json','assets/data/camera_frame.json','assets/data/logos_dji.json','assets/data/logos_insta360.json']}
    for p in [source.parents[2]/'Runner',source.parent/'App']:
        if p.exists():hashes[str(p)]=digest(p)
    provenance={'source_app':'PhotoBy / 边框水印大师','source_version':'2.5.6 (2600102301)','scope':'Local explicitly requested reconstruction; no network acquisition or source executable modification. Logo and resource counts are not template counts.','source_asset_root':str(source),'source_hashes':hashes,'counts':{'production_logo_entries':len(prod),'resource_only_extra_logos':len(EXTRA_NAMES),'supplemental_dji_logo_entries':supplemental_counts['logos_dji'],'supplemental_insta360_logo_entries':supplemental_counts['logos_insta360'],'copied_logos':len(logos),'camera_body_layouts':len(bodies),'camera_body_thumbnails':len(bodies),'camera_silhouettes':len(silhouettes),'reference_thumbnails':sum(x['category']=='reference_thumbnail' for x in entries)},'missing':missing,'assets':entries}
    manifest=target/'provenance.json'
    if manifest.exists():
        old=json.loads(manifest.read_text())
        if old.get('source_app') != provenance['source_app'] or old.get('source_asset_root') != str(source):
            raise RuntimeError(f'Refusing to overwrite an unknown provenance manifest {manifest}')
    manifest.write_text(json.dumps(provenance,ensure_ascii=False,indent=2)+'\n')
    byname={x['sourceName']:x['id'] for x in logos}
    s='''// Generated by tool/import_photoby_brand_assets.py from the audited local bundle.
// Resource/layout evidence only: these are not independent template counts.
// Original artwork is retained for the user-requested local PhotoBy alignment.

class CameraBrand {
  const CameraBrand({required this.id, required this.name, required this.englishName, required this.aliases, required this.logoIds});
  final String id, name, englishName;
  final List<String> aliases, logoIds;
  String get label => '$name · $englishName';
}

class BrandLogoAsset {
  const BrandLogoAsset({required this.id, required this.brandId, required this.name, required this.assetPath, required this.sourceName});
  final String id, brandId, name, assetPath, sourceName;
}

class CameraBodyAsset {
  const CameraBodyAsset({required this.templateId, required this.brandId, required this.name, required this.assetPath, required this.thumbnailPath, required this.sourceName, required this.wmWidth, required this.wmHeight, required this.imgWidth, required this.imgHeight, required this.wmX, required this.wmY, required this.imgX, required this.imgY});
  final String templateId, brandId, name, assetPath, thumbnailPath, sourceName;
  final double wmWidth, wmHeight, imgWidth, imgHeight, wmX, wmY, imgX, imgY;
  double get aspect => wmWidth / wmHeight;
  double get slotLeft => (imgX - wmX) / wmWidth;
  double get slotTop => (imgY - wmY) / wmHeight;
  double get slotWidth => imgWidth / wmWidth;
  double get slotHeight => imgHeight / wmHeight;
}

class BrandCatalog {
  BrandCatalog._();
  static const brands = <CameraBrand>[\n'''
    for bid,name,english,aliases,source_names in FAMILIES:
        s+=f'    CameraBrand(id: {dart(bid)}, name: {dart(name)}, englishName: {dart(english)}, aliases: {dart(aliases)}, logoIds: {dart([byname[n] for n in source_names if n in byname]+[x['id'] for x in logos if x['brandId']==bid and x['sourceName'] not in source_names])}),\n'
    s+='  ];\n  static const logos = <BrandLogoAsset>[\n'
    for row in logos:
        s+='    BrandLogoAsset('+', '.join(f'{k}: {dart(v)}' for k,v in row.items())+'),\n'
    s+='  ];\n  static const bodies = <CameraBodyAsset>[\n'
    for row in bodies:
        s+='    CameraBodyAsset('+', '.join(f'{k}: {dart(v)}' if isinstance(v,str) else f'{k}: {v}' for k,v in row.items())+'),\n'
    s+='  ];\n  /// Camera silhouettes are a separate graphic catalogue, not body layouts.\n  static const silhouettes = <BrandLogoAsset>[\n'
    for row in silhouettes:
        s+='    BrandLogoAsset('+', '.join(f'{k}: {dart(v)}' for k,v in row.items())+'),\n'
    s+='  ];\n  /// Original catalogue covers; thumbnails only, never photo output.\n  static const referenceIds = '+dart(REFERENCE_IDS)+';\n  static String? referenceAsset(String sourceId) => referenceIds.contains(sourceId) ? \'assets/brands/references/$sourceId.png\' : null;\n'
    s+='''
  static CameraBrand? brandById(String? id) {
    for (final brand in brands) {
      if (brand.id == id) return brand;
    }
    return null;
  }

  static BrandLogoAsset? logoById(String? id) {
    for (final logo in logos) {
      if (logo.id == id) return logo;
    }
    return null;
  }

  static CameraBodyAsset? bodyByTemplate(String? templateId) {
    for (final body in bodies) {
      if (body.templateId == templateId) return body;
    }
    return null;
  }

  static List<BrandLogoAsset> logosForBrand(String? brandId) =>
      logos.where((logo) => logo.brandId == brandId).toList(growable: false);

  static String _normalize(String value) => value.toLowerCase()
      .replaceAll('ä', 'a').replaceAll('ö', 'o').replaceAll('ü', 'u')
      .replaceAll(RegExp(r'[^a-z0-9\\u3400-\\u9fff]+'), ' ').trim();

  static bool _containsAlias(String text, String alias) {
    final token = _normalize(alias);
    if (token.isEmpty) return false;
    // Chinese family names may be embedded in longer Chinese descriptions.
    if (RegExp(r'[\\u3400-\\u9fff]').hasMatch(token)) return text.contains(token);
    return (' $text ').contains(' $token ');
  }

  static CameraBrand? _fromText(String text) {
    if (text.isEmpty) return null;
    // DJI×Hasselblad collaborations stay in DJI when DJI occurs explicitly.
    if (_containsAlias(text, 'DJI') || _containsAlias(text, '大疆')) {
      return brandById('dji');
    }
    for (final brand in brands) {
      // Ricoh includes a historic Pentax alias but Pentax wins when explicit.
      if (brand.id == 'ricoh' && _containsAlias(text, 'Pentax') && !_containsAlias(text, 'Ricoh')) { continue; }
      if (brand.aliases.any((alias) => _containsAlias(text, alias))) { return brand; }
    }
    return null;
  }

  /// Suggest a family only; never silently change a user's selected mark.
  /// EXIF Make is authoritative when recognized; Model is only a fallback.
  /// Unknown values return null rather than guessing a logo.
  static CameraBrand? detectBrand(String? make, String? model) {
    final fromMake = _fromText(_normalize(make ?? ''));
    if (fromMake != null) return fromMake;
    final value = _normalize(model ?? '');
    final fromModel = _fromText(value);
    if (fromModel != null) return fromModel;
    if (RegExp(r'^(ilce|ilca|slt|dsc) ?[a-z0-9]').hasMatch(value)) { return brandById('sony'); }
    if (RegExp(r'^(x ?t|x ?s|x ?h|x ?m|x ?e|x ?pro|gfx) ?[0-9]').hasMatch(value)) { return brandById('fujifilm'); }
    if (RegExp(r'^(gr ?(iii|iv|3|4)(x| hdf| monochrome)?|gr digital)$').hasMatch(value)) { return brandById('ricoh'); }
    if (RegExp(r'^(x1d|x2d|907x)( |$)').hasMatch(value)) { return brandById('hasselblad'); }
    return null;
  }

  static bool matches(String query, String? brandId) {
    final brand = brandById(brandId);
    if (brand == null) return query.trim().isEmpty;
    final terms = _normalize(query).split(' ').where((x) => x.isNotEmpty);
    final text = _normalize([brand.id, brand.name, brand.englishName,
      ...brand.aliases,
      ...logosForBrand(brandId).map((logo) => logo.sourceName),
      ...bodies.where((body) => body.brandId == brandId).map((body) => body.sourceName),
    ].join(' '));
    return terms.every(text.contains);
  }
}
'''
    catalogue.parent.mkdir(parents=True,exist_ok=True)
    if catalogue.exists() and 'Generated by tool/import_photoby_brand_assets.py' not in catalogue.read_text():
        raise RuntimeError(f'Refusing to overwrite a non-generated catalogue {catalogue}')
    catalogue.write_text(s)
    print(json.dumps({'copied_counts':provenance['counts'],'missing':missing,'catalogue':str(catalogue),'manifest':str(manifest)},ensure_ascii=False,indent=2))


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source',type=Path,default=DEFAULT_SOURCE)
    args=parser.parse_args()
    generate(args.source,ROOT/'assets/brands',ROOT/'lib/core/brand_catalog.dart')


if __name__ == '__main__':
    main()
