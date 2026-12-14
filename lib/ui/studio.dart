part of 'workbench.dart';

const _tools = ['模板', '滤镜', '标识', '文字', '细节', '参数'];
const _vermilion = Color(0xffdf542f);
const _printShadow = BoxShadow(
  color: Color(0x25000000),
  blurRadius: 10,
  offset: Offset(0, 5),
);

String _number(int n) => n.toString().padLeft(2, '0');
String _count(int n, int total) => '${_number(n)}  /  ${_number(total)}';
FrameTemplate _currentTemplate(Workspace work) =>
    (work.current == null ? work.style : work.editableStyleFor(work.current!))
        .template;

class _Wordmark extends StatelessWidget {
  const _Wordmark({this.size = 44});
  final double size;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.end,
    children: [
      Text(
        'Mat',
        style: TextStyle(
          fontSize: size,
          letterSpacing: -size * .055,
          height: 1.1,
          fontFamily: Platform.isAndroid ? 'serif' : 'Times New Roman',
          fontFamilyFallback: const ['Georgia', 'serif'],
          fontStyle: FontStyle.italic,
          fontWeight: FontWeight.w800,
          color: DeskColors.of(context).ink,
        ),
      ),
      Padding(
        padding: EdgeInsets.only(left: 3, bottom: size * .19),
        child: CircleAvatar(radius: size * .078, backgroundColor: _vermilion),
      ),
    ],
  );
}

class _ExportPill extends StatelessWidget {
  const _ExportPill({
    required this.work,
    required this.onTap,
    this.mobile = false,
  });
  final Workspace work;
  final VoidCallback? onTap;
  final bool mobile;
  @override
  Widget build(BuildContext context) {
    final c = DeskColors.of(context);
    final count = work.currentNeedsSecondPhoto
        ? 1
        : mobile && work.markedCount > 0
        ? work.markedCount
        : work.photos.length;
    final color = onTap == null ? c.caption : c.window;
    final style = TextStyle(
      color: color,
      fontSize: 13,
      fontWeight: FontWeight.w600,
    );
    return Material(
      color: onTap == null ? c.control : c.ink,
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 9),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (mobile) ...[
                Text('导出', style: style),
                Text(' $count 张', style: style),
              ] else
                Text(count > 0 ? '导出 $count 张' : '导出', style: style),
              const SizedBox(width: 5),
              Icon(Icons.north_east, size: 16, color: color),
            ],
          ),
        ),
      ),
    );
  }
}

