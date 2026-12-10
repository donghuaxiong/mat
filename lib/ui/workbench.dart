import 'dart:async';
import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/material.dart';

import 'glass.dart';
import 'package:flutter/services.dart';

import '../core/frame_renderer.dart';
import '../core/models.dart';
import '../core/workspace.dart';
import '../platform/photo_platform.dart';
import 'collage_dialog.dart';
import 'desk_theme.dart';
import 'export_variants_dialog.dart';
import 'inspector.dart';
import 'preset_library.dart';
import 'proof.dart';

class Workbench extends StatefulWidget {
  const Workbench({
    super.key,
    required this.work,
    this.systemIntegration = true,
  });
  final Workspace work;
  final bool systemIntegration;
  @override
  State<Workbench> createState() => _WorkbenchState();
}

class _WorkbenchState extends State<Workbench> {
  bool _panelOpen = true;
  bool _photosOpen = false;
  Workspace get w => widget.work;
  bool _hoverDrop = false;
  final Map<String, Uint8List> _dropScopes = {};
  bool _exportDialogOpen = false;
  bool _collageOpen = false;
  MacPhotoPlatform? _finderPlatform;
  final Set<String> _finderPending = {};
  bool _finderScheduled = false;
  bool _finderAccepting = false;
  bool _syncOpen = false;
  bool _presetsOpen = false;
  // Mobile bottom sheet: 0 photos, 1 templates, 2 inspector, null collapsed.

  @override
  void initState() {
    super.initState();
    final platform = w.platform;
    if (widget.systemIntegration &&
        Platform.isMacOS &&
        platform is MacPhotoPlatform) {
      _finderPlatform = platform;
      w.addListener(_scheduleFinderImports);
      commandsChannel.setMethodCallHandler((call) async {
        if (call.method == 'openFilesAvailable') await _takeFinderFiles();
      });
      unawaited(_takeFinderFiles());
    }
  }

  Future<void> _takeFinderFiles() async {
    final platform = _finderPlatform;
    if (platform == null || !mounted) return;
    try {
      final paths = await platform.takePendingOpenFiles();
      if (!mounted) {
        await platform.releaseFinderOpenFiles(paths);
        return;
      }
      _finderPending.addAll(paths);
      _scheduleFinderImports();
    } on MissingPluginException {
      // AppKit may be unavailable when the workbench is embedded.
    } catch (e) {
      if (mounted) w.note('Finder 导入失败：${stringifyError(e)}');
    }
  }

  void _scheduleFinderImports() {
    if (_finderPending.isEmpty ||
        !mounted ||
        w.busy ||
        _finderAccepting ||
        _finderScheduled ||
        _exportDialogOpen ||
        _collageOpen ||
        _syncOpen ||
        _presetsOpen) {
      return;
    }
    _finderScheduled = true;
    scheduleMicrotask(() async {
      _finderScheduled = false;
      if (!mounted ||
          w.busy ||
          _finderAccepting ||
          _finderPending.isEmpty ||
          _exportDialogOpen ||
          _collageOpen ||
          _syncOpen ||
          _presetsOpen) {
        return;
      }
      final batch = _finderPending.toList();
      _finderPending.clear();
      _finderAccepting = true;
      try {
        await w.importFiles(batch);
      } finally {
        final retained = mounted
            ? w.photos.map((p) => p.source.path).toSet()
            : <String>{};
        _releaseFinderScopes(
          batch.where((p) => !retained.contains(p)).toList(),
        );
        _finderAccepting = false;
        _scheduleFinderImports();
      }
    });
  }

  void _releaseFinderScopes(List<String> paths) {
    final platform = _finderPlatform;
    if (platform != null && paths.isNotEmpty) {
      unawaited(
        platform.releaseFinderOpenFiles(paths).catchError((Object _) {}),
      );
    }
  }

  Future<void> _openPresets() async {
    if (_presetsOpen ||
        _collageOpen ||
        _syncOpen ||
        _exportDialogOpen ||
        w.busy) {
      return;
    }
    _presetsOpen = true;
    try {
      await showPresetLibrary(context, w);
    } finally {
      _presetsOpen = false;
      _scheduleFinderImports();
    }
  }

  void _releaseDropScope(String path) {
    final mark = _dropScopes.remove(path);
    if (mark == null) return;
    unawaited(
      DesktopDrop.instance
          .stopAccessingSecurityScopedResource(bookmark: mark)
          .then<void>((_) {}, onError: (_) {}),
    );
  }

