import 'package:flutter/material.dart';

import '../core/models.dart';
import '../core/workspace.dart';
import 'desk_theme.dart';

/// Uses the same matrix as photoPaint; never runs the full export pipeline.
class LookPicker extends StatelessWidget {
  const LookPicker({super.key, required this.work});
  final Workspace work;

  @override
  Widget build(BuildContext context) {
    final c = DeskColors.of(context);
    final style = work.style;
    final thumb = work.current?.thumb;
    final enabled = style.look != PhotoLook.none;
    final strength = style.lookStrength;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 92,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: PhotoLook.values.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, i) {
              final look = PhotoLook.values[i];
              final selected = look == style.look;
              final matrix = look.matrix(1);
              final preview = thumb == null
                  ? Icon(Icons.landscape_outlined, color: c.caption)
                  : RawImage(image: thumb, fit: BoxFit.contain);
              return Semantics(
                button: true,
                selected: selected,
                child: InkWell(
                  key: ValueKey('look-${look.id}'),
                  borderRadius: BorderRadius.circular(10),
                  onTap: work.busy
                      ? null
                      : () => work.setStyle(
                          style.copyWith(
                            look: look,
                            lookStrength: strength > 0 ? strength : 1,
                          ),
                        ),
                  child: SizedBox(
                    width: 62,
                    child: Column(
                      children: [
                        Container(
                          height: 62,
                          width: 62,
                          padding: const EdgeInsets.all(3),
                          decoration: BoxDecoration(
                            color: c.stage,
                            borderRadius: BorderRadius.circular(9),
                            border: Border.all(
                              color: selected ? c.accent : c.line,
                              width: selected ? 2 : 1,
                            ),
                          ),
                          child: matrix == null
                              ? preview
                              : ColorFiltered(
                                  colorFilter: ColorFilter.matrix(matrix),
                                  child: preview,
                                ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          look.label,
                          style: c
                              .label(12)
                              .copyWith(
                                color: selected ? c.accent : c.secondary,
                              ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        if (enabled)
          Row(
            children: [
              Text('强度', style: c.meta(12)),
              Expanded(
                child: Slider(
                  key: const Key('look-strength'),
                  value: strength,
                  divisions: 100,
                  onChanged: work.busy
                      ? null
                      : (v) =>
                            work.setStyle(work.style.copyWith(lookStrength: v)),
                ),
              ),
              Text('${(strength * 100).round()}%', style: c.label(12)),
            ],
          )
        else
          Text(thumb == null ? '导入照片后可预览效果' : '保留照片原色', style: c.meta(12)),
      ],
    );
  }
}