class _ToolPicker extends StatelessWidget {
  const _ToolPicker({
    required this.active,
    required this.onChange,
    this.desktop = false,
  });
  final int active;
  final ValueChanged<int> onChange;
  final bool desktop;
  static const icons = [
    Icons.filter_frames_outlined,
    Icons.bubble_chart_outlined,
    Icons.approval_outlined,
    Icons.title,
    Icons.tune,
    Icons.info_outline,
  ];
  @override
  Widget build(BuildContext context) {
    final c = DeskColors.of(context);
    Widget tool(int index) {
      final selected = index == active;
      final color = selected ? c.accent : c.secondary;
      return Expanded(
        child: Semantics(
          selected: selected,
          button: true,
          child: Material(
            color: desktop && selected ? c.control : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
            child: InkWell(
              borderRadius: BorderRadius.circular(9),
              onTap: () => onChange(index),
              child: SizedBox(
                height: desktop ? 54 : 64,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(icons[index], size: 21, color: color),
                    const SizedBox(height: 5),
                    Text(
                      _tools[index],
                      style: TextStyle(
                        fontSize: 11,
                        color: color,
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: desktop
          ? const EdgeInsets.fromLTRB(14, 10, 14, 4)
          : const EdgeInsets.symmetric(horizontal: 8),
      child: Column(
        children: [
          for (int i = 0; i < 6; i += desktop ? 3 : 6)
            Row(
              children: [
                for (int j = i; j < i + (desktop ? 3 : 6); j++) tool(j),
              ],
            ),
        ],
      ),
    );
  }
}

class _Favorite extends StatelessWidget {
  const _Favorite(this.work, this.template);
  final Workspace work;
  final FrameTemplate template;
  @override
  Widget build(BuildContext context) {
    final c = DeskColors.of(context);
    final active = work.favoriteTemplates.contains(template.id);
    return IconButton(
      key: ValueKey('favorite-${template.id}'),
      tooltip: '${active ? '取消收藏' : '收藏'} ${template.name}',
      icon: Icon(active ? Icons.favorite : Icons.favorite_border),
      iconSize: 18,
      padding: EdgeInsets.zero,
      color: active ? (c.dark ? c.accent : _vermilion) : c.ink,
      onPressed: () => work.toggleFavorite(template.id),
    );
  }
}

// A varied first row makes the differences between paper, film and
// information layouts visible before the full numbered catalogue.
List<FrameTemplate> _proofOrder(FrameTemplate initial) {
  final ids = <String>{initial.id, '02', '11', '10', '14', '06', '01'};
  return [
    ...ids.map(FrameTemplate.byId),
    ...FrameTemplate.all.where((t) => !ids.contains(t.id)),
  ];
}

class _QuickProofs extends StatefulWidget {
  const _QuickProofs({required this.work, required this.onCompare});
  final Workspace work;
  final VoidCallback onCompare;
  @override
  State<_QuickProofs> createState() => _QuickProofsState();
}

class _QuickProofsState extends State<_QuickProofs> {
  // Pin the starting template, but never reorder a scrolling row under a finger.
  late final items = _proofOrder(_currentTemplate(widget.work));
  @override
  Widget build(BuildContext context) {
    final w = widget.work;
    final c = DeskColors.of(context);
    final current = _currentTemplate(w);
    return Column(
      children: [
        Container(
          width: 30,
          height: 3,
          margin: const EdgeInsets.only(top: 9),
          decoration: BoxDecoration(
            color: c.boundary.withValues(alpha: .53),
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(left: 18, right: 8),
          child: Row(
            children: [
              Flexible(
                child: Text(
                  current.name,
                  style: c.label(15, FontWeight.w600),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              _Favorite(w, current),
              const Spacer(),
              TextButton.icon(
                onPressed: widget.onCompare,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  foregroundColor: c.secondary,
                ),
                icon: const Icon(Icons.grid_view_outlined, size: 16),
                label: Text('同图对比', style: c.meta(12)),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            itemCount: items.length,
            itemExtent: 78,
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 9),
            itemBuilder: (context, i) {
              final t = items[i];
              final selected = current.id == t.id;
              return Semantics(
                selected: selected,
                button: true,
                child: InkWell(
                  onTap: () => w.useTemplate(t.id),
                  child: Column(
                    children: [
                      Expanded(
                        child: Container(
                          margin: const EdgeInsets.symmetric(horizontal: 5),
                          padding: const EdgeInsets.all(5),
                          width: double.infinity,
                          decoration: BoxDecoration(
                            color: selected ? c.selectedControl : c.tile,
                            borderRadius: BorderRadius.circular(7),
                            border: Border.all(
                              color: selected ? c.accent : Colors.transparent,
                            ),
                          ),
                          child: TemplateProof(work: w, template: t),
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        t.name,
                        style: TextStyle(
                          fontSize: 11,
                          color: selected ? c.accent : c.secondary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _TemplateGrid extends StatelessWidget {
  const _TemplateGrid({
    required this.work,
    required this.templates,
    required this.onTap,
    this.examples = false,
    this.desktop = false,
  });
  final Workspace work;
  final List<FrameTemplate> templates;
  final ValueChanged<FrameTemplate> onTap;
  final bool examples, desktop;

  @override
  Widget build(BuildContext context) {
    final c = DeskColors.of(context);
    final current = _currentTemplate(work);
    return SliverGrid.builder(
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: desktop ? 10 : 14,
        mainAxisSpacing: desktop ? 4 : 10,
        childAspectRatio: desktop ? .86 : .74,
      ),
      itemCount: templates.length,
      itemBuilder: (context, i) {
        final t = templates[i];
        final selected = !examples && t.id == current.id;
        return Semantics(
          selected: selected,
          button: true,
          child: InkWell(
            key: ValueKey('template-${t.id}'),
            onTap: () => onTap(t),
            child: Column(
              children: [
                Expanded(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Container(
                        decoration: BoxDecoration(
                          color: c.tile,
                          borderRadius: BorderRadius.circular(5),
                          border: Border.all(
                            color: selected
                                ? (c.dark ? c.accent : _vermilion)
                                : Colors.transparent,
                            width: 1.5,
                          ),
                        ),
                        padding: EdgeInsets.all(desktop ? 6 : 12),
                        child: examples
                            ? TemplateIllustration(template: t)
                            : TemplateProof(work: work, template: t),
                      ),
                      if (selected)
                        const Positioned(
                          right: 7,
                          top: 7,
                          child: CircleAvatar(
                            radius: 10,
                            backgroundColor: _vermilion,
                            child: Icon(
                              Icons.check,
                              size: 14,
                              color: Colors.white,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                SizedBox(
                  height: desktop ? 36 : 42,
                  child: Row(
                    children: [
                      Expanded(
                        child: Tooltip(
                          message: t.label,
                          child: Text(
                            t.name,
                            style: c
                                .label(desktop ? 12 : 13, FontWeight.w600)
                                .copyWith(color: selected ? c.accent : c.ink),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                      _Favorite(work, t),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

// Filter state belongs to the route, not the photo style.
class _LibraryFilter {
  _LibraryFilter(this.category);
  String category;
  bool search = false;
  bool favorites = false;
  String query = '';
  static const featured = [
    '14',
    '10',
    '06',
    '11',
    '01',
    '02',
    '15',
    '12',
    '09',
    '08',
    '13',
    '16',
  ];
  static final categories = <String>{
    '简约',
    '品牌水印',
    '创意',
    '参数',
    '签名',
    ...FrameTemplate.all.map((t) => t.category),
  };
  List<FrameTemplate> results(Workspace w, List<FrameTemplate> order) {
    final q = query.trim().toLowerCase();
    final base = switch (category) {
      '精选' => featured.map(FrameTemplate.byId),
      '最近' => w.recentTemplates.map(FrameTemplate.byId),
      '全部' => order,
      _ => FrameTemplate.all.where((t) => t.category == category),
    };
    return base
        .where(
          (t) =>
              (!favorites || w.favoriteTemplates.contains(t.id)) &&
              (q.isEmpty || t.searchText.toLowerCase().contains(q)),
        )
        .toList();
  }
}

class _Library extends StatefulWidget {
  const _Library({
    super.key,
    required this.work,
    required this.filter,
    required this.comparing,
    required this.onBack,
    required this.onContinue,
    required this.onImport,
    required this.onCollage,
    required this.onPresets,
  });
  final Workspace work;
  final _LibraryFilter filter;
  final bool comparing;
  final VoidCallback onBack, onImport, onCollage, onPresets;
  final void Function([FrameTemplate?]) onContinue;
  @override
  State<_Library> createState() => _LibraryState();
}

class _LibraryState extends State<_Library> {
  _LibraryFilter get filter => widget.filter;
  late final order = widget.comparing
      ? _proofOrder(_currentTemplate(widget.work))
      : FrameTemplate.all;
  late final search = TextEditingController(text: filter.query);
  final scroll = ScrollController();
  @override
  void dispose() {
    search.dispose();
    scroll.dispose();
    super.dispose();
  }

  void reset(VoidCallback change) {
    setState(change);
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  @override
  Widget build(BuildContext context) {
    final c = DeskColors.of(context);
    final w = widget.work;
    final compare = widget.comparing;
    final items = filter.results(w, order);
    final feature =
        !compare &&
        !filter.search &&
        !filter.favorites &&
        filter.category == '精选';
    final tabs = [
      if (!compare && !filter.search && !filter.favorites) '精选',
      '全部',
      ..._LibraryFilter.categories,
      '最近',
    ];
    final searchIcon = IconButton(
      tooltip: filter.search ? '关闭搜索' : '搜索模板',
      icon: Icon(filter.search ? Icons.close : Icons.search, size: 23),
      onPressed: () => reset(() {
        filter.search = !filter.search;
        filter.query = '';
        search.clear();
        filter.category = compare || filter.search || filter.favorites
            ? '全部'
            : '精选';
      }),
    );
    final showDock = !compare && MediaQuery.viewInsetsOf(context).bottom == 0;
    return SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 10, 4),
            child: SizedBox(
              height: 58,
              child: Row(
                children: [
                  if (compare)
                    IconButton(
                      tooltip: '返回编辑',
                      onPressed: widget.onBack,
                      icon: const Icon(Icons.chevron_left),
                    ),
                  if (compare) searchIcon,
                  if (filter.search)
                    Expanded(
                      child: TextField(
                        controller: search,
                        autofocus: true,
                        style: c.label(15),
                        decoration: const InputDecoration(
                          hintText: '搜索模板、品牌、编号',
                          prefixIcon: Icon(Icons.search, size: 19),
                        ),
                        onChanged: (s) => reset(() => filter.query = s),
                      ),
                    )
                  else if (compare)
                    Expanded(
                      child: Center(
                        child: Text(
                          '同图对比',
                          style: c.label(17, FontWeight.w700),
                        ),
                      ),
                    )
                  else
                    const Expanded(
                      child: Padding(
                        padding: EdgeInsets.only(left: 8),
                        child: _Wordmark(),
                      ),
                    ),
                  if (!compare)
                    IconButton(
                      tooltip: '预设与模板管理',
                      icon: const Icon(Icons.tune_rounded, size: 20),
                      onPressed: w.busy ? null : widget.onPresets,
                    ),
                  if (!compare) searchIcon,
                  IconButton(
                    tooltip: '我的收藏',
                    icon: Icon(
                      filter.favorites ? Icons.favorite : Icons.favorite_border,
                      color: filter.favorites ? _vermilion : c.ink,
                      size: 21,
                    ),
                    onPressed: () => reset(() {
                      filter.favorites = !filter.favorites;
                      filter.category =
                          compare || filter.search || filter.favorites
                          ? '全部'
                          : '精选';
                    }),
                  ),
                  if (compare) ...[
                    const SizedBox(width: 4),
                    Material(
                      shape: const StadiumBorder(),
                      color: c.ink,
                      child: InkWell(
                        customBorder: const StadiumBorder(),
                        onTap: widget.onBack,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 9,
                          ),
                          child: Text(
                            '完成',
                            style: TextStyle(color: c.window, fontSize: 13),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                CustomScrollView(
                  key: PageStorageKey('gallery-$compare'),
                  controller: scroll,
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  slivers: [
                    if (feature)
                      SliverToBoxAdapter(
                        child: _Feature(
                          work: w,
                          onTap: w.busy
                              ? null
                              : w.current == null
                              ? widget.onImport
                              : widget.onContinue,
                        ),
                      ),
                    PinnedHeaderSliver(
                      child: Material(
                        color: c.window,
                        child: SizedBox(
                          height: 58,
                          child: ListView(
                            key: PageStorageKey(
                              'tabs-$compare-${filter.search}-${filter.favorites}',
                            ),
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            children: [
                              for (final tab in tabs)
                                Semantics(
                                  selected: filter.category == tab,
                                  button: true,
                                  child: InkWell(
                                    onTap: () =>
                                        reset(() => filter.category = tab),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                      ),
                                      child: Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          Text(
                                            tab == '品牌水印' ? '品牌' : tab,
                                            style: filter.category == tab
                                                ? c.label(14, FontWeight.w700)
                                                : c.meta(14),
                                          ),
                                          const SizedBox(height: 8),
                                          Container(
                                            height: 2,
                                            width: 16,
                                            color: filter.category == tab
                                                ? _vermilion
                                                : Colors.transparent,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (items.isEmpty)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.only(top: 54),
                          child: Center(
                            child: Text(
                              filter.favorites && w.favoriteTemplates.isEmpty
                                  ? '还没有收藏的模板'
                                  : filter.category == '最近' &&
                                        w.recentTemplates.isEmpty
                                  ? '选用模板后会显示在这里'
                                  : '没有匹配的模板',
                              style: c.meta(14),
                            ),
                          ),
                        ),
                      )
                    else
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB(
                          20,
                          0,
                          20,
                          compare ? 4 : 100,
                        ),
                        sliver: _TemplateGrid(
                          work: w,
                          templates: items,
                          examples: !compare,
                          onTap: (t) {
                            FocusManager.instance.primaryFocus?.unfocus();
                            if (compare) {
                              w.useTemplate(t.id);
                            } else {
                              widget.onContinue(t);
                            }
                          },
                        ),
                      ),
                  ],
                ),
                if (showDock)
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: Material(
                        elevation: 12,
                        shadowColor: Colors.black38,
                        shape: const StadiumBorder(),
                        color: c.ink,
                        clipBehavior: Clip.antiAlias,
                        child: SizedBox(
                          height: 56,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _DockAction(
                                icon: Icons.add,
                                label: '导入照片',
                                onTap: w.busy ? null : widget.onImport,
                                primary: true,
                              ),
                              const SizedBox(
                                height: 19,
                                child: VerticalDivider(
                                  color: Colors.white24,
                                  width: 1,
                                ),
                              ),
                              _DockAction(
                                icon: Icons.view_quilt_outlined,
                                label: '拼图',
                                onTap: w.busy ? null : widget.onCollage,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (compare && w.photos.isNotEmpty) _PhotoProofs(work: w),
        ],
      ),
    );
  }
}

class _Feature extends StatelessWidget {
  const _Feature({required this.work, required this.onTap});
  final Workspace work;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final c = DeskColors.of(context);
    final selected = work.markedPhotos;
    final photo = selected.isNotEmpty && !selected.contains(work.current)
        ? selected.first
        : work.current;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
      child: InkWell(
        onTap: onTap,
        child: Column(
          children: [
            Container(
              height: (MediaQuery.sizeOf(context).width * .61).clamp(
                184.0,
                300.0,
              ),
              width: double.infinity,
              decoration: BoxDecoration(
                color: c.stage,
                borderRadius: BorderRadius.circular(6),
              ),
              padding: const EdgeInsets.all(18),
              child: photo != null
                  ? Proof(
                      entry: photo,
                      style: work.styleFor(photo),
                      logo: work.logo,
                      onStage: true,
                      secondaryEntry: work.brandSecondaryFor(photo),
                      thirdEntry: work.brandThirdFor(photo),
                    )
                  : Center(
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(12, 12, 12, 26),
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          boxShadow: [_printShadow],
                        ),
                        child: Image.asset(
                          'assets/sample/photos/p15.jpg',
                          fit: BoxFit.contain,
                          semanticLabel: '示例照片',
                        ),
                      ),
                    ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 17),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          photo == null ? '选择照片' : '继续编辑',
                          style: c.label(18, FontWeight.w700),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          photo == null
                              ? '从相册导入，或先挑选下方模板'
                              : '${work.photos.length} 张照片   /   ${work.editableStyleFor(photo).template.name}',
                          style: c.meta(12),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  CircleAvatar(
                    backgroundColor: c.control,
                    radius: 18,
                    child: Icon(Icons.arrow_forward, size: 19, color: c.ink),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: c.line),
          ],
        ),
      ),
    );
  }
}

class _DockAction extends StatelessWidget {
  const _DockAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.primary = false,
  });
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool primary;
  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Padding(
      padding: EdgeInsets.only(
        left: primary ? 28 : 20,
        right: primary ? 22 : 28,
      ),
      child: Row(
        children: [
          Icon(icon, color: primary ? _Ink.accent : _Ink.text, size: 21),
          const SizedBox(width: 9),
          Text(
            label,
            style: const TextStyle(
              fontSize: 14,
              color: _Ink.text,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    ),
  );
}

class _DesktopLibrary extends StatefulWidget {
  const _DesktopLibrary({required this.work});
  final Workspace work;
  @override
  State<_DesktopLibrary> createState() => _DesktopLibraryState();
}

class _DesktopLibraryState extends State<_DesktopLibrary> {
  late final order = _proofOrder(_currentTemplate(widget.work));
  String _category = '全部';
  String _brand = 'all';
  String _query = '';
  final _scroll = ScrollController();
  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _filter(VoidCallback update) {
    setState(update);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  @override
  Widget build(BuildContext context) {
    final c = DeskColors.of(context);
    final work = widget.work;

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
        : order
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

    return CustomScrollView(
      controller: _scroll,
      slivers: [
        PinnedHeaderSliver(
          child: Material(
            color: c.window,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          work.current == null ? '模板画廊' : '同图对比',
                          style: c.label(15, FontWeight.w600),
                        ),
                      ),
                      for (final item in ['全部', '收藏', '最近'])
                        TextButton(
                          onPressed: () => _filter(() => _category = item),
                          style: TextButton.styleFrom(
                            minimumSize: const Size(0, 32),
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                          child: Text(
                            item,
                            style: c
                                .meta(12)
                                .copyWith(
                                  color: _category == item
                                      ? c.accent
                                      : c.secondary,
                                ),
                          ),
                        ),
                    ],
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: GlassDropdown(
                          value: categories.contains(_category)
                              ? _category
                              : null,
                          hint: Text('分类', style: c.meta(12)),
                          expand: true,
                          menuMaxHeight: 360,
                          items: [
                            for (final name in categories)
                              DropdownMenuItem(value: name, child: Text(name)),
                          ],
                          onChanged: (value) {
                            if (value != null) {
                              _filter(() => _category = value);
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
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
                            for (final b in brands)
                              DropdownMenuItem(
                                value: b.id,
                                child: Text(b.name),
                              ),
                          ],
                          onChanged: (v) {
                            if (v != null) _filter(() => _brand = v);
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          key: const Key('template-search'),
                          onChanged: (v) => _filter(() => _query = v),
                          style: c.label(12),
                          decoration: const InputDecoration(
                            isDense: true,
                            hintText: '搜索品牌、机型、编号',
                            prefixIcon: Icon(Icons.search, size: 16),
                            prefixIconConstraints: BoxConstraints(minWidth: 30),
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 8,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text('匹配 ${templates.length} 款', style: c.meta()),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        if (templates.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(top: 36),
              child: Center(
                child: Text(
                  q.isNotEmpty || selectedBrand != 'all'
                      ? '没有匹配的模板，试试其他品牌或分类'
                      : _category == '收藏'
                      ? '点模板卡片上的爱心添加收藏'
                      : '选用模板后会显示在这里',
                  style: c.meta(12),
                ),
              ),
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: _TemplateGrid(
              work: work,
              templates: templates,
              desktop: true,
              onTap: (t) => work.useTemplate(t.id),
            ),
          ),
      ],
    );
  }
}

/// Desktop shows each actual output (including overrides). Comparison uses
/// unframed source thumbnails so changing a template never reshuffles the batch.
class _PhotoProofs extends StatefulWidget {
  const _PhotoProofs({required this.work, this.desktop = false});
  final Workspace work;
  final bool desktop;
  @override
  State<_PhotoProofs> createState() => _PhotoProofsState();
}

class _PhotoProofsState extends State<_PhotoProofs> {
  final controller = ScrollController();
  int? last;
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = DeskColors.of(context);
    final w = widget.work;
    final desktop = widget.desktop;
    final marked = w.markedPhotos;
    final items = !desktop && marked.contains(w.current) ? marked : w.photos;
    final current = items.indexWhere((entry) => entry == w.current);
    final extent = desktop ? 108.0 : 54.0;
    if (last != current) {
      last = current;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !controller.hasClients) return;
        final view = controller.position;
        final x = current * extent;
        if (x < view.pixels ||
            x + extent > view.pixels + view.viewportDimension) {
          controller.jumpTo(
            (x - (view.viewportDimension - extent) / 2).clamp(
              0.0,
              view.maxScrollExtent,
            ),
          );
        }
      });
    }
    return Container(
      height: desktop ? 136 : 76,
      decoration: BoxDecoration(
        color: desktop ? c.sidebar : c.window,
        border: Border(top: BorderSide(color: c.line)),
      ),
      padding: EdgeInsets.symmetric(
        vertical: desktop ? 12 : 10,
        horizontal: desktop ? 18 : 12,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (desktop)
            SizedBox(
              width: 100,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('整组校样', style: c.label(14, FontWeight.w600)),
                  const SizedBox(height: 6),
                  Text(
                    w.style.template.name,
                    style: c.meta(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          Flexible(
            child: ListView.builder(
              controller: controller,
              shrinkWrap: true,
              scrollDirection: Axis.horizontal,
              itemCount: items.length,
              itemExtent: extent,
              itemBuilder: (context, i) {
                final p = items[i];
                final active = p == w.current;
                final marked = w.isMarked(p);
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  child: Semantics(
                    button: true,
                    selected: active,
                    label: p.source.filename,
                    child: InkWell(
                      key: ValueKey('proof-photo-$i'),
                      onTap: w.busy
                          ? null
                          : () => w.select(w.photos.indexOf(p)),
                      onLongPress: desktop && !w.busy
                          ? () => w.toggleMarked(p)
                          : null,
                      child: Column(
                        children: [
                          Expanded(
                            child: Container(
                              width: double.infinity,
                              padding: EdgeInsets.all(desktop ? 5 : 2),
                              decoration: BoxDecoration(
                                color: desktop ? c.control : c.window,
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: active ? c.accent : Colors.transparent,
                                  width: 1.5,
                                ),
                              ),
                              child: desktop
                                  ? Proof(
                                      entry: p,
                                      thumb: true,
                                      style: w.styleFor(p),
                                      logo: w.logo,
                                      secondaryEntry: w.brandSecondaryFor(p),
                                      thirdEntry: w.brandThirdFor(p),
                                    )
                                  : ClipRRect(
                                      borderRadius: BorderRadius.circular(3),
                                      child: RawImage(
                                        image: p.thumb,
                                        fit: BoxFit.cover,
                                      ),
                                    ),
                            ),
                          ),
                          if (desktop) ...[
                            const SizedBox(height: 6),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  _number(i + 1),
                                  style: c.meta().copyWith(
                                    color: active ? c.accent : c.secondary,
                                  ),
                                ),
                                if (marked) ...[
                                  const SizedBox(width: 4),
                                  Icon(Icons.check, size: 12, color: c.accent),
                                ],
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          if (!desktop)
            Padding(
              padding: const EdgeInsets.only(left: 6),
              child: Text(_count(current + 1, items.length), style: c.meta(11)),
            ),
        ],
      ),
    );
  }
}