  Future<void> _batchAction(_BatchAction action) async {
    if (w.busy || w.current == null) return;
    if (action == _BatchAction.collage) {
      await _openCollage();
      return;
    }
    if (action == _BatchAction.synchronize) {
      await _syncDialog();
      return;
    }
    if (action == _BatchAction.markCurrent) {
      w.toggleMarked(w.current!);
      return;
    }
    if (action == _BatchAction.markAll || action == _BatchAction.clearMarks) {
      w.markBatch(action == _BatchAction.markAll);
      return;
    }
    if (action == _BatchAction.remove) {
      final path = w.current!.source.path;
      w.removeCurrent();
      _releaseDropScope(path);
      _releaseFinderScopes([path]);
      return;
    }
    final confirmed = await showGlassDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('清空批次？'),
        content: const Text('只移出列表，不删除原图。当前样式会保留。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('清空批次'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true || w.busy) return;
    final cleared = w.photos.map((p) => p.source.path).toList();
    w.clearBatch();
    _releaseFinderScopes(cleared);
    for (final path in _dropScopes.keys.toList()) {
      _releaseDropScope(path);
    }
  }

  Future<void> _openCollage() async {
    if (w.busy ||
        w.photos.length < 2 ||
        _exportDialogOpen ||
        _collageOpen ||
        _syncOpen ||
        _presetsOpen) {
      return;
    }
    _collageOpen = true;
    try {
      await showCollageDialog(context, w);
    } finally {
      _collageOpen = false;
      _scheduleFinderImports();
    }
  }

  Future<void> _syncDialog() async {
    final photo = w.current;
    if (photo == null ||
        w.busy ||
        w.photos.length < 2 ||
        _syncOpen ||
        _collageOpen ||
        _exportDialogOpen ||
        _presetsOpen) {
      return;
    }
    _syncOpen = true;
    try {
      bool text = false, position = false, fields = false, template = false;
      bool markedOnly = w.markedCount > 0 && w.markedCount < w.photos.length;
      final allowPosition = w.editableStyleFor(photo).markLayout != null;
      final count = photo.manualFields.length;
      final result =
          await showGlassDialog<
            ({
              bool text,
              bool position,
              bool fields,
              bool template,
              bool markedOnly,
            })
          >(
            context: context,
            builder: (context) => StatefulBuilder(
              builder: (context, update) => AlertDialog(
                title: const Text('批量应用当前照片设置'),
                scrollable: true,
                content: SizedBox(
                  width: dialogWidth(context, 365),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text('只复制选中的设置，不复制别张照片的原始拍摄数据。'),
                      if (w.markedCount > 0) ...[
                        const SizedBox(height: 8),
                        DeskSegments(
                          value: markedOnly,
                          choices: [
                            DeskSegment(false, '整组 · ${w.photos.length} 张'),
                            DeskSegment(true, '勾选 · ${w.markedCount} 张'),
                          ],
                          onChanged: (v) => update(() => markedOnly = v),
                        ),
                      ],
                      CheckboxListTile(
                        title: const Text('当前模板'),
                        contentPadding: EdgeInsets.zero,
                        value: template,
                        onChanged: (v) => update(() => template = v == true),
                      ),
                      CheckboxListTile(
                        title: const Text('署名和副标题'),
                        contentPadding: EdgeInsets.zero,
                        value: text,
                        onChanged: (v) => update(() => text = v == true),
                      ),
                      CheckboxListTile(
                        title: const Text('图内水印位置'),
                        contentPadding: EdgeInsets.zero,
                        value: position,
                        onChanged: allowPosition
                            ? (v) => update(() => position = v == true)
                            : null,
                      ),
                      CheckboxListTile(
                        title: Text('手动填写的拍摄字段（$count 项）'),
                        contentPadding: EdgeInsets.zero,
                        value: fields,
                        onChanged: count > 0
                            ? (v) => update(() => fields = v == true)
                            : null,
                      ),
                    ],
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('取消'),
                  ),
                  FilledButton(
                    onPressed: text || position || fields || template
                        ? () => Navigator.pop(context, (
                            text: text,
                            position: position,
                            fields: fields,
                            template: template,
                            markedOnly: markedOnly,
                          ))
                        : null,
                    child: Text(
                      '应用到 ${markedOnly ? w.markedCount : w.photos.length} 张',
                    ),
                  ),
                ],
              ),
            ),
          );
      if (!mounted || result == null || w.current != photo) return;
      w.syncCurrent(
        text: result.text,
        position: result.position,
        fields: result.fields,
        template: result.template,
        markedOnly: result.markedOnly,
      );
    } finally {
      _syncOpen = false;
      _scheduleFinderImports();
    }
  }

  Future<void> _acceptDrop(DropDoneDetails event) async {
    if (w.busy ||
        _exportDialogOpen ||
        _collageOpen ||
        _syncOpen ||
        _presetsOpen) {
      return;
    }
    final paths = <String>[];
    for (final item in event.files) {
      final mark = item.extraAppleBookmark;
      if (Platform.isMacOS &&
          mark != null &&
          mark.isNotEmpty &&
          !_dropScopes.containsKey(item.path)) {
        try {
          if (await DesktopDrop.instance.startAccessingSecurityScopedResource(
            bookmark: mark,
          )) {
            if (mounted) {
              _dropScopes[item.path] = mark;
            } else {
              await DesktopDrop.instance.stopAccessingSecurityScopedResource(
                bookmark: mark,
              );
              return;
            }
          }
        } catch (_) {
          // A file already readable via the system may not need a scope.
          // The platform adapter reports a real read error per file.
        }
      }
      paths.add(item.path);
    }
    if (mounted) await w.importFiles(paths);
  }

  @override
  void dispose() {
    _search.dispose();
    _pager.dispose();
    if (_finderPlatform != null) {
      _releaseFinderScopes(
        {..._finderPending, ...w.photos.map((p) => p.source.path)}.toList(),
      );
      _finderPending.clear();
      w.removeListener(_scheduleFinderImports);
      commandsChannel.setMethodCallHandler(null);
    }
    for (final mark in _dropScopes.values) {
      unawaited(
        DesktopDrop.instance
            .stopAccessingSecurityScopedResource(bookmark: mark)
            .then<void>((_) {}, onError: (_) {}),
      );
    }
    super.dispose();
  }

  bool get _mobile => Platform.isAndroid || Platform.isIOS;

  _MobilePage _page = _MobilePage.gallery;
  int _galleryTab = 0;
  int _editorTab = 0;
  int _previewIndex = 0;
  final TextEditingController _search = TextEditingController();
  final PageController _pager = PageController();
  /// Paths already ticked off in the current review pass. Pruned against the
  /// live batch on every open, so it never outlives the photos it describes.
  final Set<String> _reviewed = {};

  Widget _mobileBody(BuildContext context, DeskColors c, BoxConstraints box) {
    return ColoredBox(
      color: _Ink.bg,
      child: switch (_page) {
        _MobilePage.gallery => _mobileGallery(context),
        _MobilePage.pick => _mobilePick(context),
        _MobilePage.preview => _mobilePreview(context),
        _MobilePage.editor => _mobileEditor(context, box),
      },
    );
  }

  /// Home is the template wall. The greeting scrolls away; the filters and the
  /// search field stay pinned, because with 248 templates the list is long.
  Widget _mobileGallery(BuildContext context) {
    final favorite = w.favoriteTemplates;
    final query = _search.text.trim().toLowerCase();
    final base = _galleryTab == 0
        ? FrameTemplate.all
        : FrameTemplate.all.where((t) => favorite.contains(t.id)).toList();
    final listed = query.isEmpty
        ? base
        : base
              .where((t) => t.searchText.toLowerCase().contains(query))
              .toList();
    final recent = w.recentTemplates
        .map(FrameTemplate.byId)
        .take(8)
        .toList();
    final searching = query.isNotEmpty;
    final groups = <String, List<FrameTemplate>>{};
    for (final template in listed) {
      groups.putIfAbsent(template.category, () => []).add(template);
    }

    Widget section(String title, List<Widget> kids) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _MatSectionTitle(title),
        const SizedBox(height: 10),
        ...kids,
        const SizedBox(height: 24),
      ],
    );

    return SafeArea(
      bottom: false,
      child: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      '你好，摄影师！',
                      style: TextStyle(
                        color: _Ink.text,
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                        height: 1.1,
                      ),
                    ),
                  ),
                  _MatIconButton(
                    icon: Icons.tune,
                    tooltip: '预设与模板管理',
                    onTap: w.busy ? null : _openPresets,
                  ),
                ],
              ),
            ),
          ),
          SliverPersistentHeader(
            pinned: true,
            delegate: _MatStickyHeader(
              height: 92,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        _MatTab(
                          '全部水印',
                          selected: _galleryTab == 0,
                          onTap: () => setState(() => _galleryTab = 0),
                        ),
                        const SizedBox(width: 18),
                        _MatTab(
                          '我的收藏',
                          selected: _galleryTab == 1,
                          onTap: () => setState(() => _galleryTab = 1),
                        ),
                        const Spacer(),
                        // Kept in the pinned bar: the greeting scrolls away and
                        // took the only import entry point with it.
                        _MatIconButton(
                          icon: Icons.add_photo_alternate_outlined,
                          tooltip: '导入照片',
                          onTap: w.busy ? null : w.chooseAndImport,
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    _MatSearchField(
                      controller: _search,
                      onChanged: (_) => setState(() {}),
                    ),
                  ],
                ),
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            sliver: SliverList(
              delegate: SliverChildListDelegate([
                if (!searching && w.photos.isNotEmpty) ...[
                  _MatContinueCard(
                    count: w.photos.length,
                    template: w.style.template,
                    onTap: () => setState(() => _page = _MobilePage.editor),
                  ),
                  const SizedBox(height: 20),
                ],
                if (!searching && recent.isNotEmpty)
                  section('最近使用', [
                    _MatRecentRow(
                      templates: recent,
                      favorite: favorite,
                      onTap: _pickTemplate,
                      activeId: w.photos.isEmpty ? null : w.style.template.id,
                    ),
                  ]),
                if (searching)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: Text(
                      '找到 ${listed.length} 个模板',
                      style: const TextStyle(color: _Ink.muted, fontSize: 12),
                    ),
                  ),
                for (final entry in groups.entries)
                  section(entry.key, [
                    _MatGrid(
                      templates: entry.value,
                      favorite: favorite,
                      onTap: _pickTemplate,
                      activeId: w.photos.isEmpty
                          ? null
                          : w.style.template.id,
                    ),
                  ]),
                if (listed.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 56),
                    child: Center(
                      child: Text(
                        searching ? '没有匹配的模板' : '还没有收藏的模板',
                        style: const TextStyle(color: _Ink.muted, fontSize: 14),
                      ),
                    ),
                  ),
              ]),
            ),
          ),
        ],
      ),
    );
  }

  void _pickTemplate(FrameTemplate template) {
    w.useTemplate(template.id);
    setState(() {
      // With a batch already loaded the photos are the stable context and the
      // template is the thing being swapped: no reason to walk back through
      // photo selection every time.
      _page = w.photos.isEmpty ? _MobilePage.pick : _MobilePage.editor;
      _editorTab = 0;
    });
  }

  Widget _mobilePick(BuildContext context) {
    final total = w.photos.length;
    final marked = w.markedCount;
    return SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 10, 4),
            child: Row(
              children: [
                _MatIconButton(
                  icon: Icons.chevron_left,
                  tooltip: '返回模板',
                  onTap: () => setState(() => _page = _MobilePage.gallery),
                ),
                Expanded(
                  child: PopupMenuButton<String>(
                    tooltip: '批次操作',
                    color: _Ink.panel,
                    position: PopupMenuPosition.under,
                    onSelected: (value) {
                      if (value == 'all') w.markBatch(true);
                      if (value == 'none') w.markBatch(false);
                      if (value == 'collage') _openCollage();
                      if (value == 'import') w.chooseAndImport();
                      if (value == 'clear') w.clearBatch();
                    },
                    itemBuilder: (context) => [
                      const PopupMenuItem(value: 'all', child: Text('全选照片')),
                      const PopupMenuItem(value: 'none', child: Text('取消全选')),
                      const PopupMenuDivider(),
                      PopupMenuItem(
                        value: 'collage',
                        enabled: total >= 2 && !w.busy,
                        child: const Text('拼成一张'),
                      ),
                      const PopupMenuItem(
                        value: 'import',
                        child: Text('导入更多照片'),
                      ),
                      const PopupMenuItem(
                        value: 'clear',
                        child: Text('清空当前批次'),
                      ),
                    ],
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          total == 0 ? '选择照片' : '当前批次 · $total 张',
                          style: const TextStyle(
                            color: _Ink.text,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(width: 2),
                        const Icon(
                          Icons.expand_more,
                          color: _Ink.muted,
                          size: 18,
                        ),
                      ],
                    ),
                  ),
                ),
                _MatIconButton(
                  icon: Icons.add,
                  tooltip: '导入照片',
                  onTap: w.busy ? null : w.chooseAndImport,
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: _Ink.line),
          Expanded(
            child: total == 0
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.photo_library_outlined,
                          color: _Ink.muted,
                          size: 34,
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          '还没有照片',
                          style: TextStyle(color: _Ink.muted, fontSize: 14),
                        ),
                        const SizedBox(height: 16),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: _Ink.gold,
                            foregroundColor: _Ink.onGold,
                            minimumSize: const Size(140, 44),
                          ),
                          onPressed: w.busy ? null : w.chooseAndImport,
                          child: const Text('导入照片'),
                        ),
                      ],
                    ),
                  )
                : GridView.builder(
                    padding: const EdgeInsets.all(4),
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 4,
                          mainAxisSpacing: 4,
                          crossAxisSpacing: 4,
                          childAspectRatio: .78,
                        ),
                    itemCount: total + 1,
                    itemBuilder: (context, index) {
                      if (index == total) {
                        return _MatAddCell(
                          onTap: w.busy ? null : w.chooseAndImport,
                        );
                      }
                      final photo = w.photos[index];
                      return _MatPhotoCell(
                        photo: photo,
                        order: w.markedPhotos.indexOf(photo),
                        reviewed: _reviewed.contains(photo.source.path),
                        onTap: () => w.toggleMarked(photo),
                      );
                    },
                  ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            decoration: const BoxDecoration(
              color: _Ink.panel,
              border: Border(top: BorderSide(color: _Ink.line)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: marked == 0 ? null : _openPreview,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: _Ink.text,
                      disabledForegroundColor: _Ink.muted,
                      side: BorderSide(
                        color: marked == 0 ? _Ink.line : _Ink.gold,
                      ),
                      minimumSize: const Size(0, 46),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(9),
                      ),
                    ),
                    child: Text('预览($marked)'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: FilledButton(
                    onPressed: marked == 0
                        ? null
                        : () => setState(() {
                            _page = _MobilePage.editor;
                            _editorTab = 0;
                          }),
                    style: FilledButton.styleFrom(
                      backgroundColor: _Ink.gold,
                      foregroundColor: _Ink.onGold,
                      disabledBackgroundColor: _Ink.line,
                      disabledForegroundColor: _Ink.muted,
                      minimumSize: const Size(0, 46),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(9),
                      ),
                    ),
                    child: Text('批量添加($marked/$total)'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Phone replacements for the desktop menus: collage and the export report
  /// have no other entry point on a small screen.
  Future<void> _mobileActions() async {
    final collageReady = w.photos.length >= 2 && !w.busy;
    final multiReady = w.photos.isNotEmpty && !w.busy;
    final hasReport = w.lastReport != null;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black54,
      builder: (sheetContext) => Container(
        decoration: const BoxDecoration(
          color: _Ink.panel,
          borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
        ),
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(sheetContext).padding.bottom + 8,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: _Ink.line,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 8),
            _MatAction(
              icon: Icons.grid_view_rounded,
              label: '拼图',
              meta: collageReady ? '把选中的照片拼成一张' : '需要至少 2 张照片',
              onTap: collageReady
                  ? () {
                      Navigator.of(sheetContext).pop();
                      _openCollage();
                    }
                  : null,
            ),
            _MatAction(
              icon: Icons.photo_size_select_large,
              label: '多规格导出',
              meta: multiReady ? '一次导出多套尺寸' : '批次里还没有照片',
              onTap: multiReady
                  ? () {
                      Navigator.of(sheetContext).pop();
                      _mobileMultiExport();
                    }
                  : null,
            ),
            _MatAction(
              icon: Icons.swap_horiz_rounded,
              label: '模板与预设',
              meta: '导入、导出个人模板',
              onTap: () {
                Navigator.of(sheetContext).pop();
                _openPresets();
              },
            ),
            _MatAction(
              icon: Icons.receipt_long_outlined,
              label: '上次导出报告',
              meta: hasReport ? '查看每张的处理结果' : '还没有导出过',
              onTap: hasReport
                  ? () {
                      Navigator.of(sheetContext).pop();
                      _showReport(w.lastReport!);
                    }
                  : null,
            ),
            const SizedBox(height: 6),
          ],
        ),
      ),
    );
  }

  /// Same spec picker as the desktop, minus the surrounding export dialog: on
  /// a phone the batch is already chosen, so the only open question is which
  /// sizes to write.
  Future<void> _mobileMultiExport() async {
    final targets = w.markedPhotos.isEmpty
        ? w.photos.toList(growable: false)
        : w.markedPhotos.toList(growable: false);
    if (targets.isEmpty) return;
    final selection = await showExportVariantsDialog(
      context,
      work: w,
      photos: targets,
    );
    if (!mounted || selection == null) return;
    try {
      final report = await w.exportMultiple(
        targets,
        variants: selection.variants,
        directory: selection.directory,
        filenameStem: selection.filenameStem,
      );
      if (mounted) await _showReport(report);
    } catch (e) {
      if (mounted) w.note('导出失败：${stringifyError(e)}');
    }
  }

  void _openPreview() {
    final marked = w.markedPhotos;
    if (marked.isEmpty) return;
    _reviewed.retainWhere(
      (path) => w.photos.any((photo) => photo.source.path == path),
    );
    final index = w.photos.indexOf(marked.first);
    if (index >= 0) w.select(index);
    setState(() {
      _previewIndex = 0;
      _page = _MobilePage.preview;
    });
    if (_pager.hasClients) {
      _pager.jumpToPage(0);
    }
  }

  /// The check means "this frame is fine, move on". On the last frame it
  /// closes the review and reports how much was ticked off, so the action has
  /// a visible result instead of silently advancing.
  void _confirmCurrent() {
    final marked = w.markedPhotos;
    if (marked.isEmpty) return;
    final index = _previewIndex.clamp(0, marked.length - 1);
    final photo = marked[index];
    setState(() => _reviewed.add(photo.source.path));
    if (index < marked.length - 1) {
      _pager.nextPage(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
      return;
    }
    final done = marked
        .where((photo) => _reviewed.contains(photo.source.path))
        .length;
    setState(() => _page = _MobilePage.pick);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          // Clear the fixed action bar, otherwise the report covers the very
          // buttons it is reporting about.
          margin: const EdgeInsets.fromLTRB(12, 0, 12, 78),
          backgroundColor: _Ink.card,
          content: Text(
            '已确认 $done/${marked.length} 张',
            style: const TextStyle(color: _Ink.text, fontSize: 13),
          ),
          duration: const Duration(seconds: 2),
        ),
      );
  }

  void _showPreviewAt(int position) {
    final marked = w.markedPhotos;
    if (position < 0 || position >= marked.length) return;
    final index = w.photos.indexOf(marked[position]);
    if (index >= 0) w.select(index);
    setState(() => _previewIndex = position);
  }

  /// One photo at a time: swipe to page, the gold check confirms and advances.
  Widget _mobilePreview(BuildContext context) {
    final marked = w.markedPhotos;
    if (marked.isEmpty) {
      return _mobilePick(context);
    }
    final index = _previewIndex.clamp(0, marked.length - 1);
    final reviewed = marked
        .where((photo) => _reviewed.contains(photo.source.path))
        .length;
    return SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 6, 10, 6),
            child: Row(
              children: [
                _MatIconButton(
                  icon: Icons.close,
                  tooltip: '返回选择',
                  onTap: () => setState(() => _page = _MobilePage.pick),
                ),
                Expanded(
                  child: Center(
                    child: Text(
                      reviewed == 0
                          ? '${index + 1} / ${marked.length}'
                          : '${index + 1} / ${marked.length} · 已确认 $reviewed',
                      style: const TextStyle(
                        color: _Ink.muted,
                        fontSize: 13,
                        letterSpacing: .3,
                      ),
                    ),
                  ),
                ),
                GestureDetector(
                  onTap: _confirmCurrent,
                  behavior: HitTestBehavior.opaque,
                  child: Container(
                    width: 36,
                    height: 36,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(
                      color: _Ink.gold,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.check,
                      color: _Ink.onGold,
                      size: 20,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: PageView.builder(
              controller: _pager,
              itemCount: marked.length,
              onPageChanged: _showPreviewAt,
              itemBuilder: (context, position) {
                final photo = marked[position];
                final style = w.styleFor(photo);
                final size = FrameGeometry.resolve(
                  photo.displayed,
                  style,
                  secondaryPhoto: w.brandSecondaryFor(photo)?.displayed,
                  thirdPhoto: w.brandThirdFor(photo)?.displayed,
                ).outputSize(null);
                return Padding(
                  padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
                  child: Center(
                    child: AspectRatio(
                      aspectRatio: size.width / size.height,
                      child: Proof(
                        key: ObjectKey(photo),
                        entry: photo,
                        secondaryEntry: w.brandSecondaryFor(photo),
                        thirdEntry: w.brandThirdFor(photo),
                        style: style,
                        logo: w.logo,
                        onStage: true,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          SizedBox(
            height: 74,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              scrollDirection: Axis.horizontal,
              itemCount: marked.length,
              separatorBuilder: (context, i) => const SizedBox(width: 6),
              itemBuilder: (context, i) {
                final photo = marked[i];
                return GestureDetector(
                  onTap: () => _pager.animateToPage(
                    i,
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOut,
                  ),
                  child: Container(
                    width: 52,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(
                        color: i == index ? _Ink.gold : _Ink.line,
                        width: i == index ? 2 : 1,
                      ),
                    ),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: ColoredBox(
                            color: _Ink.bg,
                            child: RawImage(
                              image: photo.thumb,
                              fit: BoxFit.contain,
                            ),
                          ),
                        ),
                        if (_reviewed.contains(photo.source.path))
                          Positioned(
                            right: 2,
                            bottom: 2,
                            child: Container(
                              width: 13,
                              height: 13,
                              alignment: Alignment.center,
                              decoration: const BoxDecoration(
                                color: _Ink.gold,
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.check,
                                size: 9,
                                color: _Ink.onGold,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _mobileEditor(BuildContext context, BoxConstraints box) {
    final photo = w.current;
    final style = photo == null ? w.style : w.editableStyleFor(photo);
    const tabs = ['模板', '标识', '文字', '细节', '参数'];
    final panelHeight = (box.maxHeight * .42).clamp(240.0, 430.0);
    final size = photo == null
        ? null
        : FrameGeometry.resolve(
            photo.displayed,
            style,
            secondaryPhoto: w.brandSecondaryFor(photo)?.displayed,
            thirdPhoto: w.brandThirdFor(photo)?.displayed,
          ).outputSize(null);
    final position = photo == null ? -1 : w.photos.indexOf(photo);

    return SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 10, 4),
            child: Row(
              children: [
                _MatIconButton(
                  icon: Icons.chevron_left,
                  tooltip: '返回选择',
                  onTap: () => setState(() => _page = _MobilePage.pick),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        style.template.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: _Ink.text,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        position < 0
                            ? style.template.category
                            : '${style.template.category} · 第 ${position + 1}/'
                                  '${w.photos.length} 张',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: _Ink.muted,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
                _MatIconButton(
                  icon: Icons.more_horiz,
                  tooltip: '更多操作',
                  onTap: w.busy ? null : _mobileActions,
                ),
                FilledButton(
                  onPressed: w.canExport && !w.importing ? _exportDialog : null,
                  style: FilledButton.styleFrom(
                    backgroundColor: _Ink.gold,
                    foregroundColor: _Ink.onGold,
                    disabledBackgroundColor: _Ink.line,
                    disabledForegroundColor: _Ink.muted,
                    minimumSize: const Size(68, 36),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(9),
                    ),
                  ),
                  child: const Text('导出'),
                ),
              ],
            ),
          ),
          Expanded(
            child: Stack(
              children: [
                Positioned.fill(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(10, 2, 10, 8),
                    child: photo == null || size == null
                        ? const SizedBox.shrink()
                        : Center(
                            child: AspectRatio(
                              aspectRatio: size.width / size.height,
                              child: Proof(
                                key: ObjectKey(photo),
                                entry: photo,
                                secondaryEntry: w.brandSecondaryFor(photo),
                                thirdEntry: w.brandThirdFor(photo),
                                style: style,
                                logo: w.logo,
                                original: w.original,
                                onStage: true,
                                onMoveWatermark: w.busy
                                    ? null
                                    : w.moveCurrentMark,
                              ),
                            ),
                          ),
                  ),
                ),
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: _StatusPill(
                    work: w,
                    onReport: _showReport,
                    onImportErrors: _importErrors,
                  ),
                ),
              ],
            ),
          ),
          Container(
            height: panelHeight,
            decoration: const BoxDecoration(
              color: _Ink.panel,
              borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
            ),
            child: _editorTab == 0
                ? _MatTemplatePanel(
                    work: w,
                    onTap: (template) => w.useTemplate(template.id),
                  )
                : Inspector(
                    work: w,
                    width: box.maxWidth,
                    onPresetLibrary: _openPresets,
                    sections: switch (_editorTab) {
                      1 => const {'模板'},
                      2 => const {'文字'},
                      3 => const {'细节'},
                      _ => const {'参数'},
                    },
                  ),
          ),
          Container(
            color: _Ink.panel,
            child: Row(
              children: [
                for (var i = 0; i < tabs.length; i++)
                  Expanded(
                    child: InkWell(
                      onTap: () => setState(() => _editorTab = i),
                      child: SizedBox(
                        height: 48,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              tabs[i],
                              style: TextStyle(
                                color: _editorTab == i ? _Ink.gold : _Ink.muted,
                                fontSize: 13,
                                fontWeight: _editorTab == i
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                              ),
                            ),
                            const SizedBox(height: 5),
                            AnimatedContainer(
                              duration: const Duration(milliseconds: 160),
                              width: _editorTab == i ? 16 : 0,
                              height: 2,
                              decoration: BoxDecoration(
                                color: _Ink.gold,
                                borderRadius: BorderRadius.circular(1),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static const _themes = [
    DeskSegment(Appearance.light, '亮色', Icons.light_mode_outlined),
    DeskSegment(Appearance.dark, '暗色', Icons.dark_mode_outlined),
  ];

  String _outputSize(List<PhotoEntry> targets, int? maxLongEdge) {
    if (targets.isEmpty) return '没有可导出的照片';
    final sizes = targets.map(
      (p) => FrameGeometry.resolve(
        p.displayed,
        w.styleFor(p),
        secondaryPhoto: w.brandSecondaryFor(p)?.displayed,
        thirdPhoto: w.brandThirdFor(p)?.displayed,
      ).outputSize(maxLongEdge),
    );
    final widths = sizes.map((s) => s.width.round()).toList()..sort();
    final heights = sizes.map((s) => s.height.round()).toList()..sort();
    String extent(List<int> values) => values.first == values.last
        ? '${values.first}'
        : '${values.first}–${values.last}';
    final mixed = widths.first != widths.last || heights.first != heights.last;
    return '成片尺寸 ${extent(widths)} × ${extent(heights)} px${mixed ? ' · 按每张构图' : ''}';
  }

  Future<void> _exportDialog() async {
    if (!w.canExport ||
        w.importing ||
        _exportDialogOpen ||
        _collageOpen ||
        _syncOpen ||
        _presetsOpen) {
      return;
    }
    setState(() => _exportDialogOpen = true);
    final currentTemplate = w.current == null
        ? w.style.template
        : w.editableStyleFor(w.current!).template;
    var scope =
        currentTemplate is BrandWatermarkTemplate &&
            currentTemplate.requiresSecondPhoto &&
            w.style.border
        ? _ExportScope.current
        : _ExportScope.all;
    final triptych = w.currentNeedsThirdPhoto;
    bool metadata = true;
    OutputFormat format = OutputFormat.jpeg;
    int jpegQuality = 95;
    int boundedEdge = 0;
    String customEdge = '';
    String filename = '';
    String? folder;
    String? error;
    bool choosing = false;
    if (_mobile) {
      try {
        folder = await w.platform.suggestedExportDirectory();
      } catch (_) {
        // The picker stays available when the default folder is unknown.
      }
      if (!mounted) return;
    }
    final config = await showGlassDialog<_ExportRequest>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) {
          final c = DeskColors.of(context);
          final targets = switch (scope) {
            _ExportScope.all => w.photos,
            _ExportScope.marked => w.markedPhotos,
            _ExportScope.current => <PhotoEntry>[?w.current],
          };
          final containsTriptych = targets.any(w.triptychFor);
          final inputsInvalid =
              (containsTriptych && targets.length != 1) ||
              targets.any(
                (entry) => w.triptychFor(entry) && !w.brandInputsReady(entry),
              );
          final containsPair = targets.any((entry) {
            final candidate = w.editableStyleFor(entry);
            return candidate.border &&
                candidate.template is BrandWatermarkTemplate &&
                (candidate.template as BrandWatermarkTemplate)
                    .requiresSecondPhoto;
          });
          final hdr = targets.any((p) => p.source.hdr);
          final maxLongEdge = boundedEdge == 0
              ? null
              : (boundedEdge == -1
                    ? int.tryParse(customEdge.trim())
                    : boundedEdge);
          final edgeInvalid =
              boundedEdge == -1 &&
              (maxLongEdge == null || maxLongEdge < 256 || maxLongEdge > 12000);
          final oversized = targets
              .where(
                (p) => !FrameGeometry.resolve(
                  p.displayed,
                  w.styleFor(p),
                  secondaryPhoto: w.brandSecondaryFor(p)?.displayed,
                  thirdPhoto: w.brandThirdFor(p)?.displayed,
                ).supportsOutput(edgeInvalid ? null : maxLongEdge),
              )
              .length;
          return AlertDialog(
            title: const Text('导出成片'),
            scrollable: true,
            content: SizedBox(
              width: dialogWidth(context, 400),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (inputsInvalid)
                    Text('多照片模板需要不同的完整输入；索尼三片页请只导出当前组合。', style: c.meta(11)),
                  Text('导出范围', style: c.label(12, FontWeight.w600)),
                  const SizedBox(height: 7),
                  DeskSegments(
                    choices: [
                      if (!triptych)
                        DeskSegment(
                          _ExportScope.all,
                          '整组 · ${w.photos.length} 张',
                        ),
                      if (!triptych &&
                          (w.markedCount > 0 || scope == _ExportScope.marked))
                        DeskSegment(
                          _ExportScope.marked,
                          '已勾选 · ${w.markedCount} 张',
                        ),
                      DeskSegment(
                        _ExportScope.current,
                        triptych ? '当前三片组合' : '当前照片',
                      ),
                    ],
                    value: scope,
                    onChanged: (v) => update(() => scope = v),
                  ),
                  const SizedBox(height: 7),
                  Text(
                    _outputSize(targets, edgeInvalid ? null : maxLongEdge),
                    key: const Key('export-size'),
                    style: c.meta(12),
                  ),
                  if (oversized > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 5),
                      child: Text(
                        '$oversized 张超出尺寸上限，可限制最长边或减小边框。',
                        style: TextStyle(color: c.danger, fontSize: 12),
                      ),
                    ),
                  const SizedBox(height: 17),
                  Text('文件格式', style: c.label(12, FontWeight.w600)),
                  const SizedBox(height: 7),
                  DeskSegments(
                    choices: [
                      for (final f in OutputFormat.values)
                        DeskSegment(f, f.label),
                    ],
                    value: format,
                    onChanged: (v) => update(() => format = v),
                  ),
                  if (format.lossy) ...[
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${format.label} 画质',
                            style: c.label(12, FontWeight.w600),
                          ),
                        ),
                        Text('$jpegQuality%', style: c.meta()),
                      ],
                    ),
                    SizedBox(
                      height: 25,
                      child: Slider(
                        key: const Key('jpeg-quality'),
                        min: 55,
                        max: 100,
                        divisions: 9,
                        value: jpegQuality.toDouble(),
                        semanticFormatterCallback: (value) =>
                            '${value.round()}%',
                        onChanged: (value) =>
                            update(() => jpegQuality = value.round()),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  GlassDropdown(
                    value: boundedEdge,
                    label: '导出尺寸',
                    items: const [
                      DropdownMenuItem(value: 0, child: Text('原尺寸（不缩放）')),
                      DropdownMenuItem(
                        value: 1024,
                        child: Text('最长边 ≤ 1024 px'),
                      ),
                      DropdownMenuItem(
                        value: 2048,
                        child: Text('最长边 ≤ 2048 px'),
                      ),
                      DropdownMenuItem(
                        value: 4096,
                        child: Text('最长边 ≤ 4096 px'),
                      ),
                      DropdownMenuItem(value: -1, child: Text('自定义最长边')),
                    ],
                    onChanged: (v) => update(() => boundedEdge = v ?? 0),
                  ),
                  if (boundedEdge == -1)
                    TextFormField(
                      initialValue: customEdge,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: InputDecoration(
                        labelText: '256–12000 px',
                        errorText: edgeInvalid && customEdge.isNotEmpty
                            ? '请输入有效尺寸'
                            : null,
                      ),
                      onChanged: (v) => update(() => customEdge = v),
                    ),
                  const SizedBox(height: 8),
                  TextField(
                    decoration: const InputDecoration(
                      labelText: '自定义文件名（可选）',
                      hintText: '默认用原文件名，批量自动编号',
                      counterText: '',
                    ),
                    maxLength: 60,
                    onChanged: (v) => update(() => filename = v),
                  ),
                  const SizedBox(height: 15),
                  Row(
                    children: [
                      Checkbox(
                        value: metadata && !containsPair,
                        onChanged: containsPair
                            ? null
                            : (v) => update(() => metadata = v ?? false),
                      ),
                      Expanded(
                        child: Text(
                          containsTriptych
                              ? '三照片成片不继承单张拍摄信息'
                              : containsPair
                              ? '双照片成片不继承单张拍摄信息'
                              : '保留拍摄信息（不含 GPS）',
                        ),
                      ),
                    ],
                  ),
                  if (hdr)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Text(
                        '所选照片可能含 HDR，本版按 SDR 导出。',
                        style: TextStyle(color: c.danger, fontSize: 12),
                      ),
                    ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      DeskButton(
                        '选择文件夹',
                        icon: Icons.folder_open_outlined,
                        onTap: choosing
                            ? null
                            : () async {
                                update(() {
                                  choosing = true;
                                  error = null;
                                });
                                try {
                                  final selected = await w.platform
                                      .chooseDirectory();
                                  if (context.mounted) {
                                    update(() {
                                      choosing = false;
                                      if (selected != null) folder = selected;
                                    });
                                  }
                                } catch (e) {
                                  if (context.mounted) {
                                    update(() {
                                      choosing = false;
                                      error = stringifyError(e);
                                    });
                                  }
                                }
                              },
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Tooltip(
                          message: folder ?? '尚未选择文件夹',
                          child: Text(
                            folder == null
                                ? '尚未选择文件夹'
                                : folder!.split(Platform.pathSeparator).last,
                            style: c.meta(12),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (error != null)
                    Text(
                      error!,
                      style: TextStyle(color: c.danger, fontSize: 12),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: choosing ? null : () => Navigator.pop(context),
                child: const Text('取消'),
              ),
              TextButton(
                onPressed: choosing || targets.isEmpty || inputsInvalid
                    ? null
                    : () async {
                        final snapshot = targets.toList(growable: false);
                        final multiple = await showExportVariantsDialog(
                          context,
                          work: w,
                          photos: snapshot,
                          folder: folder,
                          filenameStem: filename,
                        );
                        if (context.mounted && multiple != null) {
                          Navigator.pop(context, (
                            selection: snapshot,
                            single: null,
                            multiple: multiple,
                          ));
                        }
                      },
                child: const Text('多规格…'),
              ),
              DeskButton(
                '导出 ${targets.length} 张',
                icon: Icons.ios_share,
                primary: true,
                onTap:
                    folder == null ||
                        choosing ||
                        targets.isEmpty ||
                        edgeInvalid ||
                        inputsInvalid
                    ? null
                    : () => Navigator.pop(context, (
                        selection: targets.toList(growable: false),
                        multiple: null,
                        single: ExportOptions(
                          directory: folder!,
                          format: format,
                          preserve: metadata && !containsPair,
                          jpegQuality: jpegQuality,
                          maxLongEdge: maxLongEdge,
                          filenameStem: filename.trim().isEmpty
                              ? null
                              : filename.trim(),
                        ),
                      )),
              ),
            ],
          );
        },
      ),
    );
    if (!mounted) return;
    setState(() => _exportDialogOpen = false);
    if (config == null) {
      _scheduleFinderImports();
      return;
    }
    try {
      final multiple = config.multiple;
      final report = await (multiple == null
          ? w.export(config.selection, config.single!)
          : w.exportMultiple(
              config.selection,
              variants: multiple.variants,
              directory: multiple.directory,
              filenameStem: multiple.filenameStem,
            ));
      if (mounted) await _showReport(report);
    } catch (e) {
      if (mounted) w.note('导出失败：${stringifyError(e)}');
    } finally {
      _scheduleFinderImports();
    }
  }

  Future<void> _showReport(ExportReport report) async {
    await showGlassDialog<void>(
      context: context,
      builder: (context) {
        final c = DeskColors.of(context);
        final multi = report.variants.length > 1;
        final unit = multi ? '个文件' : '张';
        return AlertDialog(
          title: Text(
            report.cancelled
                ? '已取消导出'
                : (report.failures.isEmpty ? '成片已保存' : '导出结果'),
          ),
          content: SizedBox(
            width: dialogWidth(context, 430),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '成功 ${report.files.length} $unit · 失败 ${report.failures.length} $unit',
                  style: c.label(14, FontWeight.w600),
                ),
                const SizedBox(height: 7),
                Text(report.directory, style: c.meta(12)),
                if (multi) ...[
                  const SizedBox(height: 9),
                  for (final variant in report.variants)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(
                        '${variant.label}  ·  成功 ${variant.succeeded}  失败 ${variant.failed}  未处理 ${variant.remaining}',
                        style: c.meta(12),
                      ),
                    ),
                ],
                if (report.failures.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 200),
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final e in report.failures.entries)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 7),
                              child: Text(
                                '${e.key.split(Platform.pathSeparator).last}：${e.value}',
                                style: TextStyle(color: c.danger, fontSize: 12),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            DeskButton(
              Platform.isAndroid || Platform.isIOS ? '在相册中查看' : '在 Finder 中显示',
              icon: Icons.folder_open_outlined,
              onTap: report.files.isEmpty
                  ? null
                  : () => w.platform.reveal(report.directory),
            ),
            DeskButton(
              '完成',
              primary: true,
              onTap: () => Navigator.pop(context),
            ),
          ],
        );
      },
    );
  }

  Future<void> _importErrors() => showGlassDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('导入详情'),
      content: SizedBox(
        width: dialogWidth(context, 400),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final item in w.importFailures.entries)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Text(
                    '${item.key.split(Platform.pathSeparator).last}：${item.value}',
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('关闭'),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final c = DeskColors.of(context);
    final work = LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth < 720) return _mobileBody(context, c, box);
        final wide = box.maxWidth >= 900;
        // Every child is positioned, so the stack must be told to fill its
        // box; otherwise it collapses to zero and the stage renders nothing.
        return SizedBox.expand(
          child: Stack(
            fit: StackFit.expand,
            children: [
              Positioned(
                top: 52,
                bottom: 142,
                left: 0,
                right: _panelOpen ? 316 : 0,
                child: _Stage(
                  work: w,
                  compact: !wide,
                  dragOn: _hoverDrop,
                  onBatchAction: _batchAction,
                ),
              ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: _FloatingTop(
                  work: w,
                  systemIntegration: widget.systemIntegration,
                  photosOpen: _photosOpen,
                  panelOpen: _panelOpen,
                  onTogglePhotos: () =>
                      setState(() => _photosOpen = !_photosOpen),
                  onTogglePanel: () => setState(() => _panelOpen = !_panelOpen),
                  onImport: w.busy ? null : w.chooseAndImport,
                  onExport: w.canExport && !w.importing ? _exportDialog : null,
                  onCollage: w.busy || w.photos.length < 2
                      ? null
                      : _openCollage,
                  onPresets: w.busy ? null : _openPresets,
                ),
              ),
              if (_photosOpen)
                Positioned(
                  left: 16,
                  top: 76,
                  bottom: 172,
                  width: 232,
                  child: _FloatingCard(
                    padding: EdgeInsets.zero,
                    child: _PhotoRail(work: w, width: 232),
                  ),
                ),
              Positioned(
                left: 0,
                right: _panelOpen ? 316 : 0,
                bottom: 0,
                child: _TemplateStrip(work: w),
              ),
              if (_panelOpen)
                Positioned(
                  right: 16,
                  top: 76,
                  bottom: 16,
                  width: 288,
                  child: _FloatingCard(
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(14, 10, 6, 6),
                          child: Row(
                            children: [
                              Text('调整', style: c.label(12, FontWeight.w600)),
                              const Spacer(),
                              IconButton(
                                tooltip: '收起面板',
                                iconSize: 15,
                                visualDensity: VisualDensity.compact,
                                onPressed: () =>
                                    setState(() => _panelOpen = false),
                                icon: const Icon(Icons.close_rounded),
                              ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: Inspector(
                            work: w,
                            width: 288,
                            onPresetLibrary: _openPresets,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              Positioned(
                top: 62,
                left: 0,
                right: 0,
                child: _StatusPill(
                  work: w,
                  onReport: _showReport,
                  onImportErrors: _importErrors,
                ),
              ),
            ],
          ),
        );
      },
    );
    Widget root = Scaffold(
      body: !widget.systemIntegration || _mobile
          ? work
          : DropTarget(
              enable: !w.busy && !_exportDialogOpen,
              onDragEntered: (_) => setState(() => _hoverDrop = true),
              onDragExited: (_) => setState(() => _hoverDrop = false),
              onDragDone: (event) {
                setState(() => _hoverDrop = false);
                unawaited(_acceptDrop(event));
              },
              child: work,
            ),
    );
    if (widget.systemIntegration && Platform.isMacOS) {
      root = PlatformMenuBar(
        menus: [
          const PlatformMenu(
            label: 'Mat',
            menus: [
              PlatformProvidedMenuItem(
                type: PlatformProvidedMenuItemType.about,
              ),
              PlatformProvidedMenuItem(type: PlatformProvidedMenuItemType.hide),
              PlatformProvidedMenuItem(type: PlatformProvidedMenuItemType.quit),
            ],
          ),
          PlatformMenu(
            label: '文件',
            menus: [
              PlatformMenuItem(
                label: '导入照片…',
                shortcut: const SingleActivator(
                  LogicalKeyboardKey.keyO,
                  meta: true,
                ),
                onSelected: w.busy ? null : w.chooseAndImport,
              ),
              PlatformMenuItem(
                label: '拼图水印…',
                onSelected: w.busy || w.photos.length < 2 ? null : _openCollage,
              ),
              PlatformMenuItem(
                label: '批量应用当前照片设置…',
                onSelected: w.busy || w.photos.length < 2 ? null : _syncDialog,
              ),
              PlatformMenuItem(
                label: '我的模板…',
                onSelected: w.busy ? null : _openPresets,
              ),
              PlatformMenuItem(
                label: '勾选全部照片',
                onSelected: w.busy || w.photos.isEmpty
                    ? null
                    : () => _batchAction(_BatchAction.markAll),
              ),
              PlatformMenuItem(
                label: '清除勾选',
                onSelected: w.busy || w.markedCount == 0
                    ? null
                    : () => _batchAction(_BatchAction.clearMarks),
              ),
              PlatformMenuItem(
                label: '导出…',
                shortcut: const SingleActivator(
                  LogicalKeyboardKey.keyE,
                  meta: true,
                ),
                onSelected: w.canExport && !w.importing ? _exportDialog : null,
              ),
            ],
          ),
          PlatformMenu(
            label: '视图',
            menus: [
              PlatformMenuItem(
                label: '照片列表',
                onSelected: () => setState(() => _photosOpen = !_photosOpen),
              ),
              PlatformMenuItem(
                label: '调整面板',
                onSelected: () => setState(() => _panelOpen = !_panelOpen),
              ),
              PlatformMenuItemGroup(
                members: [
                  PlatformMenuItem(
                    label: '跟随系统外观',
                    onSelected: () => w.setAppearance(Appearance.system),
                  ),
                  for (final option in _themes)
                    PlatformMenuItem(
                      label: option.label,
                      onSelected: () => w.setAppearance(option.value),
                    ),
                ],
              ),
              const PlatformProvidedMenuItem(
                type: PlatformProvidedMenuItemType.toggleFullScreen,
              ),
            ],
          ),
          const PlatformMenu(
            label: '窗口',
            menus: [
              PlatformProvidedMenuItem(
                type: PlatformProvidedMenuItemType.minimizeWindow,
              ),
              PlatformProvidedMenuItem(
                type: PlatformProvidedMenuItemType.zoomWindow,
              ),
            ],
          ),
        ],
        child: root,
      );
    }
    return root;
  }
}

typedef _ExportRequest = ({
  List<PhotoEntry> selection,
  ExportOptions? single,
  MultiExportSelection? multiple,
});

enum _ExportScope { all, marked, current }

enum _BatchAction {
  remove,
  clear,
  synchronize,
  collage,
  markCurrent,
  markAll,
  clearMarks,
}

String _markedLabel(Workspace w) => w.markedCount == 0
    ? '${w.photos.length} 张'
    : '${w.photos.length} 张 · 勾 ${w.markedCount}';

class _Stage extends StatelessWidget {
  const _Stage({
    required this.work,
    required this.compact,
    required this.dragOn,
    required this.onBatchAction,
  });
  final Workspace work;
  final bool compact;
  final bool dragOn;
  final ValueChanged<_BatchAction> onBatchAction;
  @override
  Widget build(BuildContext context) {
    final c = DeskColors.of(context);
    final entry = work.current;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: const Alignment(0, -.16),
          radius: .87,
          colors: [c.stageLight, c.stage],
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (entry == null)
            _Empty(work: work)
          else
            Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(13, 10, 13, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              entry.source.filename,
                              key: const Key('current-file'),
                              style: c.label(13, FontWeight.w600),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${entry.source.width} × ${entry.source.height}${entry.source.hdr ? '  ·  HDR／高位深' : ''}',
                              style: c.meta(),
                            ),
                          ],
                        ),
                      ),
                      DeskSegments(
                        choices: const [
                          DeskSegment(false, '成片'),
                          DeskSegment(true, '原图'),
                        ],
                        value: work.original,
                        onChanged: work.setOriginal,
                        compact: true,
                      ),
                      const SizedBox(width: 4),
                      GlassPopupMenuButton<_BatchAction>(
                        key: const Key('batch-actions'),
                        tooltip: '批次操作',
                        enabled: !work.busy,
                        padding: EdgeInsets.zero,
                        onSelected: onBatchAction,
                        itemBuilder: (_) => [
                          if (work.photos.length > 1) ...const [
                            PopupMenuItem(
                              value: _BatchAction.synchronize,
                              child: Text('批量应用当前照片设置…'),
                            ),
                            PopupMenuItem(
                              value: _BatchAction.collage,
                              child: Text('拼图水印…'),
                            ),
                          ],
                          PopupMenuItem(
                            value: _BatchAction.markCurrent,
                            child: Text(
                              work.isMarked(entry) ? '取消当前照片勾选' : '勾选当前照片',
                            ),
                          ),
                          if (work.photos.length > 1)
                            const PopupMenuItem(
                              value: _BatchAction.markAll,
                              child: Text('勾选全部照片'),
                            ),
                          if (work.markedCount > 0)
                            PopupMenuItem(
                              value: _BatchAction.clearMarks,
                              child: Text('清除勾选（${work.markedCount} 张）'),
                            ),
                          const PopupMenuItem(
                            value: _BatchAction.remove,
                            child: Text('移出当前照片'),
                          ),
                          PopupMenuItem(
                            value: _BatchAction.clear,
                            child: Text('清空批次…'),
                          ),
                        ],
                        child: const SizedBox(
                          width: 30,
                          height: 28,
                          child: Icon(Icons.more_horiz, size: 18),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: compact ? 12 : 20,
                      vertical: work.view == WorkspaceView.gallery ? 4 : 10,
                    ),
                    child: Proof(
                      key: ObjectKey(entry),
                      entry: entry,
                      secondaryEntry: work.brandSecondaryFor(entry),
                      thirdEntry: work.brandThirdFor(entry),
                      style: work.styleFor(entry),
                      logo: work.logo,
                      original: work.original,
                      onStage: true,
                      onMoveWatermark: work.busy ? null : work.moveCurrentMark,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 5, 12, 8),
                  child: Row(
                    children: [
                      if (work.view == WorkspaceView.templates)
                        _arrow(
                          c,
                          '上一张',
                          Icons.chevron_left,
                          work.selection > 0 ? () => work.step(-1) : null,
                        ),
                      Text(
                        '${(work.selection + 1).toString().padLeft(2, '0')} / ${work.photos.length.toString().padLeft(2, '0')}',
                        style: c.meta(),
                      ),
                      if (work.view == WorkspaceView.templates)
                        _arrow(
                          c,
                          '下一张',
                          Icons.chevron_right,
                          work.selection < work.photos.length - 1
                              ? () => work.step(1)
                              : null,
                        ),
                      const Spacer(),
                      Text(
                        work.original
                            ? '原图预览'
                            : work.editableStyleFor(entry).template.name,
                        key: const Key('proof-template'),
                        style: c.meta(),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          if (dragOn)
            IgnorePointer(
              child: Container(
                margin: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  color: c.selected.withValues(alpha: .89),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: c.accent, width: 2),
                ),
                child: Center(
                  child: Text('松开以添加照片', style: c.label(18, FontWeight.w600)),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _arrow(
    DeskColors c,
    String tip,
    IconData icon,
    VoidCallback? action,
  ) => IconButton(
    onPressed: action,
    icon: Icon(icon, size: 16),
    tooltip: tip,
    constraints: const BoxConstraints.tightFor(width: 26, height: 24),
    padding: EdgeInsets.zero,
  );
}

class _Empty extends StatelessWidget {
  const _Empty({required this.work});
  final Workspace work;
  @override
  Widget build(BuildContext context) {
    final c = DeskColors.of(context);
    return Center(
      child: SizedBox(
        width: 310,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: c.window.withValues(alpha: .52),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: c.line),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: c.selected,
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(11),
                    child: Icon(
                      Icons.filter_frames_outlined,
                      size: 25,
                      color: c.accent,
                    ),
                  ),
                ),
                const SizedBox(height: 13),
                Text(
                  Platform.isAndroid || Platform.isIOS ? '选择照片开始' : '将照片拖到这里',
                  style: c.label(19, FontWeight.w600),
                ),
                const SizedBox(height: 7),
                Text('为修好的照片加边框和水印', style: c.meta(13)),
                const SizedBox(height: 15),
                DeskButton(
                  '选择照片',
                  icon: Icons.folder_open_outlined,
                  onTap: work.busy ? null : work.chooseAndImport,
                ),
                const SizedBox(height: 11),
                Text('JPEG · HEIC · PNG', style: c.meta()),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PhotoRail extends StatelessWidget {
  const _PhotoRail({required this.work, required this.width});
  final Workspace work;
  final double width;
  @override
  Widget build(BuildContext context) {
    final c = DeskColors.of(context);
    return Container(
      width: width,
      decoration: BoxDecoration(
        color: c.sidebar,
        border: Border(right: BorderSide(color: c.line)),
      ),
      child: Column(
        children: [
          _RailHeader(
            '照片',
            _markedLabel(work),
            trailing: IconButton(
              tooltip: '追加照片',
              onPressed: work.busy ? null : work.chooseAndImport,
              icon: const Icon(Icons.add, size: 15),
              constraints: const BoxConstraints.tightFor(height: 26, width: 26),
              padding: EdgeInsets.zero,
            ),
          ),
          if (work.photos.isEmpty)
            Padding(
              padding: const EdgeInsets.all(13),
              child: Text('导入后在这里切换照片', style: c.meta(12)),
            ),
          Expanded(
            child: Focus(
              onKeyEvent: (_, event) {
                if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
                  return KeyEventResult.ignored;
                }
                if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
                  work.step(1);
                  return KeyEventResult.handled;
                }
                if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
                  work.step(-1);
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(7, 0, 7, 8),
                itemCount: work.photos.length,
                itemBuilder: (_, i) {
                  final p = work.photos[i];
                  return _Choice(
                    selected: work.selection == i,
                    label: p.source.filename,
                    onTap: () => work.select(i),
                    margin: const EdgeInsets.only(bottom: 4),
                    child: Padding(
                      padding: const EdgeInsets.all(5),
                      child: Row(
                        children: [
                          _Thumb(p, width: 43, height: 34),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  p.source.filename,
                                  style: c.label(11, FontWeight.w600),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '${p.source.width} × ${p.source.height}',
                                  style: c.meta(),
                                  maxLines: 1,
                                ),
                              ],
                            ),
                          ),
                          _BatchMark(work: work, entry: p),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BatchMark extends StatelessWidget {
  const _BatchMark({required this.work, required this.entry});
  final Workspace work;
  final PhotoEntry entry;

  @override
  Widget build(BuildContext context) {
    final marked = work.isMarked(entry);
    final label = '${marked ? '取消勾选' : '勾选'} ${entry.source.filename}';
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: SizedBox.square(
        dimension: 24,
        child: Checkbox(
          value: marked,
          onChanged: work.busy ? null : (_) => work.toggleMarked(entry),
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: VisualDensity.compact,
          semanticLabel: label,
        ),
      ),
    );
  }
}

class _Thumb extends StatelessWidget {
  const _Thumb(this.entry, {this.width, this.height});
  final PhotoEntry entry;
  final double? width;
  final double? height;
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(4),
    child: RawImage(
      image: entry.thumb,
      width: width,
      height: height,
      fit: BoxFit.cover,
    ),
  );
}

class _RailHeader extends StatelessWidget {
  const _RailHeader(this.title, this.detail, {this.trailing});
  final String title;
  final String detail;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) {
    final c = DeskColors.of(context);
    return SizedBox(
      height: 40,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 11),
        child: Row(
          children: [
            Expanded(child: Text(title, style: c.label(14, FontWeight.w600))),
            Text(detail, style: c.meta()),
            if (trailing != null) ...[const SizedBox(width: 3), trailing!],
          ],
        ),
      ),
    );
  }
}

class _Choice extends StatelessWidget {
  const _Choice({
    required this.selected,
    required this.label,
    required this.onTap,
    required this.child,
    this.margin,
  });
  final bool selected;
  final String label;
  final VoidCallback onTap;
  final Widget child;
  final EdgeInsets? margin;
  @override
  Widget build(BuildContext context) {
    final c = DeskColors.of(context);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(7),
      side: BorderSide(color: selected ? c.accent : c.line),
    );
    return Padding(
      padding: margin ?? EdgeInsets.zero,
      child: Tooltip(
        message: label,
        child: Semantics(
          button: true,
          selected: selected,
          child: Material(
            color: selected ? c.selected : Colors.transparent,
            shape: shape,
            child: InkWell(customBorder: shape, onTap: onTap, child: child),
          ),
        ),
      ),
    );
  }
}

class _FloatingCard extends StatelessWidget {
  const _FloatingCard({
    required this.child,
    this.padding = const EdgeInsets.all(12),
  });
  final Widget child;
  final EdgeInsetsGeometry padding;
  @override
  Widget build(BuildContext context) =>
      GlassSurface(radius: 20, padding: padding, child: child);
}

class _FloatingTop extends StatelessWidget {
  const _FloatingTop({
    required this.work,
    required this.systemIntegration,
    required this.photosOpen,
    required this.panelOpen,
    required this.onTogglePhotos,
    required this.onTogglePanel,
    required this.onImport,
    required this.onExport,
    required this.onCollage,
    required this.onPresets,
  });
  final Workspace work;
  final bool systemIntegration;
  final bool photosOpen;
  final bool panelOpen;
  final VoidCallback onTogglePhotos;
  final VoidCallback onTogglePanel;
  final VoidCallback? onImport;
  final VoidCallback? onExport;
  final VoidCallback? onCollage;
  final VoidCallback? onPresets;

  static const _themes = [
    DeskSegment(Appearance.light, '亮色', Icons.light_mode_outlined),
    DeskSegment(Appearance.dark, '暗色', Icons.dark_mode_outlined),
  ];

  @override
  Widget build(BuildContext context) {
    final c = DeskColors.of(context);
    final t = work.style.template;
    return Padding(
      padding: EdgeInsets.only(
        left: systemIntegration ? 83 : 14,
        right: 14,
        top: 10,
      ),
      child: Row(
        children: [
          SizedBox(
            width: 26,
            height: 26,
            child: Image.asset(
              'assets/app_icon.png',
              fit: BoxFit.contain,
              semanticLabel: 'Mat',
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Mat', style: c.label(14, FontWeight.w600)),
              Text(
                work.photos.isEmpty
                    ? '照片边框与水印'
                    : '${work.photos.length} 张 · ${t.id} ${t.name}',
                style: c.meta(11),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
          const Spacer(),
          DeskSegments(
            choices: _themes,
            value: c.dark ? Appearance.dark : Appearance.light,
            onChanged: work.setAppearance,
          ),
          const SizedBox(width: 8),
          DeskButton(
            '照片',
            icon: Icons.photo_library_outlined,
            onTap: onTogglePhotos,
            height: 30,
          ),
          const SizedBox(width: 6),
          DeskButton(
            '调整',
            icon: Icons.tune_rounded,
            onTap: onTogglePanel,
            height: 30,
          ),
          const SizedBox(width: 6),
          GlassPopupMenuButton<String>(
            tooltip: '更多',
            icon: const Icon(Icons.more_horiz_rounded, size: 18),
            onSelected: (value) {
              switch (value) {
                case 'import':
                  onImport?.call();
                case 'collage':
                  onCollage?.call();
                case 'presets':
                  onPresets?.call();
              }
            },
            itemBuilder: (context) => [
              PopupMenuItem(
                value: 'import',
                enabled: onImport != null,
                child: Text('导入照片…', style: c.label(13)),
              ),
              PopupMenuItem(
                value: 'collage',
                enabled: onCollage != null,
                child: Text('拼图水印…', style: c.label(13)),
              ),
              PopupMenuItem(
                value: 'presets',
                enabled: onPresets != null,
                child: Text('预设库…', style: c.label(13)),
              ),
            ],
          ),
          const SizedBox(width: 4),
          DeskButton(
            work.photos.isEmpty
                ? '导出'
                : '导出 ${work.currentNeedsSecondPhoto ? 1 : work.photos.length} 张',
            icon: Icons.ios_share,
            primary: true,
            height: 30,
            onTap: onExport,
          ),
        ],
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({
    required this.work,
    required this.onReport,
    required this.onImportErrors,
  });
  final Workspace work;
  final ValueChanged<ExportReport> onReport;
  final VoidCallback onImportErrors;
  @override
  Widget build(BuildContext context) {
    final c = DeskColors.of(context);
    final p = work.progress;
    final idle =
        p == null && work.lastReport == null && work.importFailures.isEmpty;
    if (idle) return const SizedBox.shrink();
    return Center(
      child: _FloatingCard(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (p != null) ...[
              SizedBox(
                width: 96,
                child: LinearProgressIndicator(
                  value: p.done / p.total,
                  minHeight: 3,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 8),
              Text('${p.done} / ${p.total}', style: c.meta()),
              const SizedBox(width: 8),
              DeskButton(
                '取消',
                onTap: p.cancelRequested ? null : work.cancelExport,
                height: 22,
              ),
            ] else if (work.lastReport != null)
              DeskButton(
                '查看导出结果',
                onTap: () => onReport(work.lastReport!),
                height: 22,
              )
            else
              DeskButton('导入详情', onTap: onImportErrors, height: 22),
          ],
        ),
      ),
    );
  }
}

class _TemplateStrip extends StatefulWidget {
  const _TemplateStrip({required this.work});
  final Workspace work;
  @override
  State<_TemplateStrip> createState() => _TemplateStripState();
}

class _TemplateStripState extends State<_TemplateStrip> {
  String _category = '全部';
  String _brand = 'all';
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final c = DeskColors.of(context);
    final work = widget.work;
    final entry = work.current;
    final categories = FrameTemplate.all
        .map((t) => t.category)
        .toSet()
        .toList();
    final templateBrandIds = FrameTemplate.all
        .expand((t) => t.associatedBrandIds)
        .toSet();
    final brands = BrandCatalog.brands
        .where((brand) => templateBrandIds.contains(brand.id))
        .toList();
    final selectedBrand =
        _brand == 'all' ||
            _brand == 'generic' ||
            brands.any((brand) => brand.id == _brand)
        ? _brand
        : 'all';
    final matching = _category == '最近'
        ? work.recentTemplates.map(FrameTemplate.byId).toList()
        : FrameTemplate.all
              .where(
                (t) => switch (_category) {
                  '全部' => true,
                  '收藏' => work.favoriteTemplates.contains(t.id),
                  _ => t.category == _category,
                },
              )
              .toList();
    final q = _query.trim().toLowerCase();
    final templates = matching.where((t) {
      final matchesBrand = switch (selectedBrand) {
        'all' => true,
        'generic' => t.associatedBrandIds.isEmpty,
        _ => t.associatedBrandIds.contains(selectedBrand),
      };
      return matchesBrand &&
          (q.isEmpty || t.searchText.toLowerCase().contains(q));
    }).toList();

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
      decoration: BoxDecoration(
        color: c.window.withValues(alpha: .93),
        border: Border(top: BorderSide(color: c.line)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: 30,
            // The filter row can outgrow a narrow window, so it scrolls instead
            // of overflowing the strip.
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final item in ['全部', '收藏', '最近'])
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: TextButton(
                        onPressed: () => setState(() => _category = item),
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          minimumSize: const Size(0, 26),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          backgroundColor: _category == item
                              ? c.selected
                              : Colors.transparent,
                          foregroundColor: _category == item
                              ? c.ink
                              : c.secondary,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(6),
                          ),
                        ),
                        child: Text(item, style: c.label(11)),
                      ),
                    ),
                  const SizedBox(width: 6),
                  GlassDropdown(
                    value: categories.contains(_category) ? _category : null,
                    hint: Text('分类', style: c.meta(11)),
                    menuMaxHeight: 360,
                    items: [
                      for (final item in categories)
                        DropdownMenuItem(value: item, child: Text(item)),
                    ],
                    onChanged: (value) {
                      if (value != null) setState(() => _category = value);
                    },
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 132,
                    child: GlassDropdown(
                      key: ValueKey('template-brand-filter-$selectedBrand'),
                      value: selectedBrand,
                      expand: true,
                      menuMaxHeight: 360,
                      items: [
                        const DropdownMenuItem(
                          value: 'all',
                          child: Text('全部品牌'),
                        ),
                        const DropdownMenuItem(
                          value: 'generic',
                          child: Text('通用／未指定品牌'),
                        ),
                        for (final brand in brands)
                          DropdownMenuItem(
                            value: brand.id,
                            child: Text(brand.name),
                          ),
                      ],
                      onChanged: (value) {
                        if (value != null) setState(() => _brand = value);
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 168,
                    child: TextField(
                      key: const Key('template-search'),
                      onChanged: (value) => setState(() => _query = value),
                      style: c.label(11),
                      decoration: const InputDecoration(
                        isDense: true,
                        hintText: '搜索品牌、机型、编号',
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 6,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text('匹配 ${templates.length} 款', style: c.meta(11)),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 78,
            child: templates.isEmpty
                ? Center(
                    child: Text(
                      q.isNotEmpty || selectedBrand != 'all'
                          ? '没有匹配的模板，试试其他品牌或分类'
                          : (_category == '收藏'
                                ? '点模板卡片上的星标添加收藏'
                                : (_category == '最近'
                                      ? '选用模板后会显示在这里'
                                      : '这个分类暂时没有模板')),
                      style: c.meta(12),
                    ),
                  )
                : ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: templates.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (context, i) {
                      final t = templates[i];
                      final favorite = work.favoriteTemplates.contains(t.id);
                      final selected =
                          (entry == null
                              ? work.style.templateId
                              : work.editableStyleFor(entry).templateId) ==
                          t.id;
                      return SizedBox(
                        width: 104,
                        child: Stack(
                          children: [
                            Positioned.fill(
                              child: Tooltip(
                                message: '${t.id} ${t.name}',
                                child: Material(
                                  color: c.tile,
                                  borderRadius: BorderRadius.circular(9),
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(9),
                                    onTap: () => work.useTemplate(t.id),
                                    child: Container(
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(9),
                                        border: Border.all(
                                          color: selected ? c.accent : c.line,
                                          width: selected ? 2 : 1,
                                        ),
                                      ),
                                      padding: const EdgeInsets.all(5),
                                      child: TemplateIllustration(template: t),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            Positioned(
                              top: 2,
                              right: 2,
                              child: IconButton(
                                key: ValueKey('favorite-${t.id}'),
                                isSelected: favorite,
                                tooltip: favorite
                                    ? '取消收藏 ${t.name}'
                                    : '收藏 ${t.name}',
                                constraints: const BoxConstraints.tightFor(
                                  width: 22,
                                  height: 20,
                                ),
                                style: IconButton.styleFrom(
                                  backgroundColor: c.window.withValues(
                                    alpha: .88,
                                  ),
                                  foregroundColor: favorite ? c.accent : c.ink,
                                ),
                                padding: EdgeInsets.zero,
                                iconSize: 12,
                                icon: const Icon(Icons.star_border_rounded),
                                selectedIcon: const Icon(Icons.star_rounded),
                                onPressed: () => work.toggleFavorite(t.id),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}




enum _MobilePage { gallery, pick, preview, editor }

/// Palette for the phone surfaces. The desktop workbench keeps its own tokens;
/// mobile follows the reference app's near-black canvas and warm gold accent.
class _Ink {
  const _Ink._();
  static const bg = Color(0xFF0E0F10);
  static const card = Color(0xFF17181A);
  static const panel = Color(0xFF17181A);
  static const gold = Color(0xFFE0A24F);
  static const onGold = Color(0xFF20160A);
  static const text = Color(0xFFF3F2EF);
  static const muted = Color(0xFF9A9995);
  static const line = Color(0xFF26272A);
}

class _MatIconButton extends StatelessWidget {
  const _MatIconButton({
    required this.icon,
    required this.tooltip,
    this.onTap,
  });
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onTap,
      tooltip: tooltip,
      visualDensity: VisualDensity.compact,
      iconSize: 20,
      color: _Ink.text,
      disabledColor: _Ink.line,
      icon: Icon(icon),
    );
  }
}

class _MatTab extends StatelessWidget {
  const _MatTab(this.text, {required this.selected, required this.onTap});
  final String text;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            text,
            style: TextStyle(
              color: selected ? _Ink.gold : _Ink.muted,
              fontSize: 15,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
          const SizedBox(height: 5),
          Container(
            width: selected ? 18 : 0,
            height: 2,
            decoration: BoxDecoration(
              color: _Ink.gold,
              borderRadius: BorderRadius.circular(1),
            ),
          ),
        ],
      ),
    );
  }
}

class _MatSectionTitle extends StatelessWidget {
  const _MatSectionTitle(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        color: _Ink.text,
        fontSize: 17,
        fontWeight: FontWeight.w700,
        height: 1.2,
      ),
    );
  }
}

class _MatGrid extends StatelessWidget {
  const _MatGrid({
    required this.templates,
    required this.favorite,
    required this.onTap,
    this.activeId,
  });
  final List<FrameTemplate> templates;
  final Set<String> favorite;
  final ValueChanged<FrameTemplate> onTap;
  final String? activeId;

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      shrinkWrap: true,
      padding: EdgeInsets.zero,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 4,
        mainAxisSpacing: 6,
        crossAxisSpacing: 6,
        childAspectRatio: .72,
      ),
      itemCount: templates.length,
      itemBuilder: (context, index) {
        final template = templates[index];
        return _MatTemplateTile(
          template: template,
          isFavorite: favorite.contains(template.id),
          selected: template.id == activeId,
          onTap: () => onTap(template),
        );
      },
    );
  }
}

class _MatTemplateTile extends StatelessWidget {
  const _MatTemplateTile({
    required this.template,
    required this.isFavorite,
    required this.onTap,
    this.selected = false,
  });
  final FrameTemplate template;
  final bool isFavorite;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(5),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image.asset(
              'assets/previews/${template.id}.webp',
              fit: BoxFit.cover,
              errorBuilder: (context, error, stack) =>
                  const ColoredBox(color: Color(0xFF232427)),
            ),
            if (selected) ...[
              ColoredBox(color: Colors.black.withValues(alpha: .28)),
              DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.all(color: _Ink.gold, width: 2),
                  borderRadius: BorderRadius.circular(5),
                ),
              ),
              Positioned(
                left: 4,
                top: 4,
                child: Container(
                  width: 16,
                  height: 16,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    color: _Ink.gold,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.check,
                    size: 11,
                    color: _Ink.onGold,
                  ),
                ),
              ),
            ],
            if (isFavorite)
              Positioned(
                top: 4,
                right: 4,
                child: Container(
                  width: 7,
                  height: 7,
                  decoration: const BoxDecoration(
                    color: _Ink.gold,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _MatPhotoCell extends StatelessWidget {
  const _MatPhotoCell({
    required this.photo,
    required this.order,
    required this.onTap,
    this.reviewed = false,
  });
  final PhotoEntry photo;
  final int order;
  final bool reviewed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final picked = order >= 0;
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // A defined tile behind a contained photo: without it the selection
          // ring floats on bare background for letterboxed images.
          DecoratedBox(
            decoration: BoxDecoration(
              color: _Ink.card,
              borderRadius: BorderRadius.circular(6),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(3),
            child: RawImage(image: photo.thumb, fit: BoxFit.contain),
          ),
          if (picked)
            ColoredBox(color: Colors.black.withValues(alpha: .28)),
          Positioned(
            top: 6,
            left: 6,
            child: picked
                ? Container(
                    width: 24,
                    height: 24,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(
                      color: _Ink.gold,
                      shape: BoxShape.circle,
                    ),
                    child: Text(
                      '${order + 1}',
                      style: const TextStyle(
                        color: _Ink.onGold,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  )
                : Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: Colors.white.withValues(alpha: .85),
                        width: 1.5,
                      ),
                    ),
                  ),
          ),
          if (reviewed)
            Positioned(
              right: 5,
              top: 5,
              child: Container(
                width: 15,
                height: 15,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                  color: _Ink.gold,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.check,
                  size: 10,
                  color: _Ink.onGold,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _MatTemplatePanel extends StatelessWidget {
  const _MatTemplatePanel({required this.work, required this.onTap});
  final Workspace work;
  final ValueChanged<FrameTemplate> onTap;

  @override
  Widget build(BuildContext context) {
    final style = work.current == null
        ? work.style
        : work.editableStyleFor(work.current!);
    final current = style.template;
    return Column(
      children: [
        // Pinned summary: in a 248-item grid the marked cell is often dozens of
        // screens away, which reads as "the template I picked disappeared".
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
          child: Row(
            children: [
              SizedBox(
                width: 42,
                height: 58,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(5),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Image.asset(
                        'assets/previews/${current.id}.webp',
                        fit: BoxFit.cover,
                        errorBuilder: (context, error, stack) =>
                            const ColoredBox(color: Color(0xFF232427)),
                      ),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          border: Border.all(color: _Ink.gold, width: 1.5),
                          borderRadius: BorderRadius.circular(5),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            current.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: _Ink.text,
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: _Ink.gold.withValues(alpha: .16),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: const Text(
                            '使用中',
                            style: TextStyle(
                              color: _Ink.gold,
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${current.category} · 点下方任一模板即可替换，照片与勾选不变',
                      maxLines: 2,
                      style: const TextStyle(color: _Ink.muted, fontSize: 11),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1, color: _Ink.line),
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.fromLTRB(10, 10, 10, 14),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 4,
              mainAxisSpacing: 6,
              crossAxisSpacing: 6,
              childAspectRatio: .72,
            ),
            itemCount: FrameTemplate.all.length,
            itemBuilder: (context, index) {
              final template = FrameTemplate.all[index];
              return _MatTemplateTile(
                template: template,
                isFavorite: work.favoriteTemplates.contains(template.id),
                selected: template.id == current.id,
                onTap: () => onTap(template),
              );
            },
          ),
        ),
      ],
    );
  }
}


class _MatSearchField extends StatelessWidget {
  const _MatSearchField({required this.controller, required this.onChanged});
  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 38,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: _Ink.card,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: _Ink.line),
      ),
      child: Row(
        children: [
          const Icon(Icons.search, color: _Ink.muted, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: controller,
              onChanged: onChanged,
              style: const TextStyle(color: _Ink.text, fontSize: 13),
              cursorColor: _Ink.gold,
              decoration: const InputDecoration(
                isDense: true,
                border: InputBorder.none,
                hintText: '搜索模板、品牌或系列',
                hintStyle: TextStyle(color: _Ink.muted, fontSize: 13),
              ),
            ),
          ),
          if (controller.text.isNotEmpty)
            GestureDetector(
              onTap: () {
                controller.clear();
                onChanged('');
              },
              child: const Icon(Icons.close, color: _Ink.muted, size: 16),
            ),
        ],
      ),
    );
  }
}

class _MatRecentRow extends StatelessWidget {
  const _MatRecentRow({
    required this.templates,
    required this.favorite,
    required this.onTap,
    this.activeId,
  });
  final List<FrameTemplate> templates;
  final Set<String> favorite;
  final ValueChanged<FrameTemplate> onTap;
  final String? activeId;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 132,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: templates.length,
        separatorBuilder: (context, index) => const SizedBox(width: 6),
        itemBuilder: (context, index) {
          final template = templates[index];
          return SizedBox(
            width: 96,
            child: _MatTemplateTile(
              template: template,
              isFavorite: favorite.contains(template.id),
              selected: template.id == activeId,
              onTap: () => onTap(template),
            ),
          );
        },
      ),
    );
  }
}


/// Pinned header for the gallery filters: same extent at every scroll offset.
class _MatStickyHeader extends SliverPersistentHeaderDelegate {
  _MatStickyHeader({required this.height, required this.child});
  final double height;
  final Widget child;

  @override
  double get minExtent => height;

  @override
  double get maxExtent => height;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlaps) =>
      DecoratedBox(
        decoration: BoxDecoration(
          color: _Ink.bg,
          border: Border(
            bottom: BorderSide(
              color: overlaps ? _Ink.line : Colors.transparent,
            ),
          ),
        ),
        child: child,
      );

  @override
  bool shouldRebuild(covariant _MatStickyHeader old) =>
      old.height != height || old.child != child;
}

/// Trailing grid cell so the empty space under a short batch reads as an
/// invitation rather than a dead end.
class _MatAddCell extends StatelessWidget {
  const _MatAddCell({required this.onTap});
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: _Ink.card,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: _Ink.line),
        ),
        child: const Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.add, color: _Ink.muted, size: 22),
            SizedBox(height: 6),
            Text(
              '继续导入',
              style: TextStyle(color: _Ink.muted, fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }
}


class _MatAction extends StatelessWidget {
  const _MatAction({
    required this.icon,
    required this.label,
    required this.meta,
    this.onTap,
  });
  final IconData icon;
  final String label;
  final String meta;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
        child: Row(
          children: [
            Icon(icon, size: 20, color: enabled ? _Ink.text : _Ink.muted),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      color: enabled ? _Ink.text : _Ink.muted,
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    meta,
                    style: const TextStyle(color: _Ink.muted, fontSize: 11),
                  ),
                ],
              ),
            ),
            if (enabled)
              const Icon(
                Icons.chevron_right,
                size: 18,
                color: _Ink.muted,
              ),
          ],
        ),
      ),
    );
  }
}


/// Shown on the gallery while a batch is loaded: the batch survives navigation,
/// so the home screen has to say so instead of looking freshly reset.
class _MatContinueCard extends StatelessWidget {
  const _MatContinueCard({
    required this.count,
    required this.template,
    required this.onTap,
  });
  final int count;
  final FrameTemplate template;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: _Ink.card,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: _Ink.gold.withValues(alpha: .35)),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 38,
              height: 52,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: Image.asset(
                  'assets/previews/${template.id}.webp',
                  fit: BoxFit.cover,
                  errorBuilder: (context, error, stack) =>
                      const ColoredBox(color: Color(0xFF232427)),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '继续编辑 · $count 张',
                    style: const TextStyle(
                      color: _Ink.text,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '当前 ${template.name}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: _Ink.muted, fontSize: 11),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, size: 20, color: _Ink.gold),
          ],
        ),
      ),
    );
  }
}
