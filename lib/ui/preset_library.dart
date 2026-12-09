import 'package:flutter/material.dart';

import 'glass.dart';

import '../core/models.dart';
import '../core/preset_exchange.dart';
import '../core/workspace.dart';
import '../platform/photo_platform.dart';

Future<void> showPresetLibrary(BuildContext context, Workspace work) async {
  final pick = await showGlassDialog<SavedStyle>(
    context: context,
    builder: (context) => _PresetLibrary(work: work),
  );
  if (context.mounted && pick != null) await work.applyPreset(pick);
}

class _PresetLibrary extends StatefulWidget {
  const _PresetLibrary({required this.work});
  final Workspace work;

  @override
  State<_PresetLibrary> createState() => _PresetLibraryState();
}

class _PresetLibraryState extends State<_PresetLibrary> {
  Workspace get work => widget.work;
  bool _waiting = false;
  String? _feedback;
  List<String> _details = const [];

  Future<void> _run(Future<String?> Function() task) async {
    if (_waiting) return;
    setState(() {
      _waiting = true;
      _feedback = null;
      _details = const [];
    });
    try {
      final message = await task();
      if (mounted) setState(() => _feedback = message);
    } catch (e) {
      if (mounted) setState(() => _feedback = stringifyError(e));
    } finally {
      if (mounted) setState(() => _waiting = false);
    }
  }

  Future<void> _import() => _run(() async {
    final paths = await work.platform.choosePresetFiles();
    if (paths.isEmpty || !mounted) return null;
    final (count, errors) = await work.importPresets(paths);
    if (mounted) setState(() => _details = errors);
    return '导入 $count 个模板${errors.isEmpty ? '' : ' · ${errors.length} 个未导入'}';
  });

  Future<void> _export(SavedStyle item) => _run(() async {
    final platform = work.platform;
    final folder =
        await platform.chooseDirectory() ??
        await platform.suggestedExportDirectory();
    if (folder == null || !mounted) return null;
    final path = await platform.saveTemplate(
      directory: folder,
      name: item.name,
      content: encodeTemplate(item),
    );
    return '已导出：$path';
  });

  Future<void> _rename(SavedStyle item) async {
    String label = item.name;
    final next = await showGlassDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('重命名模板'),
        content: TextFormField(
          autofocus: true,
          initialValue: label,
          maxLength: 40,
          onChanged: (v) => label = v,
          onFieldSubmitted: (v) => Navigator.pop(context, v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, label),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (!mounted ||
        next == null ||
        next.trim().isEmpty ||
        next.trim() == item.name) {
      return;
    }
    if (work.presets.any((x) => x != item && x.name == next.trim())) {
      setState(() => _feedback = '已有同名模板，未覆盖');
      return;
    }
    await _run(() async {
      await work.renamePreset(item, next);
      return '已重命名为「${next.trim()}」';
    });
  }

  Future<void> _delete(SavedStyle item) async {
    final ok = await showGlassDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('移除「${item.name}」？'),
        content: const Text('只移除本地模板，不影响批次照片和已导出的文件。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('移除'),
          ),
        ],
      ),
    );
    if (!mounted || ok != true) return;
    await _run(() async {
      await work.removePreset(item);
      return '已移除本地模板';
    });
  }

  @override
  Widget build(BuildContext context) {
    final items = work.presets.toList(growable: false);
    return PopScope(
      canPop: !_waiting,
      child: AlertDialog(
        title: const Text('我的模板'),
        content: SizedBox(
          width: dialogWidth(context, 425),
          height: dialogHeight(context, 345),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('模板文件包含样式、文字和已保存的自有标识，不包含原图、路径或拍摄数据。'),
              const SizedBox(height: 5),
              const Text('套用会更新整组的默认样式；已有逐张例外会保留。'),
              const SizedBox(height: 9),
              if (_waiting) const LinearProgressIndicator(minHeight: 2),
              Expanded(
                child: items.isEmpty
                    ? const Center(child: Text('没有个人模板，可先保存样式或导入本地文件。'))
                    : ListView.builder(
                        itemCount: items.length,
                        itemBuilder: (context, i) {
                          final item = items[i];
                          return ListTile(
                            dense: true,
                            leading: const Icon(Icons.bookmark_border),
                            title: Text(
                              item.name,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              item.style.template.label,
                              overflow: TextOverflow.ellipsis,
                            ),
                            onTap: _waiting
                                ? null
                                : () => Navigator.pop(context, item),
                            trailing: GlassPopupMenuButton<String>(
                              enabled: !_waiting,
                              tooltip: '管理 ${item.name}',
                              onSelected: (key) async {
                                if (key == 'export') {
                                  await _export(item);
                                } else if (key == 'rename') {
                                  await _rename(item);
                                } else if (key == 'copy') {
                                  await _run(() async {
                                    await work.duplicatePreset(item);
                                    return work.status;
                                  });
                                } else if (key == 'remove') {
                                  await _delete(item);
                                }
                              },
                              itemBuilder: (_) => const [
                                PopupMenuItem(
                                  value: 'export',
                                  child: Text('导出模板文件…'),
                                ),
                                PopupMenuItem(
                                  value: 'rename',
                                  child: Text('重命名…'),
                                ),
                                PopupMenuItem(
                                  value: 'copy',
                                  child: Text('复制模板'),
                                ),
                                PopupMenuItem(
                                  value: 'remove',
                                  child: Text('移除模板…'),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
              ),
              if (_feedback != null) SelectableText(_feedback!, maxLines: 2),
              if (_details.isNotEmpty)
                SizedBox(
                  height: 61,
                  child: ListView(
                    children: [
                      for (final line in _details)
                        Text(
                          line,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _waiting ? null : () => Navigator.pop(context),
            child: const Text('关闭'),
          ),
          FilledButton(
            onPressed: _waiting ? null : _import,
            child: const Text('导入模板…'),
          ),
        ],
      ),
    );
  }
}
